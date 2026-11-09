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
            return DeviceMonitor(database: try DeviceDatabase.bundled())
        } catch {
            Logger(subsystem: "io.github.foreignerfromjupiter.Glide", category: "app").fault("Device database failed to load: \(String(describing: error), privacy: .public)")
            return DeviceMonitor(database: DeviceDatabase(entries: []))
        }
    }()
    let settings = SettingsStore()
    let actions = ActionPerformer()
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
    private lazy var settingsWindow = WindowPresenter(title: "Glide Settings", size: NSSize(width: 820, height: 600)) { [devices, settings, referenceRecorder] in
        SettingsView(devices: devices, store: settings, recorder: referenceRecorder)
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
        input.onAction = { [weak self] action in self?.actions.perform(action) }
        input.onWheelLayer = { [weak self] layer, direction in self?.actions.performWheelLayer(layer, direction: direction) }
        devices.onChange = { [weak self] in self?.applySettings() }
        settings.onChange = { [weak self] in self?.applySettings() }
        devices.start()
        applySettings()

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
    }

    /// Puts Glide in or out of the event path to match the current state.
    func reconcile() {
        let shouldRun = pauseReason == nil && permissions.allGranted && !steppedAside
        if shouldRun, input.state != .running {
            input.start()
        } else if !shouldRun, input.state == .running {
            input.stop()
        }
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
