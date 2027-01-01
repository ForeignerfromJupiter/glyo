import DeviceKit
import Foundation
import GlyoModel
import Profiles

/// One change made in the window: what it says at the top right, and exactly what Undo puts back.
///
/// It holds only the settings it touched, before and after, so Undo never takes back something that was changed in
/// another place meanwhile (the menu, or the settings window that's still there).
public struct SettingChange: Equatable, Sendable {
    enum Values: Equatable, Sendable {
        case scrolling(GlyoSettings.Scrolling)
        case device(String, DeviceWheel)
        case video(Bool, waits: Bool)
        case buttons(Buttons)
        case thumbWheel(WheelLayer?, seeks: Bool)
        case pointer(String, DevicePointer)
        case ring(ActionRingConfig)
        case name(String, String?)
        /// Who makes a mouse you taught Glyo.
        case maker(String, String?)
        /// Everything a mouse keeps inside itself. Nil: as it came.
        case logitech(String, LogitechSettings?)
        /// An app, display or mouse with changes of its own, whole, and its place in the list. Nil: there is none.
        case profile(UUID, Profile?, at: Int)
        /// All of them, when a file brings some along.
        case profiles([Profile])
        /// How pages glide to a stop, in every app and in the ones with scrolling of their own.
        case glide(GlyoSettings.Scrolling, [Profile])
        /// The mice Glyo is off for, and the profiles that say so since 1.0.5, when one of those changes along.
        case offMice(Set<String>, [Profile]?)
        /// The one look of the pointer.
        case look(PointerLook)
        /// Everything that's only for one mouse.
        case mouse(String, KeptForMouse)
    }

    /// The jobs of a few buttons, and everything they do together with others.
    struct Buttons: Equatable, Sendable {
        var bindings: [Int: ButtonBinding]
        var chords: [ChordBinding]

        init(_ numbers: Set<Int>, in s: GlyoSettings) {
            bindings = Dictionary(uniqueKeysWithValues: numbers.map { ($0, s.binding(for: $0)) })
            chords = s.chords.filter { !$0.buttons.isDisjoint(with: numbers) }
        }

        func write(to s: inout GlyoSettings) {
            for b in bindings.values { s.set(b) }
            // Where the first of them was, so putting them back leaves the list as it was.
            let mine = s.chords.firstIndex { !$0.buttons.isDisjoint(with: bindings.keys) } ?? s.chords.count
            s.chords.removeAll { !$0.buttons.isDisjoint(with: bindings.keys) }
            s.chords.insert(contentsOf: chords, at: min(mine, s.chords.count))
        }
    }

    /// The part of a mouse's own settings that the pages of its two wheels change.
    struct DeviceWheel: Equatable, Sendable {
        var smooth: Bool, reversed: Bool, sideways: Bool
        var mode: LogitechSettings.WheelMode?, threshold: Int?, torque: Int?, finer: Bool?

        init(_ d: DeviceScrollSettings) {
            smooth = d.smoothScrolling
            reversed = d.reverseVertical
            sideways = d.reverseHorizontal
            mode = d.logitech?.wheelMode
            threshold = d.logitech?.smartShiftThreshold
            torque = d.logitech?.smartShiftTorque
            finer = d.logitech?.hiResWheel
        }

        func write(to d: inout DeviceScrollSettings) {
            d.smoothScrolling = smooth
            d.reverseVertical = reversed
            d.reverseHorizontal = sideways
            var logitech = d.logitech ?? LogitechSettings()
            logitech.wheelMode = mode
            logitech.smartShiftThreshold = threshold
            logitech.smartShiftTorque = torque
            logitech.hiResWheel = finer
            d.logitech = logitech.isEmpty ? nil : logitech
        }
    }

    /// The part that the pointer's page changes.
    struct DevicePointer: Equatable, Sendable {
        var pointer: PointerSettings?, dpi: Int?, reportRateMs: Int?

        init(_ d: DeviceScrollSettings) {
            pointer = d.pointer
            dpi = d.logitech?.dpi
            reportRateMs = d.logitech?.reportRateMs
        }

        func write(to d: inout DeviceScrollSettings) {
            d.pointer = pointer
            var logitech = d.logitech ?? LogitechSettings()
            logitech.dpi = dpi
            logitech.reportRateMs = reportRateMs
            d.logitech = logitech.isEmpty ? nil : logitech
        }
    }

    /// "The wheel now always clicks".
    public var text: String
    /// What was done just before, when one Undo takes all of it back. Oldest first.
    private(set) var earlier: [SettingChange] = []
    var before: Values
    var after: Values
    /// How the wheel itself was set before a change that writes to it. A setting that was never set means "leave the
    /// wheel alone", so putting that back changes nothing on the mouse: these values do.
    public var wheelBefore: LogitechDeviceState.Wheel?
    /// The same for the sensor.
    public var sensorBefore: LogitechDeviceState.Sensor?

    /// The mouse this change belongs to, if it's only for one.
    public var deviceID: String? {
        switch before {
        case let .device(id, _), let .pointer(id, _), let .name(id, _), let .maker(id, _), let .logitech(id, _): id
        default: nil
        }
    }
    public var isNothing: Bool { before == after }

