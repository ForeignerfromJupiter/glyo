import ActionEngine
import AppKit
import DeviceDatabase
import DeviceKit
import GestureEmulation
import GlyoModel
import InputCore
import os
import Profiles
import WindowLogic

/// Why Glyo is currently out of the event path, if it is.
enum PauseReason: Equatable {
    case user
    case emergency
    case safeMode(LaunchGuard.Reason)
}

/// What the menu bar shows.
enum GlyoStatus: Equatable {
    case active
    case paused(PauseReason)
    case needsPermission
    /// macOS kept switching the tap off, so Glyo stepped aside.
    case unstable
}

/// Coordinates the app: permissions, pause state, safe mode and the input path.
///
/// The rule is simple. Glyo is in the event path only when it isn't paused, both permissions
/// are granted, and it hasn't stepped aside. `reconcile()` enforces that rule after every change.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let input = InputController()
    let permissions = PermissionMonitor()
    let devices: DeviceMonitor = {
        do {
            return DeviceMonitor(database: try DeviceDatabase.bundled(userDirectory: AppPaths.devices), supportDirectory: AppPaths.support)
        } catch {
            Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "app").fault("Device database failed to load: \(String(describing: error), privacy: .public)")
            return DeviceMonitor(database: DeviceDatabase(entries: []), supportDirectory: AppPaths.support)
        }
    }()
    let settings = SettingsStore()
    let actions = ActionPerformer()
    let optionsDetector = LogiOptionsDetector()
    let runtime = RuntimeStatus()
    let ring = RingController()
    let smartRing = SmartRing()
    /// A video in front (YouTube, Netflix, IINA…): the horizontal wheel seeks (Nov 13).
    let mediaContext = MediaContext()
    /// On a video site's browse page, the horizontal wheel presses the row's ‹ › arrows (Nov 14).
    let rowPager = RowPager()
    /// Per-mouse pointer speed and acceleration (Dec 4). Undone on pause, quit, emergency off and after a crash.
    let pointer = PointerTuner(journalURL: AppPaths.support.appendingPathComponent("pointer-journal.json"))
    /// How the pointer looks, for every mouse and app (Jan 1). Undone on pause, quit, emergency off and after a crash.
    let looks: PointerLookController = {
        let originals = AppPaths.support.appendingPathComponent("pointer-originals.plist")
        #if DEBUG
        // Scripts and pictures never touch this Mac's real pointer, unless they say so.
        if DevWindow.script != nil || DevMenu.script != nil || DevDemo.script != nil || UserDefaults.standard.string(forKey: "GlyoSnapshot") != nil,
           !UserDefaults.standard.bool(forKey: "GlyoRealPointer") {
            return PointerLookController(originals: FileManager.default.temporaryDirectory.appendingPathComponent("glyo-pretend-\(ProcessInfo.processInfo.processIdentifier).plist"),
                                         access: PretendPointers(isAvailable: !UserDefaults.standard.bool(forKey: "GlyoNoPointerAPI")))
        }
        #endif
        return PointerLookController(originals: originals, access: WindowServerPointers())
    }()
    private(set) lazy var live = LiveInput(shared: input.shared)
    private(set) lazy var referenceRecorder = ReferenceRecorder(input: input)
    private(set) var pauseReason: PauseReason? {
        didSet { if pauseReason != .user { endTimedPause() } }
    }
    private var steppedAside = false
    private var mayChangeLooks = false
    /// Set while a pause from the menu ends by itself (Dec 31).
    private(set) var timedPause: TimedPause?
    private var pauseTimer: DispatchSourceTimer?
    /// The length picked last time, lit in the menu.
    var lastPauseLength: PauseLength {
        UserDefaults.standard.string(forKey: "LastPauseLength").flatMap(PauseLength.init) ?? .hour
    }
    /// Mice and trackpads that have just appeared (Dec 31), see `noteConnections`.
    private var listedDevices: Set<String> = []
    private var awakeMice: Set<String> = []
    private var freshMice: Set<String> = []
    private var settling: DispatchWorkItem?
    private var appleConnected: [String: Date] = [:]
    private var batteryTimer: Timer?
    private let launchedAt = Date()

    private var statusMenu: StatusMenuController!
    private var hotKey: EmergencyHotKey!
    private lazy var launchStore = LaunchGuardStore(directory: AppPaths.support)
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "app")
    /// The one window (`docs/plans/new-window.md`). Everything that leads to a setting opens it, at its place.
    private lazy var window = WindowController(model: WindowModel(store: settings, devices: devices, live: live, runtime: runtime, app: .init(
        deviceLines: { [weak self] in self?.deviceLines() ?? [] },
        mayWriteToMouse: { [weak self] in
            guard let self, !self.optionsDetector.isRunning else { return false }
            return !self.isInSafeMode
        },
        tryRing: { [weak self] in self?.openRing($0, revealNow: true) },
        pause: { [weak self] in
            guard let self, case .paused = self.status else { return nil }
            let now = Date()
            return .init(left: self.timedPause?.longLabel(at: now), fraction: self.timedPause?.fractionLeft(at: now))
        },
        extendPause: { [weak self] in self?.extendPause(minutes: 15) },
        resume: { [weak self] in self?.resume() },
        beginSetup: { [weak self] in self?.beginSetup(deviceID: $0) },
        endSetup: { [weak self] in self?.endSetup(decline: $0) },
        recorder: referenceRecorder,
        aboutThisMac: { [weak self] in
            guard let self else { return "" }
            return Feedback.aboutThisMac(devices: self.devices, optionsPlusRunning: self.optionsDetector.isRunning)
        },
        giveFeedback: { [weak self] in self?.showFeedback($0) },
        isAllowed: { [permissions] in Self.isPretending ? $0 == .accessibility : $0 == .accessibility ? permissions.accessibility : permissions.inputMonitoring },
        allow: { [permissions] in if !Self.isPretending { permissions.request($0) } },
        showInFinder: { [permissions] in permissions.revealAppInFinder() },
        retryLook: { [weak self] in self?.looks.pictures.retry() })))
    /// A developer script plays to the window: nothing real is asked for or listened to.
    private static var isPretending: Bool {
        #if DEBUG
        DevWindow.script != nil
        #else
        false
        #endif
    }
    #if DEBUG
    /// What opened up to 1.0.5, with `-GlyoOldSettings YES`.
    private lazy var old: OldWindows? = OldWindows.isAsked ? OldWindows(app: self) : nil
    #endif
    /// "Report a Problem…" and "Request a Feature…": a filled-in GitHub issue or email the person sends themselves.
    private lazy var problemWindow = feedbackWindow(.problem)
    private lazy var featureWindow = feedbackWindow(.feature)
    private func feedbackWindow(_ kind: Feedback.Kind) -> WindowPresenter<FeedbackView> {
        WindowPresenter(title: kind.title, size: NSSize(width: 520, height: 470)) { [weak self, devices, optionsDetector] in
            FeedbackView(kind: kind,
                         aboutThisMac: Feedback.aboutThisMac(devices: devices, optionsPlusRunning: optionsDetector.isRunning),
                         close: { kind == .problem ? self?.problemWindow.close() : self?.featureWindow.close() })
        }
    }
    /// A mouse whose buttons are being learned in the window. Until that's done Glyo leaves every event alone, so pressing a
    /// button to teach it doesn't also trigger that button's action.
    private var learning: SetupModel?
    private var isLearning: Bool {
        #if DEBUG
        if old?.isLearning == true { return true }
        #endif
        return learning != nil
    }
    /// When the window opens without being asked. The mice it has met are kept beside the settings, not in them.
    private lazy var opensByItself = OpensByItself(met: Set(UserDefaults.standard.stringArray(forKey: Self.metKey) ?? []))
    private static let metKey = "MiceMet"
    private var openingCheck: DispatchWorkItem?
    private var openedByHand = false
    private var hasLaunched = false
    private var terminationSource: DispatchSourceSignal?

    var status: GlyoStatus {
        if let pauseReason { return .paused(pauseReason) }
        #if DEBUG
        if DevMenu.script != nil || DevWindow.script != nil { return DevMenu.pretendStatus }
        #endif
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
        // A crash may have left a mouse with Glyo's pointer settings: put the originals back first.
        pointer.restoreFromJournal()
        looks.pictures.begin { [runtime] worn, trouble in (runtime.pointersWorn, runtime.pointerTrouble) = (worn, trouble) }
        DispatchQueue.main.asyncAfter(deadline: .now() + LaunchGuard.cleanRunSeconds) { [weak self] in
            self?.launchStore.save(LaunchGuard.markClean())
        }

        openedByHand = !LoginItem.isOpeningNow
        NSApp.mainMenu = AppMenu.make(target: self, settings: #selector(openWindow))
        statusMenu = StatusMenuController(app: self)
        hotKey = EmergencyHotKey { [weak self] in self?.toggleEmergencyOff() }
        if !hotKey.register() {
            log.error("Could not register the emergency off shortcut")
        }

        input.onStateChange = { [weak self] state in
            guard let self else { return }
            if state == .unstable {
                self.steppedAside = true
                HUD.show("Glyo stepped aside. macOS kept interrupting it.", symbol: "exclamationmark.triangle")
                // Give back the Logitech buttons and pointer speed too, or they'd do nothing until a resume.
                self.reconcile()
            }
            self.statusMenu.refresh()
        }
        permissions.onChange = { [weak self] in self?.permissionsChanged() }
        permissions.startMonitoring()
        // Device detection only reads from devices, so it runs in safe mode too.
        input.onAction = { [weak self] action, ring in
            // Over Glyo's own window, a press only shows which button it is.
            if self?.window.holdsBackJobs == true { return }
            if let ring { self?.openRing(ring) } else { self?.actions.perform(action) }
            self?.live.noteAction(action)
        }
        input.onWheelLayer = { [weak self] layer, direction in
            self?.actions.performWheelLayer(layer, direction: direction)
            self?.live.noteWheelLayer(layer, direction: direction)
        }
        // The action ring (M6). A press brings its own ring; without one it's the frontmost app's (`openRing`).
        ring.perform = { [weak self] action in
            // Not public: a title can hold a web address, a file name or a script.
            self?.log.notice("Ring runs \(action.title, privacy: .private)")
            self?.actions.perform(action)
        }
        ring.smart = smartRing
        smartRing.perform = { [weak self] action in self?.actions.perform(action) }
        actions.onActionRing = { [weak self] in self?.openRing() }
        ring.onPointerMoved = { [weak self] in self?.looks.effects.pointerJumped() }
        looks.effects.wheelSteps = { [weak self] in
            guard let self, self.input.state == .running else { return nil }
            let s = self.input.shared
            return [s.wheelUp.load(), s.wheelDown.load(), s.wheelLeft.load(), s.wheelRight.load()]
        }
        looks.onEscapeWorks = { [runtime] works in runtime.escapeWorks = works }
        looks.onEscape = { [weak self] in self?.settings.settings.pointerLook.effects.remove(.spotlight) }
        // A spotlight never comes back by itself: nobody starts a Mac in the dark.
        if settings.settings.pointerLook.effects.contains(.spotlight) { settings.settings.pointerLook.effects.remove(.spotlight) }
        actions.onPageRow = { [weak self] direction in self?.rowPager.step(direction) }
        input.onHoldRelease = { [weak self] in self?.ring.holdReleased() }
        // While the ring is open, the wheel turns its dials or moves its highlight.
        ring.onOpenChange = { [weak self] open in self?.input.setRingCapturesWheel(open) }
        input.onRingScroll = { [weak self] direction in self?.ring.scrolled(direction) }
        actions.onLogitechAction = { [weak self] action in
            self?.devices.performLogitech(action == .toggleWheelMode ? .toggleWheelMode : .nextDPI)
        }
        devices.onChange = { [weak self] in
            self?.noteConnections()
            self?.applySettings()
        }
        devices.onLogitechChange = { [weak self] id, old, new in self?.logitechChanged(id: id, old: old, new: new) }
        settings.onChange = { [weak self] in self?.applySettings() }
        live.onWatchingChange = { [weak self] in self?.applyLogitech() }
        optionsDetector.onChange = { [weak self] in
            guard let self else { return }
            self.runtime.logiOptionsRunning = self.optionsDetector.isRunning
            self.devices.setLogitechStandAside(self.optionsDetector.isRunning)
            self.applyLogitech()
            self.applyPointer()
            self.statusMenu.refresh()
            if self.optionsDetector.isRunning {
                HUD.show("Another mouse app is running\nIt and Glyo will fight over your mouse. Quit it to use Glyo.", symbol: "exclamationmark.triangle")
            }
        }
        optionsDetector.start()
        runtime.logiOptionsRunning = optionsDetector.isRunning
        // Before any mouse is opened: if Options+ is running, Glyo never writes to Logitech mice.
        devices.setLogitechStandAside(optionsDetector.isRunning)
        if !devices.leftoverDiverts.isEmpty {
            log.notice("A previous run left Logitech controls taken over; they're released as each mouse connects")
        }
        #if DEBUG
        if DevDemo.script != nil { devices.startWithDemoMouse() } else if DevMenu.script == nil, DevWindow.script == nil || DevWindow.isReal { devices.start() }
        #else
        devices.start()
        #endif
        watchFrontmostApp()
        applySettings()
        // Batteries only macOS knows (an external trackpad, other Bluetooth mice): now and then, and when the menu opens.
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.devices.refreshBatteries() }
        }
        batteryTimer?.tolerance = 10 * 60

        #if DEBUG
        // Developer shortcut: `-GlyoAppearance light` (or `dark`) forces Glyo's look, for screenshots.
        switch UserDefaults.standard.string(forKey: "GlyoAppearance") {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        if UserDefaults.standard.bool(forKey: "GlyoSelfTest") { runSelfTest() }
        // Developer shortcut: `-GlyoDrive "<commands>"` replays input after launch (see DevDriver).
        if let script = UserDefaults.standard.string(forKey: "GlyoDrive") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { DevDriver.run(script) }
        }
        #endif
        // `kill` / `pkill` (SIGTERM, also used by `make run`) quits cleanly, so Logitech buttons are handed back.
        signal(SIGTERM, SIG_IGN)
        let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        term.setEventHandler { NSApp.terminate(nil) }
        term.resume()
        terminationSource = term
        #if DEBUG
        // Developer shortcut: `-GlyoOpenSetup YES` opens setup for the first mouse.
        if UserDefaults.standard.bool(forKey: "GlyoOpenSetup") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, let device = self.devices.configurableDevices.first else { return }
                self.showSetup(deviceID: device.id)
            }
        }
        // Developer shortcut: `-GlyoDumpMenus com.apple.finder` logs how many menu items Glyo can read in that app.
        if let id = UserDefaults.standard.string(forKey: "GlyoDumpMenus"),
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            let nodes = MenuNode.read(pid: app.processIdentifier)
            func count(_ n: [MenuNode]) -> Int { n.reduce(0) { $0 + 1 + count($1.children) } }
            let sample = nodes.first.map { $0.title + ": " + $0.children.prefix(4).map(\.title).joined(separator: ", ") } ?? "none"
            log.notice("Menus of \(id, privacy: .public): \(nodes.count) top-level, \(count(nodes)) items; \(sample, privacy: .public)")
        }
        // Developer shortcut: `-GlyoOpenRing YES` shows the action ring in the middle of the screen at launch.
        if UserDefaults.standard.bool(forKey: "GlyoOpenRing") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let frame = NSScreen.main?.frame else { return }
                self?.openRing(at: NSPoint(x: frame.midX, y: frame.midY), revealNow: true)
            }
        }
        // `-GlyoOldSettings YES -GlyoOpenSettings Devices` opens a page of the old Settings at launch.
        if let old, let page = UserDefaults.standard.string(forKey: "GlyoOpenSettings") {
            SettingsView.initialSection = SettingsView.Section(rawValue: page) ?? .devices
            old.showSettings()
        }
        // `-GlyoOpenFeedback problem|feature` opens that feedback window at launch.
        if let kind = UserDefaults.standard.string(forKey: "GlyoOpenFeedback") {
            showFeedback(kind == "problem" ? .problem : .feature)
        }
        DevSnapshot.scheduleIfAsked()
        // `-GlyoDemoRing "…"` plays the ring for a recording, in safe mode so nothing reaches the mouse.
        if DevDemo.script != nil {
            pauseReason = .safeMode(.optionKeyHeld)
            DevDemo.runIfAsked(ring)
        }
        #endif

        if let reason = decision.safeModeReason {
            pauseReason = .safeMode(reason)
            log.notice("Starting in safe mode")
        }
        // Only now is it known whether this is safe mode.
        mayChangeLooks = true
        reconcile()
        Updater.start()

        if case .safeMode(let reason) = pauseReason, mayInterrupt {
            showSafeModeAlert(reason: reason)
        }
        #if DEBUG
        if DevWindow.isAsked { DevWindow.run(self, controller: window) }
        #endif
        // Only now: what it says depends on everything above, and the question about safe mode comes first.
        hasLaunched = true
        openByItself()
        PerformanceSampler.noteLaunchFinished()
        if let seconds = PerformanceSampler.launchSeconds {
            log.notice("Launched in \(Int(seconds * 1000)) ms, memory \(Int(PerformanceSampler.memoryMB())) MB")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Leave the event path first, so no button or modifier can stay held (PRD safety).
        input.stop()
        // Then hand every Logitech button and wheel back to the mice (PRD: release all diverts on quit).
        devices.releaseLogitechInputAndWait()
        pointer.restoreAll()
        looks.stop()
        settings.saveIfNeeded()
        hotKey?.unregister()
        launchStore.save(LaunchGuard.markClean())
    }

    // MARK: State changes

    /// Rebuilds what the RT thread works from, after any settings or device change. It applies within a
    /// frame (lock-free snapshot swap).
    func applySettings() {
        // Another mouse was turned on: one that only worked because it was alone is off again.
        settings.lentMice = mouseSwitch.lentAfter(connecting: [])
        let mice = devices.configurableDevices
        let connected = mice.map { (id: $0.id, senderIDs: $0.senderIDs) }
        // Buttons that send keystrokes (learned in setup): only from that mouse's own interfaces.
        let keyButtons = mice.flatMap { device in
            (device.entry?.controls ?? []).compactMap { c -> (senderIDs: [UInt64], keyCode: Int, button: Int)? in
                guard let key = c.keyCode, let button = c.cgButton else { return nil }
                return (device.senderIDs, key, button)
            }
        }
        // Profiles (M6): the frontmost app's settings, with variants for mice and displays that have their own.
        let app = runtime.frontmostApp
        updateMediaContext()
        input.apply(ProfileCompiler.compile(settings.effective, app: app, off: mouseSwitch.offNow, devices: connected,
                                            displays: DisplayList.current().map(\.info), passThrough: isLearning,
                                            mediaContext: mediaContext.isMedia, browseRows: mediaContext.isBrowse,
                                            keyButtons: keyButtons))
        if let pid = mediaContext.browserPID { rowPager.prepare(pid) }
        runtime.activeProfileIDs = ProfileResolver.matching(settings.settings, ProfileContext(app: app)).map(\.id)
        // Clipboard history runs only while some ring has a Clipboard group (privacy, idle CPU).
        let rings = [settings.settings.ring] + settings.settings.profiles.compactMap(\.ring)
        if rings.contains(where: { $0.slots.contains(.smart(.clipboard)) }) { smartRing.clipboard.start() } else { smartRing.clipboard.stop() }
        statusMenu?.refresh()
        applyLogitech()
        applyPointer()
        applyLooks()
        openByItself()
    }

    /// Pages are looked at only while something uses the answer: Glyo is active and a video setting is on.
    private func updateMediaContext() {
        let s = settings.settings
        mediaContext.volumeEnabled = s.mediaVolume
        input.setVideoWaitsForPause(s.mediaVolumeWaits)
        mediaContext.isEnabled = status == .active && (s.mediaSeek || s.mediaVolume)
    }

    // MARK: Profiles (M6)

    /// Switching apps switches profiles. Compiling is a few microseconds and the hand-off to the RT thread is a
    /// pointer swap, so the new app's settings are in place before its first event.
    private func watchFrontmostApp() {
        mediaContext.onChange = { [weak self] in self?.applySettings() }
        // Volume over a video player (Nov 17): where the player is goes straight to the RT thread (one atomic).
        mediaContext.onPlayerFrame = { [input] frame in input.setVideoRegion(frame) }
        noteFrontmost(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.noteFrontmost(app) }
        }
        // Displays added, removed or rearranged: display profiles move with them.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applySettings()
                self?.looks.effects.screensChanged()
                self?.looks.pictures.lookSoon()
            }
        }
    }

    /// A press brings its own ring, because only it knows which mouse it came from.
    func openRing(_ own: ActionRingConfig? = nil, at point: NSPoint = NSEvent.mouseLocation, revealNow: Bool = false) {
        let config = own ?? ProfileResolver.resolve(settings.settings, ProfileContext(app: runtime.frontmostApp)).ring
        log.notice("Ring opens over \(self.runtime.frontmostApp ?? "?", privacy: .private)")
        ring.open(config, at: point, revealNow: revealNow)
    }

    private func noteFrontmost(_ app: NSRunningApplication?) {
        let id = app?.bundleIdentifier
        guard id != runtime.frontmostApp else { return }
        mediaContext.follow(app)
        runtime.frontmostApp = id
        runtime.frontmostAppName = app?.localizedName
        applySettings()
    }

    // MARK: The window

    /// Settings…, Cmd-comma, and opening Glyo again from Finder or the Dock.
    @objc func openWindow() {
        #if DEBUG
        if let old { old.showSettings(); return }
        #endif
        window.show()
    }

    /// Glyo is running already and somebody opens it again: with no window of its own that looked like nothing happened.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openWindow()
        return false
    }

    /// The whole mouse with "Glyo needs permission" beside it.
    func showPermissions(takesKeyboard: Bool = true) {
        #if DEBUG
        if let old { old.showPermissionGuide(); return }
        #endif
        window.show(.home, takesKeyboard: takesKeyboard)
    }

    /// The page where you press each button of this mouse once. That needs the permissions, so without them it's those first.
    func showSetup(deviceID: String, takesKeyboard: Bool = true) {
        guard isAllowed else { return showPermissions(takesKeyboard: takesKeyboard) }
        #if DEBUG
        if let old { old.openSetup(deviceID: deviceID); return }
        #endif
        window.show(.setup(deviceID), takesKeyboard: takesKeyboard)
    }

    private var isAllowed: Bool { Self.isPretending ? status != .needsPermission : permissions.allGranted }
    /// Seconds since the last key in any app. Only how long ago: which key it was, macOS doesn't say and Glyo doesn't ask.
    private var sinceKey: Double {
        #if DEBUG
        if let typed = DevWindow.typed { return typed }
        #endif
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
    }

    /// Nothing opens over a recording, a picture or a script.
    private var mayInterrupt: Bool {
        #if DEBUG
        UserDefaults.standard.string(forKey: "GlyoSnapshot") == nil && DevDemo.script == nil && DevMenu.script == nil && (!DevWindow.isAsked || DevWindow.typed != nil)
        #else
        true
        #endif
    }

    /// For a missing permission and for a mouse Glyo hasn't met. `OpensByItself` says when, and that it's only once.
    func openByItself() {
        openingCheck?.cancel()
        openingCheck = nil
        guard hasLaunched, mayInterrupt, !isLearning else { return }
        let declined = settings.settings.setupDeclined
        let answer = opensByItself.next(.init(
            time: ProcessInfo.processInfo.systemUptime, isAllowed: isAllowed, isWorking: pauseReason == nil && !steppedAside,
            newMice: devices.configurableDevices.filter { !declined.contains($0.id) }.compactMap(OpensByItself.Mouse.init),
            sinceKey: sinceKey,
            isInFront: window.isInFront || (openedByHand && !Self.isPretending && launchedAt.timeIntervalSinceNow > -10), window: window.use))
        switch answer {
        case .no: break
        case .wait:
            let check = DispatchWorkItem { [weak self] in self?.openByItself() }
            openingCheck = check
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: check)
        case let .open(.permission, takesKeyboard):
            log.notice("The window opens by itself: a permission is missing")
            showPermissions(takesKeyboard: takesKeyboard)
        case let .open(.newMouse(id), takesKeyboard):
            log.notice("The window opens by itself: a mouse Glyo hasn't met")
            saveMet()
            showSetup(deviceID: id, takesKeyboard: takesKeyboard)
        }
    }

    private func saveMet() { UserDefaults.standard.set(opensByItself.met.sorted(), forKey: Self.metKey) }

    // MARK: Learning a mouse (M5)

    private func beginSetup(deviceID: String) -> SetupModel? {
        guard let device = devices.devices.first(where: { $0.id == deviceID }) else { return nil }
        endSetup(decline: false)
        if let mouse = OpensByItself.Mouse(device) {
            opensByItself.shown(mouse)
            saveMet()
        }
        let model = SetupModel(device: device, templates: devices.database.templates.map(SetupWords.inOrder), userDirectory: AppPaths.devices)
        model.beginsAtOnce = true
        if let maker = settings.settings.deviceSettings(for: deviceID).maker { model.brand = maker }
        model.onFinish = { [weak self] entry in
            guard let self, entry != nil else { return }
            self.reloadDatabase()
            // What setup wrote down counts now.
            if self.settings.settings.deviceSettings(for: deviceID).maker != nil { self.settings.updateDevice(deviceID) { $0.maker = nil } }
            self.settings.settings.setupDeclined.remove(deviceID)
            self.endSetup(decline: false)
        }
        learning = model
        applySettings()   // out of the way while learning
        // A script's mouse isn't there to listen to.
        if !Self.isPretending { model.start() }
        model.beginConfirming()
        return model
    }

    /// - Parameter decline: "Do This Later": it doesn't open by itself for this mouse again.
    private func endSetup(decline: Bool) {
        guard let model = learning else { return }
        model.stop()
        learning = nil
        if decline, model.device.identification == .needsSetup { settings.settings.setupDeclined.insert(model.device.id) }
        applySettings()   // back in the event path
    }

    func reloadDatabase() {
        do {
            devices.reload(database: try DeviceDatabase.bundled(userDirectory: AppPaths.devices))
        } catch {
            log.error("Reloading the device list failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Tells each Logitech mouse what Glyo needs from it (PRD F8). Buttons are taken over only while they
    /// have something to do and Glyo is active. While the window shows the mouse, the
    /// gesture button and thumb wheel are taken over too, so pressing them lights up the drawing.
    func applyLogitech() {
        let s = settings.settings
        let active = status == .active
        var safeMode = false
        if case .safeMode = pauseReason { safeMode = true }
        let previewing = live.isWatching
        let app = runtime.frontmostApp
        let displays = DisplayList.current().map(\.id)
        let off = mouseSwitch.offNow
        var desired: [String: LogitechDesired] = [:]
        for device in devices.configurableDevices where device.vendorID == 0x046D {
            // From the profile in use, not just the global settings: a button set only for one app counts there.
            let needs = LogitechNeeds.resolve(s, app: app, device: device.id, displays: displays)
            var divert: [UInt16: Bool] = [:]
            for number in [VirtualButton.gesture, VirtualButton.modeShift] {
                guard let cid = VirtualButton.controlID(for: number) else { continue }
                // The SmartShift button keeps its own job during preview unless it has an action.
                let preview = previewing && number == VirtualButton.gesture
                if let movement = needs.buttons[number] ?? (preview ? false : nil) { divert[cid] = movement }
            }
            let thumb = needs.thumbWheel || previewing
            let logitech = s.logitech(for: device.id)
            // Finer wheel steps only while Glyo smooths this mouse: the steps are fractions only Glyo understands.
            let finerWheel = logitech.hiResWheel == true && s.deviceSettings(for: device.id).smoothScrolling
            let wanted = LogitechDesired(settings: logitech, divert: divert, divertThumbWheel: thumb,
                                         reverseThumbWheel: s.deviceSettings(for: device.id).reverseHorizontal,
                                         divertMainWheel: finerWheel)
            // Logi Options+ owns the mouse: hands off entirely. Safe mode writes nothing; a pause, or turning this mouse
            // off, only gives the buttons back.
            if optionsDetector.isRunning {
                desired[device.id] = .handsOff(from: logitech)
            } else {
                desired[device.id] = safeMode ? LogitechDesired() : (active && !off.contains(device.id) ? wanted : wanted.releasingInput)
            }
        }
        devices.setLogitechDesired(desired)
        #if DEBUG
        if DevDemo.script != nil { devices.setDemoDPI(s.logitech(for: "demo").dpi) }
        #endif
    }

    /// Gives each mouse its pointer speed and acceleration. Only while Glyo is active: any pause (including
    /// emergency off and safe mode) and Logi Options+ running put System Settings' values back.
    func applyPointer() {
        guard status == .active, !optionsDetector.isRunning else {
            pointer.restoreAll()
            return
        }
        let s = settings.settings, off = mouseSwitch.offNow
        pointer.apply(devices.configurableDevices.filter { !off.contains($0.id) }.map { (senderIDs: $0.senderIDs, settings: s.pointer(for: $0.id)) })
    }

    /// The arrow and the light around it need no permission, only a Glyo that isn't paused, in safe mode or stepped aside.
    func applyLooks() {
        guard mayChangeLooks else { return }
        looks.apply(settings.settings.pointerLook, isActive: pauseReason == nil && !steppedAside, drawsHere: !isOffInFrontmostApp)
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

    /// Puts Glyo in or out of the event path to match the current state.
    func reconcile() {
        var shouldRun = pauseReason == nil && permissions.allGranted && !steppedAside
        #if DEBUG
        if DevMenu.script != nil || DevWindow.script != nil { shouldRun = false }
        #endif
        if shouldRun, input.state != .running {
            input.start()
        } else if !shouldRun, input.state == .running {
            input.stop()
        }
        runtime.isActive = status == .active
        if runtime.status != status { runtime.status = status }
        updateMediaContext()
        applyLogitech()
        applyPointer()
        applyLooks()
        statusMenu?.refresh()
        openByItself()
    }

    private func permissionsChanged() {
        // Turned off while running: leave the event path. macOS cut Glyo off because of that, so granting it again is enough
        // to go on.
        if !permissions.allGranted { steppedAside = false }
        #if DEBUG
        if permissions.allGranted { old?.permissionsGranted() }
        #endif
        reconcile()
    }

    // MARK: Pausing for a while (Dec 31)

    func pause(for length: PauseLength) {
        UserDefaults.standard.set(length.rawValue, forKey: "LastPauseLength")
        let now = Date()
        pauseReason = .user
        timedPause = length.end(from: now).map { TimedPause(start: now, end: $0) }
        schedulePauseTick()
        reconcile()
    }

    func extendPause(minutes: Double) {
        timedPause?.extend(by: minutes * 60)
        schedulePauseTick()
        statusMenu?.refresh()
    }

    /// Wakes up when the time left changes by a minute, and at the end. It follows the wall clock, so a pause that ends
    /// while the Mac sleeps is over when it wakes.
    private func schedulePauseTick() {
        pauseTimer?.cancel()
        pauseTimer = nil
        guard let pause = timedPause else { return }
        let now = Date()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now() + pause.nextChange(after: now).timeIntervalSince(now), leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.pauseTick() } }
        timer.resume()
        pauseTimer = timer
    }

    private func pauseTick() {
        guard let pause = timedPause else { return }
        if pause.isOver(at: Date()) {
            log.notice("The pause is over")
            resume()
        } else {
            schedulePauseTick()
            statusMenu?.refresh()
        }
    }

    #if DEBUG
    func shortenPauseForTesting(to seconds: Double) {
        timedPause?.extend(by: seconds - 3600)
        schedulePauseTick()
        statusMenu?.refresh()
    }
    func refreshMenuForTesting() { statusMenu?.refresh() }

    /// As if you had gone to that app.
    func pretendFront(_ app: String) {
        runtime.frontmostApp = app
        applySettings()
    }
    #endif

    private func endTimedPause() {
        pauseTimer?.cancel()
        pauseTimer = nil
        timedPause = nil
    }

    // MARK: One mouse on or off (Dec 31)

    var mouseSwitch: MouseSwitch { MouseSwitch(devices: devices, store: settings) }

    func toggleMouse(_ id: String) {
        var new = settings.settings
        MouseSwitch.choose(mouseSwitch.toggled(id), in: &new)
        settings.settings = new
    }

    /// The menu's device lines, also used for the low battery warning in the menu bar.
    func deviceLines() -> [DeviceLine] {
        let mice = mouseSwitch
        return DeviceLines.make(devices.devices, logitech: devices.logitech, off: mice.offNow, onForNow: mice.onForNow, canTurnOff: mice.canTurnOff,
                               partners: mice.group, glyoOn: status == .active && !isOffInFrontmostApp,
                               newlyConnected: Set(appleConnected.filter { $0.value.timeIntervalSinceNow > -5 * 60 }.keys),
                               name: settings.displayName)
    }

    var isOffInFrontmostApp: Bool {
        ProfileResolver.matching(settings.settings, ProfileContext(app: runtime.frontmostApp)).contains(where: \.glyoOff)
    }

    /// A mouse that's off but connects or wakes as the only one works for now, unless 1.0.5 turned it off (`MouseSwitch`). Waits a moment first,
    /// because at launch and after sleep the mice arrive one by one.
    private func noteConnections() {
        let listed = Set(devices.devices.map(\.id))
        if launchedAt.timeIntervalSinceNow < -10 {
            for device in devices.devices where device.isUntouched && !listedDevices.contains(device.id) { appleConnected[device.id] = Date() }
        }
        appleConnected = appleConnected.filter { listed.contains($0.key) }
        listedDevices = listed

        MouseModels.note(devices.configurableDevices)
        // Awake, not listed: a mouse on a receiver stays in the list while it's switched off.
        let mice = mouseSwitch, awake = Set(mice.mice.filter(\.isAwake).map(\.id))
        let new = awake.subtracting(awakeMice)
        awakeMice = awake
        settings.lentMice = mice.lentAfter(connecting: [])
        guard !new.isEmpty else { return }
        freshMice.formUnion(new)
        settling?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.settings.lentMice = self.mouseSwitch.lentAfter(connecting: self.freshMice)
            self.freshMice = []
        }
        settling = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    /// Glyo writes nothing to a mouse then.
    var isInSafeMode: Bool { if case .safeMode = pauseReason { true } else { false } }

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
            HUD.show("Glyo paused\nPress \(EmergencyHotKey.displayString) to resume", symbol: "pause.circle")
        } else {
            resume()
            HUD.show(status == .active ? "Glyo resumed" : "Glyo needs permission", symbol: status == .active ? "play.circle" : "exclamationmark.triangle")
        }
    }

    /// Checks that events Glyo makes from HID++ input reach its own tap (see `DivertedInputSelfTest`).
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

    // MARK: Other windows

    func showFeedback(_ kind: Feedback.Kind) { kind == .problem ? problemWindow.show() : featureWindow.show() }

    private func showSafeModeAlert(reason: LaunchGuard.Reason) {
        let alert = NSAlert()
        alert.messageText = "Glyo started in safe mode"
        switch reason {
        case .repeatedFailedLaunches(let count):
            alert.informativeText = "Glyo didn't start properly the last \(count) times, so it's paused and leaving your mouse alone. You can resume now, or stay paused and resume later from the menu bar."
        case .optionKeyHeld:
            alert.informativeText = "You held Option while opening Glyo, so it's paused and leaving your mouse alone. You can resume now, or later from the menu bar."
        }
        alert.addButton(withTitle: "Resume Normally")
        alert.addButton(withTitle: "Stay Paused")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            resume()
        }
    }
}
