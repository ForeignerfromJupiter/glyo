import DeviceDatabase
import HIDPP

/// The facts IOKit reports about one HID device, copied into plain values.
public struct HIDDeviceRecord: Equatable, Sendable {
    public var registryID: UInt64
    public var vendorID: UInt16
    public var productID: UInt16
    public var product: String?
    public var manufacturer: String?
    /// "USB", "Bluetooth", "Bluetooth Low Energy", "SPI", "FIFO", ...
    public var transport: String?
    public var serial: String?
    public var locationID: UInt32?
    public var primaryUsagePage: UInt32
    public var primaryUsage: UInt32
    public var maxOutputReportSize: Int
    /// 1 = Bluetooth SIG company ID, 2 = USB-IF vendor ID (Bluetooth Device ID profile).
    public var vendorIDSource: Int?
    public var batteryPercent: Int?
    public var builtIn: Bool
    /// Registry IDs of this device and everything below it in the I/O Registry. Scroll events carry the
    /// ID of the device's HID event service, which is one of these.
    public var senderIDs: [UInt64] = []

    public init(
        registryID: UInt64, vendorID: UInt16, productID: UInt16, product: String? = nil, manufacturer: String? = nil,
        transport: String? = nil, serial: String? = nil, locationID: UInt32? = nil,
        primaryUsagePage: UInt32 = 0x01, primaryUsage: UInt32 = 0x02, maxOutputReportSize: Int = 0,
        vendorIDSource: Int? = nil, batteryPercent: Int? = nil, builtIn: Bool = false, senderIDs: [UInt64] = []
    ) {
        self.senderIDs = senderIDs
        self.registryID = registryID
        self.vendorID = vendorID
        self.productID = productID
        self.product = product
        self.manufacturer = manufacturer
        self.transport = transport
        self.serial = serial
        self.locationID = locationID
        self.primaryUsagePage = primaryUsagePage
        self.primaryUsage = primaryUsage
        self.maxOutputReportSize = maxOutputReportSize
        self.vendorIDSource = vendorIDSource
        self.batteryPercent = batteryPercent
        self.builtIn = builtIn
    }

    /// A Logitech HID++ vendor interface (receivers and wired Logitech mice expose one).
    public var isHIDPPVendorChannel: Bool {
        vendorID == HIDPP.logitechVendorID && primaryUsagePage == 0xFF00 && primaryUsage == 0x01
    }
}

/// How a mouse is connected, as shown to the user (PRD F1).
public enum ConnectionKind: String, Equatable, Sendable, CaseIterable {
    case bluetooth = "Bluetooth"
    case usb = "USB"
    case bolt = "Bolt receiver"
    case unifying = "Unifying receiver"
    case lightspeed = "Lightspeed receiver"
    case logitechReceiver = "Logitech receiver"
    case wirelessDongle = "Wireless dongle"
    case builtIn = "Built-in"
    case other = "Other"

    init(_ family: LogitechReceiverFamily) {
        switch family {
        case .bolt: self = .bolt
        case .unifying: self = .unifying
        case .lightspeed: self = .lightspeed
        case .otherReceiver: self = .logitechReceiver
        }
    }

    public var isReceiver: Bool { [.bolt, .unifying, .lightspeed, .logitechReceiver, .wirelessDongle].contains(self) }
}

/// What Glyo learned over HID++ about one Logitech device (tier 2).
public struct HIDPPDetails: Equatable, Sendable {
    public var name: String?
    public var protocolVersion: String?
    public var features: [UInt16]

    public init(name: String? = nil, protocolVersion: String? = nil, features: [UInt16] = []) {
        self.name = name
        self.protocolVersion = protocolVersion
        self.features = features
    }

    public func has(_ feature: HIDPPFeature) -> Bool { features.contains(feature.rawValue) }
}

/// One slot of a Logitech receiver.
public struct ReceiverSlotInfo: Equatable, Sendable {
    public var slot: UInt8
    public var wirelessPID: UInt16?
    public var kind: ReceiverDeviceKind
    /// Name stored by the receiver at pairing time (Unifying and Lightspeed).
    public var pairedName: String?
    /// True while the device is switched on and in range.
    public var online: Bool
    /// Filled in when the device answered over HID++.
    public var hidpp: HIDPPDetails?

    public init(slot: UInt8, wirelessPID: UInt16? = nil, kind: ReceiverDeviceKind = .unknown, pairedName: String? = nil, online: Bool = false, hidpp: HIDPPDetails? = nil) {
        self.slot = slot
        self.wirelessPID = wirelessPID
        self.kind = kind
        self.pairedName = pairedName
        self.online = online
        self.hidpp = hidpp
    }
}

/// What Glyo knows about one receiver.
public struct ReceiverInfo: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case identifying
        case ready
        /// The receiver didn't answer. Usually another app has it, or Input Monitoring is off.
        case unavailable(String)
    }

    public var family: LogitechReceiverFamily
    public var status: Status
    public var slots: [ReceiverSlotInfo]

    public init(family: LogitechReceiverFamily, status: Status, slots: [ReceiverSlotInfo] = []) {
        self.family = family
        self.status = status
        self.slots = slots
    }
}

/// A pointing device as Glyo presents it: one row in the device list.
public struct PointingDevice: Equatable, Sendable, Identifiable {
    public enum Identification: Equatable, Sendable {
        /// Tier 1 or 2 found a device file.
        case known(entryID: String, reason: DeviceMatch.Reason)
        /// Logitech device that answered over HID++ but has no device file yet (tier 2 without a file).
        case hidppOnly
        /// Still being queried.
        case identifying
        /// Tier 3: needs the setup flow (M5).
        case needsSetup
        /// Apple trackpads and Magic Mouse: left alone by default (PRD F1).
        case appleUntouched
    }

    /// Stable across reconnects of the same mouse on the same port or slot.
    public var id: String
    public var name: String
    public var brand: String?
    public var connection: ConnectionKind
    public var identification: Identification
    public var batteryPercent: Int?
    /// False for a paired receiver slot whose mouse is off or asleep.
    public var isOnline: Bool
    public var vendorID: UInt16
    public var productID: UInt16
    public var wirelessPID: UInt16?
    public var receiverSlot: UInt8?
    public var transport: String?
    public var hidpp: HIDPPDetails?
    public var entry: DeviceEntry?
    /// Event-service registry IDs that mean "this mouse sent the event". Mice on one receiver share them.
    /// Includes the mouse's own keyboard interface, if it has one (for buttons that send keystrokes).
    public var senderIDs: [UInt64] = []
    /// Where the mouse is plugged in, to tell two identical mice apart (learn mode).
    public var locationID: UInt32?
    /// The file came from the user's own setup (M5), not from Glyo's bundled list.
    public var isUserDefined = false
    /// A receiver with no mouse paired to it: listed in Settings, but there's no mouse to use.
    public var isEmptyReceiver = false
    /// A receiver that can't say whether a mouse is there, let alone awake.
    public var isUnreadableReceiver = false
    /// It's on a receiver, or is one, that Glyo is still reading: there may be more mice than are in the list.
    public var isOnUnreadReceiver = false

    public var isUntouched: Bool { identification == .appleUntouched }
}
