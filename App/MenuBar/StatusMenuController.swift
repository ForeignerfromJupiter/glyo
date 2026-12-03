import AppKit
import DeviceKit
import GlyoModel
import InputCore
import Profiles
import ServiceManagement

/// The menu bar icon and its menu. The menu is rebuilt each time it opens, so it's always current.
/// Hold ⌥ while clicking the icon to see the debug section.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private unowned let app: AppDelegate
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()

    init(app: AppDelegate) {
        self.app = app
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        refresh()
    }

    /// Updates the icon. The menu itself rebuilds when it opens.
    func refresh() {
        // Glyo's own mark while it runs (dimmed while paused); a warning sign when it needs you.
        let (warning, dimmed, description): (Bool, Bool, String) = switch app.status {
        case .active: (false, false, "Glyo: active")
        case .paused: (false, true, "Glyo: paused")
        case .needsPermission: (true, false, "Glyo: needs permission")
        case .unstable: (true, false, "Glyo: stepped aside")
        }
        if warning {
            let image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: description)
            image?.isTemplate = true
            item.button?.image = image
        } else {
            item.button?.image = MenuBarMark.image(dimmed: dimmed, description: description)
        }
        item.button?.toolTip = description
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let showDebug = NSEvent.modifierFlags.contains(.option)

        menu.addItem(disabled(statusLine))
        addDeviceLines(to: menu)
        if app.optionsDetector.isRunning {
            let item = disabled("Logi Options+ is running and may fight Glyo")
            item.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            menu.addItem(item)
        }
        addProfileLines(to: menu)
        menu.addItem(.separator())

        switch app.status {
        case .active:
            menu.addItem(action("Pause Glyo", #selector(togglePause), key: ""))
        case .paused, .unstable:
            menu.addItem(action("Resume Glyo", #selector(resume), key: ""))
        case .needsPermission:
            menu.addItem(action("Grant Permissions…", #selector(showPermissions), key: ""))
        }
        menu.addItem(disabled("Emergency off: \(EmergencyHotKey.displayString)"))

        menu.addItem(.separator())
        let login = action("Open at Login", #selector(toggleLogin), key: "")
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(login)
        menu.addItem(action("Settings…", #selector(showSettings), key: ","))
        if Updater.isRunning { menu.addItem(action("Check for Updates…", #selector(checkForUpdates), key: "")) }
        menu.addItem(action("Request a Feature…", #selector(requestFeature), key: ""))
        menu.addItem(action("Report a Problem…", #selector(reportProblem), key: ""))

        if showDebug { addDebugSection(to: menu) }

        menu.addItem(.separator())
        menu.addItem(action("Quit Glyo", #selector(quit), key: "q"))
    }

    private var statusLine: String {
        switch app.status {
        case .active: "Glyo is active"
        case .paused(.user): "Glyo is paused"
        case .paused(.emergency): "Glyo is paused (emergency off)"
        case .paused(.safeMode): "Glyo is in safe mode (paused)"
        case .needsPermission: "Glyo needs permission"
        case .unstable: "Glyo stepped aside: macOS kept interrupting it"
        }
    }

    // MARK: Devices (PRD F10: active device and battery)

    private func addDeviceLines(to menu: NSMenu) {
        let mice = app.devices.configurableDevices
        if mice.isEmpty {
            menu.addItem(disabled("No mouse detected"))
            return
        }
        for device in mice.prefix(4) {
            var text = "\(device.name) · \(device.connection.rawValue)"
            if let battery = app.devices.logitech[device.id]?.battery, !battery.text.isEmpty {
                text += " · battery \(battery.text)"
            } else if let battery = device.batteryPercent {
                text += " · \(battery)%"
            }
            if !device.isOnline { text += " · off" }
            if device.identification == .identifying { text += " · identifying…" }
            let item = disabled(text)
            item.image = NSImage(systemSymbolName: device.isOnline ? "computermouse" : "moon.zzz", accessibilityDescription: nil)
            menu.addItem(item)
        }
    }

    // MARK: Profiles (M6, PRD F10: current profile)

    private func addProfileLines(to menu: NSMenu) {
        let names = app.runtime.activeProfileIDs.compactMap { id in app.settings.settings.profiles.first { $0.id == id }?.name }
        let item = disabled("Profile: " + (names.isEmpty ? "Global" : names.joined(separator: " + ")))
        item.image = NSImage(systemSymbolName: "person.crop.rectangle.stack", accessibilityDescription: nil)
        menu.addItem(item)
        if let bundle = app.runtime.frontmostApp, bundle != Bundle.main.bundleIdentifier, let name = app.runtime.frontmostAppName {
            let off = app.settings.settings.profiles.first { $0.match.kind == .app && $0.match.matches(bundle) }?.glyoOff ?? false
            let toggle = action(off ? "Turn Glyo On in \(name)" : "Turn Glyo Off in \(name)", #selector(toggleAppOff), key: "")
            toggle.representedObject = bundle
            toggle.toolTip = "Handy for games and virtual machines. Change it any time in Settings → Profiles."
            menu.addItem(toggle)
        }
    }

    @objc private func toggleAppOff(_ sender: NSMenuItem) {
        guard let bundle = sender.representedObject as? String else { return }
        let store = app.settings
        if let profile = store.settings.profiles.first(where: { $0.match.kind == .app && $0.match.matches(bundle) }) {
            store.updateProfile(profile.id) { $0.glyoOff.toggle() }
        } else {
            store.settings.profiles.append(Profile(name: app.runtime.frontmostAppName ?? bundle, match: .app(bundle), glyoOff: true))
        }
    }

    @objc private func toggleLogin() {
        LoginItem.setEnabled(!LoginItem.isEnabled)
    }

    // MARK: Debug section (⌥)

    private func addDebugSection(to menu: NSMenu) {
        let stats = app.input.stats()
        menu.addItem(.separator())
        menu.addItem(disabled("Debug"))
        menu.addItem(disabled("Events seen: \(stats.eventsSeen)"))
        menu.addItem(disabled("Tap re-enables: \(stats.tapReenables)  ·  Secure-input pauses: \(stats.userInputDisables)"))
        menu.addItem(disabled("Watchdog pass-throughs: \(stats.watchdogTrips)"))
        let l = stats.latency
        menu.addItem(disabled(String(format: "Callback p50 %.1f µs · p99 %.1f µs · max %.1f µs", l.p50Micros, l.p99Micros, l.maxEverMicros)))
        menu.addItem(disabled("(last \(l.sampleCount) events; budget 1000 µs)"))
        // PRD targets: idle CPU < 0.5%, scrolling < 3%, memory < 60 MB, cold launch < 1 s.
        let cpu = PerformanceSampler.cpuPercentSinceLastSample()
        let launch = PerformanceSampler.launchSeconds.map { String(format: "%.2f s", $0) } ?? "?"
        menu.addItem(disabled(String(format: "CPU %.2f%% since last look · memory %.0f MB · launch %@", cpu, PerformanceSampler.memoryMB(), launch)))
        if stats.lastScrollSender != 0 {
            let name = app.devices.devices.first { $0.senderIDs.contains(stats.lastScrollSender) }?.name ?? "unknown device"
            menu.addItem(disabled("Last scroll from: \(name)"))
        } else {
            menu.addItem(disabled("Last scroll from: (only checked when one mouse has its own settings)"))
        }

        if stats.isRecording {
            menu.addItem(action("Stop Scroll Recording and Save (\(stats.recordedSamples) samples)", #selector(stopRecording), key: ""))
        } else {
            menu.addItem(action("Start Scroll Recording", #selector(startRecording), key: ""))
        }
        menu.addItem(action("Show Recordings Folder", #selector(showRecordings), key: ""))
        menu.addItem(action("Simulate 1 s Stall (tests the watchdog)", #selector(simulateStall), key: ""))
    }

    // MARK: Actions

    @objc private func togglePause() { app.togglePause() }
    @objc private func resume() { app.resume() }
    @objc private func showPermissions() { app.showPermissionGuide() }
    @objc private func showSettings() { app.showSettings() }
    @objc private func checkForUpdates() { Updater.checkForUpdates() }
    @objc private func requestFeature() { app.showFeedback(.feature) }
    @objc private func reportProblem() { app.showFeedback(.problem) }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func startRecording() {
        app.input.startRecording()
        HUD.show("Recording scroll input\nKeystrokes are never recorded", symbol: "record.circle")
    }

    @objc private func stopRecording() {
        let recording = app.input.stopRecording(label: "unlabeled")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        let url = AppPaths.recordings.appendingPathComponent("scroll-\(formatter.string(from: recording.recordedAt)).json")
        do {
            try FileManager.default.createDirectory(at: AppPaths.recordings, withIntermediateDirectories: true)
            try recording.encoded().write(to: url, options: .atomic)
            let note = recording.truncated ? " (buffer full, truncated)" : ""
            HUD.show("Saved \(recording.samples.count) scroll samples\(note)", symbol: "checkmark.circle")
        } catch {
            HUD.show("Couldn't save the recording", symbol: "exclamationmark.triangle")
        }
    }

    @objc private func showRecordings() {
        try? FileManager.default.createDirectory(at: AppPaths.recordings, withIntermediateDirectories: true)
        NSWorkspace.shared.open(AppPaths.recordings)
    }

    @objc private func simulateStall() {
        app.input.simulateStall(milliseconds: 1000)
        HUD.show("Stalling the input thread for 1 s\nYour mouse should keep working", symbol: "tortoise")
    }

    // MARK: Helpers

    private func action(_ title: String, _ selector: Selector, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}
