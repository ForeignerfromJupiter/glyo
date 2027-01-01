import DeviceKit
import Foundation
import GlyoModel
import Observation
import Profiles
import WindowLogic
import os

/// Loads and saves Glyo's settings (Application Support/Glyo/settings.json). Every change is saved
/// shortly after it happens and reported through `onChange`, so the RT snapshot updates live.
@MainActor
@Observable
final class SettingsStore {
    var settings: GlyoSettings {
        didSet {
            guard settings != oldValue else { return }
            onChange?()
            scheduleSave()
        }
    }

    /// The glide being compared, here or in the main window. Only the scroll engine sees it: it's never saved, so quitting
    /// or crashing halfway through a comparison can't change the user's own setting.
    private(set) var trial = GlideOnTrial() {
        didSet { if trial.curve != oldValue.curve { onChange?() } }
    }
    func tryGlide(_ curve: GlideCurve?, in place: GlideOnTrial.Place) { trial.feel(curve, in: place) }

    /// Mice that are off by choice but work for now, because no other mouse is awake (`MouseSwitch`). Never saved.
    var lentMice: Set<String> = [] {
        didSet { if lentMice != oldValue { onChange?() } }
    }

    /// What the scroll engine runs: the saved settings, plus the glide being tried.
    var effective: GlyoSettings { trial.curve.map(settings.withGlideCurve) ?? settings }

    /// The settings file was damaged, and nobody has read that yet.
    private(set) var unread: UnreadSettings?

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var saveWork: DispatchWorkItem?
    /// The file isn't what's here. While it is, quitting leaves it as it was, also one from an earlier version.
    @ObservationIgnored private var isUnsaved = false
    @ObservationIgnored private let url = AppPaths.support.appendingPathComponent("settings.json")
    @ObservationIgnored private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "settings")

    init() {
        if FileManager.default.fileExists(atPath: url.path) {
            let loaded = (try? Data(contentsOf: url)).map(GlyoSettings.load) ?? (settings: GlyoSettings(), complete: false)
            settings = loaded.settings
            isUnsaved = !loaded.complete
            if !loaded.complete {
                UnreadSettings(copy: Self.keepCopy(of: url, log: log), isAll: loaded.settings == GlyoSettings()).wait(in: AppPaths.support)
            }
        } else {
            settings = GlyoSettings()
            isUnsaved = true
        }
        unread = UnreadSettings.waiting(in: AppPaths.support)
        // An untouched starting ring gets your apps in its app bubbles (saved, so it only happens once).
        let seeded = settings.ring.seedingApps(RingApps.suggested())
        if seeded != settings.ring {
            settings.ring = seeded
            save()
        }
    }

    // MARK: Which profile the pages edit (M6)

    /// The profile the Scrolling and Buttons pages are editing, or nil for the global settings.
    var editingProfileID: UUID?

    var editingProfile: Profile? {
        guard let id = editingProfileID else { return nil }
        return settings.profiles.first { $0.id == id }
    }

    /// What the pages show: the global settings, or the global settings with the edited profile laid over them.
    var scoped: GlyoSettings {
        guard let profile = editingProfile else { return settings }
        var s = settings
        ProfileResolver.apply(profile.overrides, to: &s)
        return s
    }

    /// Changes one profile in place.
    func updateProfile(_ id: UUID, _ change: (inout Profile) -> Void) {
        guard let index = settings.profiles.firstIndex(where: { $0.id == id }) else { return }
        var profile = settings.profiles[index]
        change(&profile)
        settings.profiles[index] = profile
    }

    /// Writes to the edited profile (only what differs from global), or to global.
    private func write(profile change: (inout ProfileOverrides) -> Void, global: () -> Void) {
        if let id = editingProfileID, editingProfile != nil {
            updateProfile(id) { change(&$0.overrides) }
        } else {
            global()
        }
    }

    var scrolling: GlyoSettings.Scrolling {
        get { scoped.scrolling }
        set {
            let base = settings.scrolling
            write(profile: { $0.scrolling = newValue == base ? nil : newValue }, global: { settings.scrolling = newValue })
        }
    }

    var chords: [ChordBinding] {
        get { scoped.chords }
        set {
            let base = settings.chords
            write(profile: { $0.chords = newValue == base ? nil : newValue }, global: { settings.chords = newValue })
        }
    }

    var thumbWheel: WheelLayer? {
        get { scoped.thumbWheel }
        set {
            let base = settings.thumbWheel
            write(profile: { $0.thumbWheel = newValue == base ? nil : .init(layer: newValue) }, global: { settings.thumbWheel = newValue })
        }
    }

    /// The action ring the pages edit: the edited profile's own ring (if it has one) or the global ring.
    var ring: ActionRingConfig {
        get { editingProfile?.ring ?? settings.ring }
        set {
            if let id = editingProfileID, editingProfile != nil {
                let base = settings.ring
                updateProfile(id) { $0.ring = newValue == base ? nil : newValue }
            } else {
                settings.ring = newValue
            }
        }
    }

    func binding(for button: Int) -> ButtonBinding {
        scoped.binding(for: button)
    }

    // MARK: Scrolling

    func choose(_ preset: ScrollPreset) {
        scrolling.choose(preset)
    }

    func update(_ change: (inout ScrollTuning) -> Void) {
        var tuning = scrolling.tuning
        change(&tuning)
        scrolling.tuning = tuning.clamped()
    }

    func deviceSettings(_ id: String) -> DeviceScrollSettings {
        settings.deviceSettings(for: id)
    }

    func updateDevice(_ id: String, _ change: (inout DeviceScrollSettings) -> Void) {
        var device = settings.deviceSettings(for: id)
        change(&device)
        settings.devices[id] = device == .default ? nil : device
    }

    /// The name to show for a mouse: the user's nickname, or the name Glyo found.
    func displayName(_ device: PointingDevice) -> String {
        settings.deviceSettings(for: device.id).nickname ?? device.name
    }

    func rename(_ device: PointingDevice, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        updateDevice(device.id) { $0.nickname = trimmed.isEmpty || trimmed == device.name ? nil : trimmed }
    }

    // MARK: Buttons

    func updateButton(_ number: Int, _ change: (inout ButtonBinding) -> Void) {
        var binding = scoped.binding(for: number)
        change(&binding)
        let global = settings.binding(for: number)
        write(profile: { $0.setBinding(binding == global ? nil : binding, for: number) }, global: {
            settings.buttons.removeAll { $0.button == number }
            if !binding.isEmpty { settings.buttons.append(binding) }
            settings.buttons.sort { $0.button < $1.button }
        })
    }

    // MARK: Saving

    /// Glyo couldn't read all of the file, and the next save replaces it: keep the original beside it first.
    private static func keepCopy(of url: URL, log: Logger) -> URL? {
        do {
            let copy = try UnreadSettings.keepCopy(of: url)
            log.error("Some settings couldn't be read. The original file is kept as \(copy.lastPathComponent, privacy: .public)")
            return copy
        } catch {
            log.error("Some settings couldn't be read, and keeping a copy failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// It has been read. What's there now is the file from here on, so it isn't said again next time.
    func knowsAboutUnread() {
        if unread?.copy != nil { save() }
        UnreadSettings.wasRead(in: AppPaths.support)
        unread = nil
    }

    private func scheduleSave() {
        isUnsaved = true
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.save() }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func saveIfNeeded() { if isUnsaved { save() } }

    func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(settings).write(to: url, options: .atomic)
            isUnsaved = false
        } catch {
            log.error("Saving settings failed: \(String(describing: error), privacy: .public)")
        }
    }
}
