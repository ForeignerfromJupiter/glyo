import DeviceKit
import Foundation
import GlyoModel

/// Everything the pointer's page says, and what each choice changes. All of it is for one mouse.
public struct PointerWords: PageWords, Equatable, Sendable {
    /// The three tiles.
    public enum Feel: CaseIterable, Sendable { case macsOwn, steady, exact }

    /// What System Settings has now.
    public struct System: Equatable, Sendable {
        public var speed: Double, accelerationOff: Bool
        public init(speed: Double, accelerationOff: Bool) {
            self.speed = speed
            self.accelerationOff = accelerationOff
        }
    }

    public var settings: GlyoSettings
    public var deviceID: String
    public var mouseName: String
    public var system: System
    /// What the mouse says about its sensor. Nil: Glyo can't set it.
    public var dpi: LogitechDeviceState.DPI?
    public var rate: LogitechDeviceState.ReportRate?

    public init(settings: GlyoSettings, deviceID: String, mouseName: String, system: System, dpi: LogitechDeviceState.DPI?, rate: LogitechDeviceState.ReportRate?) {
        self.settings = settings
        self.deviceID = deviceID
        self.mouseName = mouseName
        self.system = system
        self.dpi = dpi
        self.rate = rate
    }

    private var pointer: PointerSettings { settings.pointer(for: deviceID) }
    private var logitech: LogitechSettings { settings.logitech(for: deviceID) }

    // MARK: The tiles

    public var feel: Feel { switch pointer.acceleration { case nil: .macsOwn; case .on: .steady; case .off: .exact } }

    public func choosing(_ feel: Feel) -> SettingChange? {
        guard feel != self.feel else { return nil }
        let text = switch feel {
        case .macsOwn: "The pointer now follows System Settings"
        case .steady: "The pointer is now Steady"
        case .exact: "The pointer is now Exact"
        }
        return change(text) {
            // The speed stays, so going to Exact and back to Steady keeps it.
            $0.pointer = feel == .macsOwn ? nil : PointerSettings(acceleration: feel == .steady ? .on : .off, speed: $0.pointer?.speed)
        }
    }

    // MARK: Speed, while it's Steady

    public var speed: Double { pointer.speed ?? system.speed }
    /// "3 of 3", "1.5 of 3".
    public static func speedText(_ speed: Double) -> String { "\(number(speed, 1)) of 3" }

    public func settingSpeed(_ value: Double) -> SettingChange? {
        let range = PointerSettings.speedRange, new = min(max((value * 10).rounded() / 10, range.lowerBound), range.upperBound)
        guard new != pointer.speed else { return nil }
        return change("Pointer speed is now \(Self.speedText(new))") { $0.pointer = PointerSettings(acceleration: .on, speed: new) }
    }

    /// Speed can't go higher, but the sensor can.
    public var pointsToSensor: Bool {
        guard feel == .steady, speed >= PointerSettings.speedRange.upperBound, let dpi, let top = dpi.choices.last else { return false }
        return dpi.current < top
    }

    // MARK: The sensor

    public var sensorTitle: String { feel == .exact ? "Speed, set in the mouse’s sensor" : "Sensor speed" }

    public var sensorNote: String? {
        switch feel {
        case .macsOwn: "This works too. It’s on top of what System Settings does."
        case .steady: nil
        case .exact: "With Exact, this is the only speed there is."
        }
    }

    /// Where on the slider a sensor speed is. By steps, because the mouse only takes its own.
    public func sensorPosition(of value: Int) -> Double {
        guard let dpi, dpi.choices.count > 1 else { return 0 }
        let i = dpi.choices.indices.min { abs(dpi.choices[$0] - value) < abs(dpi.choices[$1] - value) } ?? 0
        return Double(i) / Double(dpi.choices.count - 1)
    }

    public func sensorSpeed(at position: Double) -> Int {
        guard let dpi, let last = dpi.choices.indices.last else { return 0 }
        return dpi.choices[min(max(Int((position * Double(last)).rounded()), 0), last)]
    }

    public func settingSensor(_ value: Int) -> SettingChange? {
        guard let dpi, value != dpi.current || value != logitech.dpi else { return nil }
        return sensor("The sensor is now at \(value) DPI") { $0.dpi = value }
    }

    // MARK: What's said besides

    /// Mac's own: where the speed comes from, and why the pointer shakes when acceleration is off.
    public var systemNote: String? {
        guard feel == .macsOwn else { return nil }
        let set = "The speed comes from System Settings. It’s set to \(Self.number(system.speed, 2)) there"
        return system.accelerationOff ? "\(set), with acceleration off, so small shakes of your hand move the pointer too. Pick Steady to calm them on this mouse." : "\(set)."
    }

    public var offersSteady: Bool { feel == .macsOwn && system.accelerationOff }

    /// Exact on a mouse whose sensor Glyo can't set: there's no speed to choose at all.
    public var noSensorNote: String? {
        feel == .exact && dpi == nil ? "This mouse doesn’t let Glyo change its speed. If it has a speed button, use that. Or pick Steady, which has its own speed." : nil
    }

    private static func number(_ value: Double, _ digits: Int) -> String { value.formatted(.number.precision(.fractionLength(0...digits))) }

    // MARK: How often it reports

    /// Nil when there's nothing to choose.
    public var reports: Sentence? {
        guard let rate, rate.choicesMs.count > 1 else { return nil }
        return Sentence([.text("The \(mouseName) tells the Mac where it is "), bit(.reports, byGlyo: logitech.reportRateMs != nil), .text(".")])
    }

    /// Less often first.
    private var rates: [Int] { (rate?.choicesMs ?? []).filter { $0 > 0 }.sorted(by: >) }

    public func options(for word: WindowWord) -> [Option] {
        guard word == .reports else { return [] }
        return rates.map { Option("\(1000 / $0) times a second", isOn: $0 == rate?.currentMs) }
    }

    public func choosing(_ word: WindowWord, option i: Int) -> SettingChange? {
        guard word == .reports, rates.indices.contains(i), rates[i] != rate?.currentMs else { return nil }
        return sensor("The \(mouseName) now tells it \(1000 / rates[i]) times a second") { $0.reportRateMs = rates[i] }
    }

    // MARK: Making a change

    private func change(_ text: String, _ edit: (inout DeviceScrollSettings) -> Void) -> SettingChange? {
        let old = settings.deviceSettings(for: deviceID)
        var new = old
        edit(&new)
        let change = SettingChange(text: text, before: .pointer(deviceID, .init(old)), after: .pointer(deviceID, .init(new)))
        return change.isNothing ? nil : change
    }

    private func sensor(_ text: String, _ edit: (inout LogitechSettings) -> Void) -> SettingChange? {
        var new = change(text) { d in
            var l = d.logitech ?? LogitechSettings()
            edit(&l)
            d.logitech = l.isEmpty ? nil : l
        }
        new?.sensorBefore = .init(dpi: dpi?.current, reportRateMs: rate?.currentMs)
        return new
    }
}
