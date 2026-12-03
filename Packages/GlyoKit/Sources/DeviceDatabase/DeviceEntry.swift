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

        public init(transport: Transport, vendorId: String? = nil, productId: String? = nil, wirelessPid: String? = nil, hidppName: String? = nil) {
            self.transport = transport
            self.vendorId = vendorId
            self.productId = productId
            self.wirelessPid = wirelessPid
            self.hidppName = hidppName
        }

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
        /// For buttons that send a keystroke instead of a mouse button (common on budget gaming mice):
        /// the macOS virtual key code it sends. Learned in setup (M5). `cgButton` is then a virtual number.
        public var keyCode: Int?
        /// Shown instead of a generic name, for example "Side button 3". Set by setup for extra buttons.
        public var label: String?

        public init(id: String, kind: Kind, cgButton: Int? = nil, hidppControlId: String? = nil, hardwareOnly: Bool? = nil,
                    axis: Axis? = nil, freeSpin: Bool? = nil, touch: Bool? = nil, keyCode: Int? = nil, label: String? = nil) {
            self.id = id
            self.kind = kind
            self.cgButton = cgButton
            self.hidppControlId = hidppControlId
            self.hardwareOnly = hardwareOnly
            self.axis = axis
            self.freeSpin = freeSpin
            self.touch = touch
            self.keyCode = keyCode
            self.label = label
        }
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

    public init(id: String, name: String, brand: String, match: [MatchRule]? = nil, template: String? = nil,
                illustration: String? = nil, controls: [Control]? = nil, hidpp: HIDPPInfo? = nil, source: String) {
        self.id = id
        self.name = name
        self.brand = brand
        self.match = match
        self.template = template
        self.illustration = illustration
        self.controls = controls
        self.hidpp = hidpp
        self.source = source
    }

    /// Parses "0x046d"-style IDs. Only lowercase, 4 hex digits (the schema's format).
    public static func hex16(_ value: UInt16) -> String { String(format: "0x%04x", value) }

    public static func parseHex16(_ text: String) -> UInt16? {
        guard text.count == 6, text.hasPrefix("0x") else { return nil }
        let digits = text.dropFirst(2)
        guard digits.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return nil }
        return UInt16(digits, radix: 16)
    }

    public static let validTemplates: Set<String> = ["basic", "travel", "everyday", "gaming", "productivity", "vertical", "trackball", "ambidextrous", "mmo"]
}