    private func write(_ values: Values, to s: inout GlyoSettings) {
        switch values {
        case let .scrolling(v): s.scrolling = v
        case let .device(id, v):
            var device = s.deviceSettings(for: id)
            v.write(to: &device)
            s.devices[id] = device == .default ? nil : device
        case let .video(volume, waits):
            s.mediaVolume = volume
            s.mediaVolumeWaits = waits
        case let .buttons(v): v.write(to: &s)
        case let .thumbWheel(layer, seeks):
            s.thumbWheel = layer
            s.mediaSeek = seeks
        case let .pointer(id, v):
            var device = s.deviceSettings(for: id)
            v.write(to: &device)
            s.devices[id] = device == .default ? nil : device
        case let .ring(v): s.ring = v
        case let .name(id, v):
            var device = s.deviceSettings(for: id)
            device.nickname = v
            s.devices[id] = device == .default ? nil : device
        case let .maker(id, v):
            var device = s.deviceSettings(for: id)
            device.maker = v
            s.devices[id] = device == .default ? nil : device
        case let .logitech(id, v):
            var device = s.deviceSettings(for: id)
            device.logitech = v
            s.devices[id] = device == .default ? nil : device
        case let .profile(id, v, at):
            if let i = s.profiles.firstIndex(where: { $0.id == id }) {
                if let v { s.profiles[i] = v } else { s.profiles.remove(at: i) }
            } else if let v {
                s.profiles.insert(v, at: min(at, s.profiles.count))
            }
        case let .profiles(v): s.profiles = v
        case let .glide(v, places):
            s.scrolling = v
            s.profiles = places
        case let .offMice(v, places):
            s.offMice = v
            if let places { s.profiles = places }
        case let .look(v): s.pointerLook = v
        case let .mouse(id, v): v.write(id, to: &s)
        }
    }

    public func apply(to s: inout GlyoSettings) { write(after, to: &s) }
    public func undo(in s: inout GlyoSettings) {
        write(before, to: &s)
        for change in earlier.reversed() { change.undo(in: &s) }
    }

    /// False once the same thing was changed somewhere else.
    public func canUndo(in s: GlyoSettings) -> Bool {
        var s = s
        for change in [self] + earlier.reversed() {
            guard change.isThere(in: s) else { return false }
            change.write(change.before, to: &s)
        }
        return true
    }

    public var isForgetting: Bool { if case .mouse = after { true } else { false } }

    /// This mouse was forgotten too, right after the others: one Undo brings them all back.
    public func together(with others: SettingChange) -> SettingChange {
        var whole = self, last = others
        last.earlier = []
        whole.earlier = others.earlier + [last]
        whole.text = "Forgot \(whole.earlier.count + 1) mice"
        return whole
    }

    private func isThere(in s: GlyoSettings) -> Bool {
        switch after {
        case let .scrolling(v): s.scrolling == v
        case let .device(id, v): DeviceWheel(s.deviceSettings(for: id)) == v
        case let .video(volume, waits): s.mediaVolume == volume && s.mediaVolumeWaits == waits
        case let .buttons(v): Buttons(Set(v.bindings.keys), in: s) == v
        case let .thumbWheel(layer, seeks): s.thumbWheel == layer && s.mediaSeek == seeks
        case let .pointer(id, v): DevicePointer(s.deviceSettings(for: id)) == v
        case let .ring(v): s.ring == v
        case let .name(id, v): s.deviceSettings(for: id).nickname == v
        case let .maker(id, v): s.deviceSettings(for: id).maker == v
        case let .logitech(id, v): s.devices[id]?.logitech == v
        case let .profile(id, v, _): s.profiles.first { $0.id == id } == v
        case let .profiles(v): s.profiles == v
        case let .glide(v, places): s.scrolling == v && s.profiles == places
        case let .offMice(v, places): s.offMice == v && places.map { $0 == s.profiles } != false
        case let .look(v): s.pointerLook == v
        case let .mouse(id, v): v.isIn(s, id)
        }
    }

    /// Undo put the settings back, but Glyo may not write to the mouse right now: then it says so. Nil: the mouse is
    /// how it was anyway.
    public func leftOnMouse(_ now: LogitechDeviceState?, name: String, besideAnotherApp: Bool) -> String? {
        let wheel = wheelBefore.map { old in now?.wheel.map { $0.freeSpinning != old.freeSpinning || $0.autoDisengage != old.autoDisengage || $0.torque != old.torque } ?? false } ?? false
        let sensor = sensorBefore.map { $0 != now?.sensor } ?? false
        guard wheel || sensor else { return nil }
        return "Your settings are back. The \(name) itself stays as it is " + (besideAnotherApp
            ? "while another mouse app is running, and follows once that one is closed."
            : "for now, because Glyo is in safe mode and leaves every mouse alone.")
    }

    /// Glyo on or off for a mouse. `MouseSwitch` says which ones go together.
    public static func offMice(_ new: Set<String>, in s: GlyoSettings, text: String) -> SettingChange {
        var next = s
        MouseSwitch.choose(new, in: &next)
        let moves = next.profiles != s.profiles
        return SettingChange(text: text, before: .offMice(s.offMice, moves ? s.profiles : nil), after: .offMice(next.offMice, moves ? next.profiles : nil))
    }

    public static func look(_ new: PointerLook, in s: GlyoSettings, text: String) -> SettingChange {
        SettingChange(text: text, before: .look(s.pointerLook), after: .look(new))
    }

    /// The same drag, a little further: goes back to where the drag began.
    public func continuing(_ earlier: SettingChange) -> SettingChange {
        var whole = self
        whole.before = earlier.before
        whole.wheelBefore = earlier.wheelBefore ?? wheelBefore
        whole.sensorBefore = earlier.sensorBefore ?? sensorBefore
        return whole
    }
}
