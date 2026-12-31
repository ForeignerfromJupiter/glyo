import GlyoModel

/// What Glyo currently knows about a Logitech mouse's hardware settings (PRD F8), for the settings UI
/// and the menu bar. Filled in by `LogitechController` on its HID++ queue and published on the main thread.
public struct LogitechDeviceState: Equatable, Sendable {
    public struct Battery: Equatable, Sendable {
        /// Exact percentage when the mouse reports one.
        public var percent: Int?
        /// Coarse level when there's no percentage: "Full", "Good", "Low", "Critical".
        public var level: String?
        public var charging: Bool
        public var full: Bool

        public init(percent: Int?, level: String?, charging: Bool, full: Bool = false) {
            self.percent = percent
            self.level = level
            self.charging = charging
            self.full = full
        }

        public var text: String {
            var parts: [String] = []
            if let percent { parts.append("\(percent)%") } else if let level { parts.append(level) }
            if full { parts.append("charged") } else if charging { parts.append("charging") }
            return parts.joined(separator: ", ")
        }
    }

    public struct Wheel: Equatable, Sendable {
        public var freeSpinning: Bool
        /// SmartShift threshold as the mouse stores it (1...255, 0xFF = always ratchet).
        public var autoDisengage: Int
        public var autoDisengageDefault: Int?
        /// Ratchet strength (only on SmartShift with torque, 0x2111).
        public var torque: Int?
        public var supportsTorque: Bool

        public init(freeSpinning: Bool, autoDisengage: Int, autoDisengageDefault: Int? = nil, torque: Int? = nil, supportsTorque: Bool = false) {
            self.freeSpinning = freeSpinning
            self.autoDisengage = autoDisengage
            self.autoDisengageDefault = autoDisengageDefault
            self.torque = torque
            self.supportsTorque = supportsTorque
        }

        public var mode: LogitechSettings.WheelMode {
            if freeSpinning { return .freeSpin }
            return autoDisengage >= 0xFF || autoDisengage == 0 ? .ratchet : .smartShift
        }
    }

    public struct HiResWheel: Equatable, Sendable {
        public var enabled: Bool
        public var multiplier: Int
        public init(enabled: Bool, multiplier: Int) {
            self.enabled = enabled
            self.multiplier = multiplier
        }
    }

    public struct DPI: Equatable, Sendable {
        public var current: Int
        public var defaultValue: Int?
        /// Every value the sensor accepts, ascending.
        public var choices: [Int]
        public init(current: Int, defaultValue: Int?, choices: [Int]) {
            self.current = current
            self.defaultValue = defaultValue
            self.choices = choices
        }
    }

    public struct ReportRate: Equatable, Sendable {
        public var currentMs: Int
        public var choicesMs: [Int]
        public init(currentMs: Int, choicesMs: [Int]) {
            self.currentMs = currentMs
            self.choicesMs = choicesMs
        }
    }

    /// How the sensor is set right now, for putting it back. Nil: this mouse can't set it.
    public struct Sensor: Equatable, Sendable {
        public var dpi: Int?
        public var reportRateMs: Int?
        public init(dpi: Int?, reportRateMs: Int?) {
            self.dpi = dpi
            self.reportRateMs = reportRateMs
        }
    }
    public var sensor: Sensor { Sensor(dpi: dpi?.current, reportRateMs: reportRate?.currentMs) }

    /// One reprogrammable control (0x1B04) on the mouse.
    public struct Control: Equatable, Sendable, Identifiable {
        public var id: UInt16 { cid }
        public var cid: UInt16
        public var divertable: Bool
        public var rawXY: Bool
        /// True while Glyo has taken this control over.
        public var diverted: Bool
        public init(cid: UInt16, divertable: Bool, rawXY: Bool, diverted: Bool) {
            self.cid = cid
            self.divertable = divertable
            self.rawXY = rawXY
            self.diverted = diverted
        }

        public var name: String { LogitechControlNames.name(for: cid) }
    }

    public var battery: Battery?
    public var wheel: Wheel?
    public var hiRes: HiResWheel?
    public var dpi: DPI?
    public var reportRate: ReportRate?
    /// Thumb wheel present (0x2150), and whether it senses touch.
    public var thumbWheelTouch: Bool?
    public var thumbWheelDiverted = false
    public var controls: [Control] = []
    /// Glyo saved the mouse's original values and can put them back.
    public var hasBackup = false
    /// Last problem talking to the mouse, in plain words.
    public var problem: String?

    public init() {}

    public var divertedControls: [Control] { controls.filter(\.diverted) }
}

/// Names for HID++ control IDs (CIDs), from Logitech's public control list.
public enum LogitechControlNames {
    public static func name(for cid: UInt16) -> String {
        switch cid {
        case 0x0050: "Left button"
        case 0x0051: "Right button"
        case 0x0052: "Middle button"
        case 0x0053: "Back button"
        case 0x0056: "Forward button"
        case 0x00C3: "Gesture button"
        case 0x00C4: "SmartShift button"
        case 0x00D7: "Virtual gesture button"
        default: String(format: "Control 0x%04X", cid)
        }
    }
}
