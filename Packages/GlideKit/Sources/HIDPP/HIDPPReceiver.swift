/// Logitech receiver families, recognized by USB product ID.
///
/// Product ID facts come from LinearMouse's receiver table (MIT), which in turn cites Solaar's
/// device catalog and Linux's hid-logitech-dj driver (as URLs only). Credited in THIRD_PARTY_NOTICES.md.
public enum LogitechReceiverFamily: String, Sendable, CaseIterable {
    case unifying = "Unifying"
    case lightspeed = "Lightspeed"
    case bolt = "Bolt"
    /// Nano and older 27 MHz receivers. They're recognized as receivers, but Glide doesn't query them yet.
    case otherReceiver = "Logitech receiver"

    public static func family(forProductID pid: UInt16) -> LogitechReceiverFamily? {
        switch pid {
        case 0xC52B, 0xC532: .unifying
        case 0xC539, 0xC53A, 0xC53D, 0xC53F, 0xC541, 0xC543, 0xC545, 0xC547, 0xC54D: .lightspeed
        case 0xC548: .bolt
        case 0xC513, 0xC517, 0xC51B, 0xC518, 0xC51A, 0xC521, 0xC525, 0xC526, 0xC52E, 0xC52F,
             0xC534, 0xC535, 0xC542, 0xC531, 0xC537: .otherReceiver
        default: nil
        }
    }

    /// Unifying and Lightspeed share the HID++ 1.0 pairing registers Glide reads. Bolt uses a different
    /// pairing layout, so for Bolt Glide asks each slot directly over HID++ 2.0 instead.
    public var supportsPairingRegisters: Bool { self == .unifying || self == .lightspeed }
    public var isQueryable: Bool { self != .otherReceiver }
}

/// Device kind from pairing info and connection notifications.
public enum ReceiverDeviceKind: UInt8, Sendable {
    case unknown = 0x00
    case keyboard = 0x01
    case mouse = 0x02
    case numpad = 0x03
    case presenter = 0x04
    case trackball = 0x08
    case touchpad = 0x09

    public init(nibble: UInt8) { self = ReceiverDeviceKind(rawValue: nibble & 0x0F) ?? .unknown }
    public var isPointing: Bool { self == .mouse || self == .trackball || self == .touchpad }
}

/// What a receiver says about one of its slots.
public struct ReceiverPairing: Equatable, Sendable {
    public let slot: UInt8
    /// The paired device's wireless product ID (for example 0x4074 for the G304/G305).
    public let wirelessPID: UInt16
    public let kind: ReceiverDeviceKind
}

/// A receiver notification that a slot's device came online or went away.
public struct ReceiverConnectionEvent: Equatable, Sendable {
    public let slot: UInt8
    public let connected: Bool
    public let kind: ReceiverDeviceKind?

    /// Recognizes HID++ 1.0 device connection (0x41) and unpairing (0x40) notifications.
    public init?(_ report: HIDPPReport) {
        guard (HIDPP.receiverSlots).contains(report.deviceIndex) else { return nil }
        let p = Array(report.parameters)
        switch report.subID {
        case HIDPP.SubID.deviceConnection where !p.isEmpty:
            // Address byte = protocol type. First parameter = device info: bit 6 set means the
            // link is NOT established, and the low nibble is the device kind.
            slot = report.deviceIndex
            connected = (p[0] & 0x40) == 0
            kind = ReceiverDeviceKind(nibble: p[0])
        case HIDPP.SubID.deviceDisconnection:
            slot = report.deviceIndex
            connected = false
            kind = nil
        default:
            return nil
        }
    }
}

/// HID++ 1.0 receiver registers (Unifying and Lightspeed).
public extension HIDPPEndpoint {
    private static let notificationFlagsRegister: UInt8 = 0x00
    private static let connectionStateRegister: UInt8 = 0x02
    private static let pairingInfoRegister: UInt8 = 0xB5
    /// Wireless notifications (0x000100) plus "software present" (0x000800).
    static let receiverNotificationFlags: UInt32 = 0x000900

    /// Number of devices currently connected to this receiver.
    func connectedDeviceCount() throws(HIDPPError) -> Int {
        let p = try register(subID: HIDPP.SubID.getShortRegister, register: Self.connectionStateRegister)
        guard p.count >= 2 else { throw .malformedReply }
        return Int(p[1])
    }

    /// Pairing info for a slot (register 0xB5, sub-page 0x20 + slot - 1). Throws for empty slots.
    func pairing(slot: UInt8) throws(HIDPPError) -> ReceiverPairing {
        guard HIDPP.receiverSlots.contains(slot) else { throw .parametersTooLong }
        let page = 0x20 + slot - 1
        let p = try register(subID: HIDPP.SubID.getLongRegister, register: Self.pairingInfoRegister, parameters: [page])
        guard p.count >= 9, p[0] == page else { throw .malformedReply }
        let wpid = UInt16(p[3]) << 8 | UInt16(p[4])
        guard wpid != 0 else { throw .hidpp10(.unknownDevice) }
        let kindByte = p[7] & 0x0F != 0 ? p[7] : p[8]
        return ReceiverPairing(slot: slot, wirelessPID: wpid, kind: ReceiverDeviceKind(nibble: kindByte))
    }

    /// The name the receiver stored when the device paired (register 0xB5, sub-page 0x40 + slot - 1).
    func pairedName(slot: UInt8) throws(HIDPPError) -> String {
        guard HIDPP.receiverSlots.contains(slot) else { throw .parametersTooLong }
        let page = 0x40 + slot - 1
        let p = try register(subID: HIDPP.SubID.getLongRegister, register: Self.pairingInfoRegister, parameters: [page])
        guard p.count >= 2, p[0] == page else { throw .malformedReply }
        let length = min(Int(p[1]), p.count - 2)
        let name = HIDPPText.decode(Array(p[2..<(2 + length)]))
        guard !name.isEmpty else { throw .malformedReply }
        return name
    }

    /// Turns on connect/disconnect notifications. It reads the current flags first and only adds
    /// ours, so it doesn't switch off flags that other software set.
    func enableConnectionNotifications() throws(HIDPPError) {
        let current = try register(subID: HIDPP.SubID.getShortRegister, register: Self.notificationFlagsRegister)
        guard current.count >= 3 else { throw .malformedReply }
        let value = (UInt32(current[0]) << 16 | UInt32(current[1]) << 8 | UInt32(current[2])) | Self.receiverNotificationFlags
        _ = try register(
            subID: HIDPP.SubID.setShortRegister, register: Self.notificationFlagsRegister,
            parameters: [UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
        )
    }

    /// Asks the receiver to send a connection notification (0x41) for every paired device that's
    /// currently connected, so Glide learns which slots are live without guessing.
    func requestConnectionNotifications() throws(HIDPPError) {
        _ = try register(subID: HIDPP.SubID.setShortRegister, register: Self.connectionStateRegister, parameters: [0x02, 0x00, 0x00])
    }
}
