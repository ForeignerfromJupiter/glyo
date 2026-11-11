import DeviceKit
import Foundation
import GlideModel
import Observation
import os

/// Loads and saves Glide's settings (Application Support/Glide/settings.json). Every change is saved
/// shortly after it happens and reported through `onChange`, so the RT snapshot updates live.
@MainActor
@Observable
final class SettingsStore {
    var settings: GlideSettings {
        didSet {
            guard settings != oldValue else { return }
            onChange?()
            scheduleSave()
        }
    }

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var saveWork: DispatchWorkItem?
    @ObservationIgnored private let url = AppPaths.support.appendingPathComponent("settings.json")
    @ObservationIgnored private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glide", category: "settings")

    init() {
        if let data = try? Data(contentsOf: url), let loaded = try? JSONDecoder().decode(GlideSettings.self, from: data) {
            settings = loaded
        } else {
            settings = GlideSettings()
        }
    }

    // MARK: Scrolling

    func choose(_ preset: ScrollPreset) {
        settings.scrolling = GlideSettings.Scrolling(preset: preset)
    }

    func update(_ change: (inout ScrollTuning) -> Void) {
        var tuning = settings.scrolling.tuning
        change(&tuning)
        settings.scrolling.tuning = tuning.clamped()
    }

    func deviceSettings(_ id: String) -> DeviceScrollSettings {
        settings.deviceSettings(for: id)
    }

    func updateDevice(_ id: String, _ change: (inout DeviceScrollSettings) -> Void) {
        var device = settings.deviceSettings(for: id)
        change(&device)
        settings.devices[id] = device == .default ? nil : device
    }

    /// The name to show for a mouse: the user's nickname, or the name Glide found.
    func displayName(_ device: PointingDevice) -> String {
        settings.deviceSettings(for: device.id).nickname ?? device.name
    }

    func rename(_ device: PointingDevice, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        updateDevice(device.id) { $0.nickname = trimmed.isEmpty || trimmed == device.name ? nil : trimmed }
    }

    // MARK: Buttons

    func updateButton(_ number: Int, _ change: (inout ButtonBinding) -> Void) {
        var binding = settings.binding(for: number)
        change(&binding)
        settings.buttons.removeAll { $0.button == number }
        if !binding.isEmpty { settings.buttons.append(binding) }
        settings.buttons.sort { $0.button < $1.button }
    }

    // MARK: Saving

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.save() }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(settings).write(to: url, options: .atomic)
        } catch {
            log.error("Saving settings failed: \(String(describing: error), privacy: .public)")
        }
    }
}
