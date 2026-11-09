/// Logitech hardware settings for one mouse (PRD F8). Every field is optional: `nil` means
/// "leave the mouse as it is", so Glide only writes what the user actually changed.
public struct LogitechSettings: Codable, Equatable, Hashable, Sendable {
    public enum WheelMode: String, Codable, CaseIterable, Hashable, Sendable {
        /// Ratchet, switching to free-spin when you flick the wheel hard (SmartShift).
        case smartShift
        /// Always free-spinning.
        case freeSpin
        /// Always ratcheted (clicky).
        case ratchet

        public var title: String {
            switch self {
            case .smartShift: "SmartShift (auto)"
            case .freeSpin: "Free-spin"
            case .ratchet: "Ratchet"
            }
        }
    }

    public var wheelMode: WheelMode?
    /// How hard a flick has to be before SmartShift lets the wheel spin free, 1...100 (higher = harder).
    public var smartShiftThreshold: Int?
    /// Ratchet strength on mice with SmartShift torque (0x2111), 1...100.
    public var smartShiftTorque: Int?
    /// High-resolution wheel reports (0x2121).
    public var hiResWheel: Bool?
    /// Pointer resolution.
    public var dpi: Int?
    /// Polling interval in milliseconds (1 = 1000 Hz).
    public var reportRateMs: Int?

    public init(wheelMode: WheelMode? = nil, smartShiftThreshold: Int? = nil, smartShiftTorque: Int? = nil,
                hiResWheel: Bool? = nil, dpi: Int? = nil, reportRateMs: Int? = nil) {
        self.wheelMode = wheelMode
        self.smartShiftThreshold = smartShiftThreshold
        self.smartShiftTorque = smartShiftTorque
        self.hiResWheel = hiResWheel
        self.dpi = dpi
        self.reportRateMs = reportRateMs
    }

    public var isEmpty: Bool { self == LogitechSettings() }
}

/// Logitech buttons that only exist over HID++ get "virtual" button numbers, so they work through the
/// exact same button pipeline (recognizer, gestures, chords, wheel layers) as real buttons.
///
/// Numbers 24...31 are never sent by real mice in practice, and Glide never lets events with these
/// numbers reach apps.
public enum VirtualButton {
    /// MX Master gesture button (thumb rest), HID++ control 0x00C3.
    public static let gesture = 24
    /// Button behind the wheel that switches SmartShift (HID++ control 0x00C4).
    public static let modeShift = 25
    /// Thumb resting on the MX Master thumb wheel (touch sensing).
    public static let thumbTouch = 26

    public static let range = 24...31

    public static func isVirtual(_ button: Int) -> Bool { range.contains(button) }

    /// Fixed numbers per HID++ control ID, so a binding for "the gesture button" works on any mouse that has one.
    public static func number(forControlID cid: UInt16) -> Int? {
        switch cid {
        case 0x00C3: gesture
        case 0x00C4: modeShift
        default: nil
        }
    }

    public static func controlID(for button: Int) -> UInt16? {
        switch button {
        case gesture: 0x00C3
        case modeShift: 0x00C4
        default: nil
        }
    }
}

/// Tags Glide puts on events it creates from HID++ input, so its own event tap recognizes them.
public enum DivertedInput {
    /// Mouse button events for virtual buttons (see `VirtualButton`). "GLIDE" + 0x01.
    public static let buttonUserData: Int64 = 0x474C_4944_4501
    /// Line-scroll events made from the diverted thumb wheel. "GLIDE" + 0x02.
    public static let thumbWheelUserData: Int64 = 0x474C_4944_4502
}
