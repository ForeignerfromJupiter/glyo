import Foundation

/// One device file (see `Resources/device.schema.json`).
public struct DeviceEntry: Codable, Equatable, Sendable, Identifiable {
    public struct MatchRule: Codable, Equatable, Sendable {
        public enum Transport: String, Codable, Sendable {
            case usb
            case bluetooth
            /// Behind a Logitech receiver, identified over HID++.
            case hidppReceiver = "hidpp-receiver"
        }

        public var transport: Transport
        public var vendorId: String?
        public var productId: String?
        public var wirelessPid: String?
        public var hidppName: String?

        public var vendorID: UInt16? { vendorId.flatMap(DeviceEntry.parseHex16) }
        public var productID: UInt16? { productId.flatMap(DeviceEntry.parseHex16) }
        public var wirelessPID: UInt16? { wirelessPid.flatMap(DeviceEntry.parseHex16) }
    }

    public struct Control: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable { case button, wheel }
        public enum Axis: String, Codable, Sendable { case vertical, horizontal }

        public var id: String
        public var kind: Kind
        public var cgButton: Int?
        public var hidppControlId: String?
        /// Handled inside the mouse (for example a DPI button), so it's never offered actions.
        public var hardwareOnly: Bool?
        public var axis: Axis?
        public var freeSpin: Bool?
        public var touch: Bool?
    }

    public struct HIDPPInfo: Codable, Equatable, Sendable {
        public var `protocol`: String?
        public var expectFeatures: [String]?
    }

    public var id: String
    public var name: String
    public var brand: String
    public var match: [MatchRule]?
    public var template: String?
    public var illustration: String?
    public var controls: [Control]?
    public var hidpp: HIDPPInfo?
    public var source: String

    /// Parses "0x046d"-style IDs. Only lowercase, 4 hex digits (the schema's format).
    public static func parseHex16(_ text: String) -> UInt16? {
        guard text.count == 6, text.hasPrefix("0x") else { return nil }
        let digits = text.dropFirst(2)
        guard digits.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return nil }
        return UInt16(digits, radix: 16)
    }

    public static let validTemplates: Set<String> = ["basic", "everyday", "gaming", "productivity", "ambidextrous", "mmo"]
}
