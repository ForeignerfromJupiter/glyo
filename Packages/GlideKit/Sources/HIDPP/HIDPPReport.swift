// HIDPP: Logitech HID++ 1.0 and 2.0, written for Glide from Logitech's public HID++
// documentation. Real-world behavior (busy retries, reply addressing on direct
// connections) was cross-checked against LinearMouse and libratbag (both MIT) as references
// only. No code was copied (decision recorded in CLAUDE.md, Nov 9, 2026).
//
// This file is pure byte handling with no OS calls, so it can be exhaustively unit-tested and fuzzed.

/// Fixed numbers from the HID++ specification.
public enum HIDPP {
    public static let logitechVendorID: UInt16 = 0x046D

    public static let shortReportID: UInt8 = 0x10
    public static let longReportID: UInt8 = 0x11
    public static let shortReportLength = 7
    public static let longReportLength = 20

    /// Device index for "the receiver itself" and for directly connected devices (Bluetooth, USB cable).
    public static let receiverIndex: UInt8 = 0xFF
    /// Devices paired to a receiver use slots 1...6.
    public static let receiverSlots: ClosedRange<UInt8> = 1...6

    /// Our software ID, in the low nibble of every HID++ 2.0 request. Replies echo it, which tells our
    /// replies apart from those meant for other software (for example Logi Options+).
    public static let softwareID: UInt8 = 0x0A

    /// HID++ 1.0 sub IDs.
    public enum SubID {
        public static let setShortRegister: UInt8 = 0x80
        public static let getShortRegister: UInt8 = 0x81
        public static let setLongRegister: UInt8 = 0x82
        public static let getLongRegister: UInt8 = 0x83
        public static let error: UInt8 = 0x8F
        /// Receiver notification: a paired device connected or disconnected.
        public static let deviceConnection: UInt8 = 0x41
        /// Receiver notification: a paired device was unpaired.
        public static let deviceDisconnection: UInt8 = 0x40
        /// HID++ 2.0 error replies use this in the feature-index position.
        public static let hidpp20Error: UInt8 = 0xFF
    }
}

/// A raw HID++ report: short (7 bytes) or long (20 bytes).
public struct HIDPPReport: Equatable, Sendable, CustomStringConvertible {
    public private(set) var bytes: [UInt8]

    /// Validates length and report ID. Returns nil for anything that isn't a well-formed HID++ report.
    public init?(bytes: [UInt8]) {
        guard let id = bytes.first else { return nil }
        switch id {
        case HIDPP.shortReportID where bytes.count >= HIDPP.shortReportLength:
            self.bytes = Array(bytes.prefix(HIDPP.shortReportLength))
        case HIDPP.longReportID where bytes.count >= HIDPP.longReportLength:
            self.bytes = Array(bytes.prefix(HIDPP.longReportLength))
        default:
            return nil
        }
    }

    /// Builds a report, padding parameters with zeros. Parameters that don't fit are an error.
    public init(long: Bool, deviceIndex: UInt8, subID: UInt8, address: UInt8, parameters: [UInt8]) throws(HIDPPError) {
        let length = long ? HIDPP.longReportLength : HIDPP.shortReportLength
        guard parameters.count <= length - 4 else { throw .parametersTooLong }
        var bytes = [long ? HIDPP.longReportID : HIDPP.shortReportID, deviceIndex, subID, address]
        bytes += parameters
        bytes += [UInt8](repeating: 0, count: length - bytes.count)
        self.bytes = bytes
    }

    public var isLong: Bool { bytes[0] == HIDPP.longReportID }
    public var deviceIndex: UInt8 { bytes[1] }
    /// HID++ 1.0: sub ID. HID++ 2.0: feature index.
    public var subID: UInt8 { bytes[2] }
    /// HID++ 1.0: register address. HID++ 2.0: function (high nibble) and software ID (low nibble).
    public var address: UInt8 { bytes[3] }
    public var parameters: ArraySlice<UInt8> { bytes[4...] }

    public var function: UInt8 { address >> 4 }
    public var softwareIDNibble: UInt8 { address & 0x0F }

    public var description: String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}

/// What a request expects back, and how to tell its reply (or error) apart from unrelated traffic.
public struct HIDPPRequest: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// HID++ 2.0 feature call.
        case feature(featureIndex: UInt8, function: UInt8)
        /// HID++ 1.0 register access (receivers).
        case register(subID: UInt8, register: UInt8)
    }

    public let kind: Kind
    public let report: HIDPPReport

    /// A HID++ 2.0 call: `function` is 0...15.
    public static func feature(
        deviceIndex: UInt8, featureIndex: UInt8, function: UInt8, parameters: [UInt8] = [], long: Bool
    ) throws(HIDPPError) -> HIDPPRequest {
        guard function <= 0x0F else { throw .parametersTooLong }
        let report = try HIDPPReport(
            long: long, deviceIndex: deviceIndex, subID: featureIndex,
            address: (function << 4) | HIDPP.softwareID, parameters: parameters
        )
        return HIDPPRequest(kind: .feature(featureIndex: featureIndex, function: function), report: report)
    }

    /// A HID++ 1.0 register read or write, always sent as a short report.
    public static func register(
        deviceIndex: UInt8, subID: UInt8, register: UInt8, parameters: [UInt8] = []
    ) throws(HIDPPError) -> HIDPPRequest {
        let report = try HIDPPReport(long: false, deviceIndex: deviceIndex, subID: subID, address: register, parameters: parameters)
        return HIDPPRequest(kind: .register(subID: subID, register: register), report: report)
    }

    public enum Match: Equatable, Sendable {
        case reply(HIDPPReport)
        case error(HIDPPError)
        case unrelated
    }

    /// Classifies an incoming report against this request.
    ///
    /// - Parameter acceptedIndices: device indices a reply may carry. Direct devices sometimes answer
    ///   from 0x00 instead of 0xFF, so the transport passes both for them.
    public func classify(_ incoming: HIDPPReport, acceptedIndices: Set<UInt8>) -> Match {
        guard acceptedIndices.contains(incoming.deviceIndex) else { return .unrelated }
        let p = incoming.parameters
        switch kind {
        case let .feature(featureIndex, function):
            let expectedAddress = (function << 4) | HIDPP.softwareID
            if incoming.subID == featureIndex, incoming.address == expectedAddress {
                return .reply(incoming)
            }
            // HID++ 2.0 error: FF <featureIndex> <address> <code>
            if incoming.subID == HIDPP.SubID.hidpp20Error, incoming.address == featureIndex,
               p.count >= 2, p[p.startIndex] == expectedAddress {
                return .error(.hidpp20(HIDPP20ErrorCode(rawValue: p[p.startIndex + 1])))
            }
            // A HID++ 1.0-only device (or an offline slot) answers a 2.0 call with a 1.0 error.
            if incoming.subID == HIDPP.SubID.error, incoming.address == featureIndex,
               p.count >= 2, p[p.startIndex] == expectedAddress {
                return .error(.hidpp10(HIDPP10ErrorCode(rawValue: p[p.startIndex + 1])))
            }
        case let .register(subID, register):
            if incoming.subID == subID, incoming.address == register {
                return .reply(incoming)
            }
            // HID++ 1.0 error: 8F <subID> <register> <code>
            if incoming.subID == HIDPP.SubID.error, incoming.address == subID,
               p.count >= 2, p[p.startIndex] == register {
                return .error(.hidpp10(HIDPP10ErrorCode(rawValue: p[p.startIndex + 1])))
            }
        }
        return .unrelated
    }
}
