import ActionEngine
import AppKit
import DeviceDatabase
import DeviceKit
import GlideModel
import InputCore
import os

/// Why Glide is currently out of the event path, if it is.
enum PauseReason: Equatable {
    case user
    case emergency
    case safeMode(LaunchGuard.Reason)
}

/// What the menu bar shows.
enum GlideStatus: Equatable {
    case active
    case paused(PauseReason)
    case needsPermission
    /// macOS kept switching the tap off, so Glide stepped aside.
    case unstable
}

/// Coordinates the app: permissions, pause state, safe mode and the input path.
///
/// The rule is simple. Glide is in the event path only when it isn't paused, both permissions
/// are granted, and it hasn't stepped aside. `reconcile()` enforces that rule after every change.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let input = InputController()
    let permissions = PermissionMonitor()
    let devices: DeviceMonitor = {
        do {
            return DeviceMonitor(database: try DeviceDatabase.bundled(), supportDirectory: AppPaths.support)
        } catch {
            Logger(subsystem: "io.github.foreignerfromjupiter.Glide", category: "app").fault("Device database failed to load: \(String(describing: error), privacy: .public)")
            return DeviceMonitor(database: DeviceDatabase(entries: []), supportDirectory: AppPaths.support)
        }
    }()
    let settings = SettingsStore()
    let actions = ActionPerformer()
    let optionsDetector = LogiOptionsDetector()
    let runtime = RuntimeStatus()
    private(set) lazy var live = LiveInput(shared: input.shared)
    private(set) lazy var referenceRecorder = ReferenceRecorder(input: input)
    private(set) var pauseReason: PauseReason?
    private var steppedAside = false

    private var statusMenu: StatusMenuController!
    private var hotKey: EmergencyHotKey!
    private lazy var launchStore = LaunchGuardStore(directory: AppPaths.support)
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glide", category: "app")

    private lazy var permissionGuide = WindowPresenter(title: "Welcome to Glide", size: NSSize(width: 540, height: 400)) { [permissions] in
        PermissionGuideView(monitor: permissions)
    }
    private lazy var settingsWindow = WindowPresenter(title: "Glide Settings", size: NSSize(width: 980, height: 700)) { [devices, settings, referenceRecorder, live, runtime] in
        SettingsView(devices: devices, store: settings, recorder: referenceRecorder, live: live, runtime: runtime)
    }

    var status: GlideStatus {
        if let pauseReason { return .paused(pauseReason) }
        if !permissions.allGranted { return .needsPermission }
        if steppedAside { return .unstable }
        return input.state == .running ? .active : .needsPermission
    }

    // MARK: Launch and quit

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Safe mode check comes first, before anything that could crash (upgrade 6).
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        let decision = LaunchGuard.evaluateLaunch(previous: launchStore.load(), optionKeyHeld: optionHeld)
        launchStore.save(decision.stateToSave)
        DispatchQueue.main.asyncAfter(deadline: .now() + LaunchGuard.cleanRunSeconds) { [weak self] in
            self?.launchStore.save(LaunchGuard.markClean())
        }

        statusMenu = StatusMenuController(app: self)
        hotKey = EmergencyHotKey { [weak self] in self?.toggleEmergencyOff() }
        if !hotKey.register() {
            log.error("Could not register the emergency off shortcut")
        }

        input.onStateChange = { [weak self] state in
            guard let self else { return }
            if state == .unstable {
                self.steppedAside = true
                HUD.show("Glide stepped aside. macOS kept interrupting it.", symbol: "exclamationmark.triangle")
            }
            self.statusMenu.refresh()
        }
        permissions.onChange = { [weak self] in self?.permissionsChanged() }
        permissions.startMonitoring()
        // Device detection only reads from devices, so it runs in safe mode too.
        input.onAction = { [weak self] action in
            self?.actions.perform(action)
            self?.live.noteAction(action)
        }
        input.onWheelLayer = { [weak self] layer, direction in
            self?.actions.performWheelLayer(layer, direction: direction)
            self?.live.noteWheelLayer(layer, direction: direction)
        }
        actions.onLogitechAction = { [weak self] action in
            self?.devices.performLogitech(action == .toggleWheelMode ? .toggleWheelMode : .nextDPI)
        }
        devices.onChange = { [weak self] in self?.applySettings() }
        devices.onLogitechChange = { [weak self] id, old, new in self?.logitechChanged(id: id, old: old, new: new) }
        settings.onChange = { [weak self] in self?.applySettings() }
        live.onWatchingChange = { [weak self] in self?.applyLogitech() }
        optionsDetector.onChange = { [weak self] in
            guard let self else { return }
            self.runtime.logiOptionsRunning = self.optionsDetector.isRunning
            self.statusMenu.refresh()
            if self.optionsDetector.isRunning {
                HUD.show("Logi Options+ is running\nIt and Glide will fight over your mouse. Quit it to use Glide.", symbol: "exclamationmark.triangle")
            }
        }
        optionsDetector.start()
        runtime.logiOptionsRunning = optionsDetector.isRunning
        if !devices.leftoverDiverts.isEmpty {
            log.notice("A previous run left Logitech controls taken over; they're released as each mouse connects")
        }
        devices.start()
        applySettings()

        if UserDefaults.standard.bool(forKey: "GlideSelfTest") { runSelfTest() }
        // Developer shortcut: `open Glide.app --args -GlideOpenSettings Devices` opens a settings page at launch.
        if let page = UserDefaults.standard.string(forKey: "GlideOpenSettings") {
            SettingsView.initialSection = SettingsView.Section(rawValue: page) ?? .devices
            showSettings()
        }

        if let reason = decision.safeModeReason {
            pauseReason = .safeMode(reason)
            log.notice("Starting in safe mode")
        }
        reconcile()

        if !permissions.allGranted {
            permissionGuide.show()
        }
        if case .safeMode(let reason) = pauseReason {
            showSafeModeAlert(reason: reason)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Leave the event path first, so no button or modifier can stay held (PRD safety).
        input.stop()
        // Then hand every Logitech button and wheel back to the mice (PRD: release all diverts on quit).
        devices.releaseLogitechInputAndWait()
        settings.save()
        hotKey?.unregister()
        launchStore.save(LaunchGuard.markClean())
    }

    // MARK: State changes

    /// Rebuilds what the RT thread works from, after any settings or device change. It applies within a
    /// frame (lock-free snapshot swap).
    func applySettings() {
        let connected = devices.configurableDevices.map { (id: $0.id, senderIDs: $0.senderIDs) }
        input.apply(settings.settings.runtimeConfig(devices: connected))
        applyLogitech()
    }

    /// Tells each Logitech mouse what Glide needs from it (PRD F8). Buttons are taken over only while they
    /// have something to do and Glide is active. While the settings window shows the mouse diagram, the
    /// gesture button and thumb wheel are taken over too, so pressing them lights up the drawing.
    func applyLogitech() {
        let s = settings.settings
        let active = status == .active
        var safeMode = false
        if case .safeMode = pauseReason { safeMode = true }
        let previewing = live.isWatching
        var desired: [String: LogitechDesired] = [:]
        for device in devices.configurableDevices where device.vendorID == 0x046D {
            var divert: [UInt16: Bool] = [:]
            for number in [VirtualButton.gesture, VirtualButton.modeShift] {
                guard let cid = VirtualButton.controlID(for: number) else { continue }
                let binding = s.binding(for: number)
                let inChord = s.chords.contains { $0.buttons.contains(number) }
                // The SmartShift button keeps its own job during preview unless it has an action.
                let preview = previewing && number == VirtualButton.gesture
                if !binding.isEmpty || inChord || preview {
                    divert[cid] = binding.hasGestures || binding.dragToPan
                }
            }
            let thumb = !s.binding(for: VirtualButton.thumbTouch).isEmpty || s.thumbWheel != nil || previewing
            let wanted = LogitechDesired(settings: s.logitech(for: device.id), divert: divert, divertThumbWheel: thumb,
                                         reverseThumbWheel: s.deviceSettings(for: device.id).reverseHorizontal)
            // Safe mode writes nothing; a pause only gives the buttons back.
            desired[device.id] = safeMode ? LogitechDesired() : (active ? wanted : wanted.releasingInput)
        }
        devices.setLogitechDesired(desired)
    }

    /// Wheel mode and battery changes go to the live feed.
    private func logitechChanged(id: String, old: LogitechDeviceState?, new: LogitechDeviceState?) {
        guard let new else { return }
        if let before = old?.wheel?.mode, let after = new.wheel?.mode, before != after {
            live.note(symbol: "gearshape.2", text: "Wheel switched to \(after.title)")
        }
        if let before = old?.wheel?.freeSpinning, let after = new.wheel?.freeSpinning, before != after, old?.wheel?.mode == new.wheel?.mode {
            live.note(symbol: "gearshape.2", text: after ? "Wheel is spinning free" : "Wheel ratchet engaged")
        }
        if let battery = new.battery, old?.battery?.charging != battery.charging, old != nil {
            live.note(symbol: "battery.100percent.bolt", text: battery.charging ? "Charging" : "Stopped charging")
        }
        statusMenu?.refresh()
    }

    /// Puts Glide in or out of the event path to match the current state.
    func reconcile() {
        let shouldRun = pauseReason == nil && permissions.allGranted && !steppedAside
        if shouldRun, input.state != .running {
            input.start()
        } else if !shouldRun, input.state == .running {
            input.stop()
        }
        runtime.isActive = status == .active
        applyLogitech()
        statusMenu?.refresh()
    }

    private func permissionsChanged() {
        if permissions.allGranted {
            reconcile()
            if permissionGuide.isVisible {
                // Let the user see "All set" for a moment, then get out of the way.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                    guard let self, self.permissions.allGranted else { return }
                    self.permissionGuide.close()
                }
            }
        } else {
            // A permission was turned off while running: leave the event path and ask again.
            reconcile()
            permissionGuide.show()
        }
    }

    func togglePause() {
        if pauseReason == nil {
            pauseReason = .user
        } else {
            resume()
            return
        }
        reconcile()
    }

    /// Resumes from any pause, including safe mode and stepping aside.
    func resume() {
        pauseReason = nil
        steppedAside = false
        reconcile()
    }

    func toggleEmergencyOff() {
        if pauseReason == nil, !steppedAside {
            pauseReason = .emergency
            reconcile()
            HUD.show("Glide paused\nPress \(EmergencyHotKey.displayString) to resume", symbol: "pause.circle")
        } else {
            resume()
            HUD.show(status == .active ? "Glide resumed" : "Glide needs permission", symbol: status == .active ? "play.circle" : "exclamationmark.triangle")
        }
    }

    /// Checks that events Glide makes from HID++ input reach its own tap (see `DivertedInputSelfTest`).
    private func runSelfTest() {
        let shared = input.shared
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [log] in
            let wheelBefore = shared.wheelLeft.load() + shared.wheelRight.load()
            DivertedInputSelfTest.postButton(VirtualButton.gesture, down: true)
            DivertedInputSelfTest.postThumbStep(1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                let held = shared.pressedButtons.load() & (1 << UInt64(VirtualButton.gesture)) != 0
                let wheel = shared.wheelLeft.load() + shared.wheelRight.load() != wheelBefore
                DivertedInputSelfTest.postButton(VirtualButton.gesture, down: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    let released = shared.pressedButtons.load() & (1 << UInt64(VirtualButton.gesture)) == 0
                    log.notice("Self-test: virtual button seen \(held), released \(released), thumb wheel step seen \(wheel)")
                }
            }
        }
    }

    // MARK: Windows

    func showSettings() { settingsWindow.show() }
    func showPermissionGuide() { permissionGuide.show() }

    private func showSafeModeAlert(reason: LaunchGuard.Reason) {
        let alert = NSAlert()
        alert.messageText = "Glide started in safe mode"
        switch reason {
        case .repeatedFailedLaunches(let count):
            alert.informativeText = "Glide didn't start properly the last \(count) times, so it's paused and leaving your mouse alone. You can resume now, or stay paused and resume later from the menu bar."
        case .optionKeyHeld:
            alert.informativeText = "You held Option while opening Glide, so it's paused and leaving your mouse alone. You can resume now, or later from the menu bar."
        }
        alert.addButton(withTitle: "Resume Normally")
        alert.addButton(withTitle: "Stay Paused")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            resume()
        }
    }
}
