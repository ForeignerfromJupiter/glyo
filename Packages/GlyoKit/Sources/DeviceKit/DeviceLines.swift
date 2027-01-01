import Foundation

/// One line of the menu's device list (Dec 31): what it says and what a click does.
public struct DeviceLine: Equatable, Sendable, Identifiable {
    public enum Look: Equatable, Sendable {
        case on, off, asleep
        /// Shown so the person can see it's there. Glyo never changes it (Apple's trackpad and mouse).
        case untouched
    }

    public enum Kind: Equatable, Sendable { case mouse, trackpad, appleMouse }

    public enum Click: Equatable, Sendable { case none, turnOff, turnOn, setUp }

    public struct Battery: Equatable, Sendable {
        public var percent: Int?
        /// "Good", "Low"… from mice that report no number.
        public var word: String?
        public var charging: Bool
        public var isLow: Bool

        public init?(percent: Int?, word: String? = nil, charging: Bool = false) {
            guard percent != nil || word != nil else { return nil }
            self.percent = percent
            self.word = percent == nil ? word : nil
            self.charging = charging
            isLow = !charging && (percent.map { $0 <= DeviceLines.lowBattery } ?? (word == "Low" || word == "Critical"))
        }

        public var text: String { percent.map { "\($0)%" } ?? word ?? "" }
    }

    public var id: String
    public var name: String
    public var detail: String
    public var look: Look
    public var kind: Kind
    public var battery: Battery?
    public var click: Click
    /// Mice that go off and on together with this one.
    public var together: [String]

    public var isLow: Bool { battery?.isLow == true }
}

public enum DeviceLines {
    /// Glyo warns at this battery percentage and below.
    public static let lowBattery = 15

    public static let onForNowText = "On for now, because no other mouse is on"

    /// - Parameters:
    ///   - off: the mice the person turned off.
    ///   - onForNow: turned off, but the only one that's on (`MouseSwitch`).
    ///   - canTurnOff: whether another mouse would stay on.
    ///   - partners: the other mice that go off and on with this one.
    ///   - glyoOn: false while Glyo is paused, off in the app in front, or missing a permission.
    ///   - newlyConnected: Apple devices that say "no setup needed" for a while after they connect.
    public static func make(_ devices: [PointingDevice], logitech: [String: LogitechDeviceState], off: Set<String>, onForNow: Set<String> = [],
                            canTurnOff: (String) -> Bool, partners: (String) -> Set<String>, glyoOn: Bool,
                            newlyConnected: Set<String> = [], name: (PointingDevice) -> String) -> [DeviceLine] {
        let names = Dictionary(devices.map { ($0.id, name($0)) }, uniquingKeysWith: { a, _ in a })
        let rows = devices.filter { $0.connection != .builtIn && !$0.isEmptyReceiver }.map { device -> DeviceLine in
            let state = logitech[device.id]?.battery
            let battery = state.flatMap { DeviceLine.Battery(percent: $0.percent, word: $0.level, charging: $0.charging || $0.full) }
                ?? DeviceLine.Battery(percent: device.batteryPercent)
            var row = DeviceLine(id: device.id, name: name(device), detail: device.connection.rawValue, look: glyoOn ? .on : .off,
                                kind: .mouse, battery: battery, click: .none, together: [])
            if device.isUntouched {
                row.look = .untouched
                row.kind = (device.name.localizedCaseInsensitiveContains("trackpad")) ? .trackpad : .appleMouse
                row.detail = newlyConnected.contains(device.id) ? "Connected, no setup needed" : "Glyo leaves it alone"
            } else if !device.isOnline {
                row.look = .asleep
                row.detail = "Off or asleep"
                // What it said before it went to sleep is old news.
                row.battery = nil
            } else if device.identification == .identifying {
                row.detail = "Getting ready…"
            } else if off.contains(device.id) {
                row.look = .off
                row.detail = "Glyo is off"
                row.click = glyoOn ? .turnOn : .none
            } else {
                if device.identification == .needsSetup {
                    row.detail = "Buttons not set up"
                    row.click = .setUp
                } else if glyoOn, canTurnOff(device.id) {
                    row.click = .turnOff
                }
            }
            if glyoOn, row.look == .on, onForNow.contains(device.id) { row.detail = onForNowText }
            if row.isLow { row.detail = "Battery low" }
            if row.click == .turnOff || row.click == .turnOn {
                row.together = partners(device.id).subtracting([device.id]).compactMap { names[$0] }.sorted()
            }
            return row
        }
        // Whatever needs the person comes first, sleeping mice last; otherwise the order doesn't move.
        func rank(_ row: DeviceLine) -> Int {
            if row.isLow { return 0 }
            if row.click == .setUp { return 1 }
            switch row.look {
            case .on, .off: return 2
            case .untouched: return 3
            case .asleep: return 4
            }
        }
        return rows.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    /// Up to three lines fit. With more, two show and the rest go into a side menu.
    public static func split(_ rows: [DeviceLine]) -> (shown: [DeviceLine], more: [DeviceLine]) {
        rows.count <= 3 ? (rows, []) : (Array(rows.prefix(2)), Array(rows.dropFirst(2)))
    }
}
