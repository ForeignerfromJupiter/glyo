import AppKit
import CoreGraphics
import Foundation
import GestureEmulation
import GlyoModel
import os

/// Main-thread owner of Glyo's input path: the RT thread, the event tap, the watchdog and
/// the snapshot hand-off.
///
/// Pausing tears the tap down completely. A paused Glyo is not in the event path at all,
/// so nothing it does can affect your mouse.
@MainActor
public final class InputController {
    public enum State: Equatable, Sendable {
        /// Not in the event path (not started yet, or paused).
        case stopped
        case running
        /// macOS refused to create the tap, almost always because a permission is missing.
        case tapUnavailable
        /// macOS kept disabling the tap, so Glyo stepped out of the event path.
        case unstable
    }

    public struct Stats: Equatable, Sendable {
        public var eventsSeen: UInt64
        public var tapReenables: UInt64
        public var userInputDisables: UInt64
        public var watchdogTrips: UInt64
        public var latency: LatencySummary
        public var isRecording: Bool
        public var recordedSamples: Int
        /// Event-service ID of the last mouse looked up (0 if lookups are off). Matched to a device in the UI.
        public var lastScrollSender: UInt64
    }

    public let shared = RTShared()
    public private(set) var state: State = .stopped {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    public var onStateChange: ((State) -> Void)?

    private let rt = RealtimeThread()
    private let publisher: SnapshotPublisher
    private let driver: ScrollDriver
    private let buttons: ButtonDriver
    private var actionSource: DispatchSourceUserDataAdd?
    /// Recent action tables by snapshot generation, so a message always finds the actions it meant.
    private var actionTables: [UInt64: (actions: [GlyoAction], rings: [Int: ActionRingConfig])] = [:]
    /// Called on the main thread for each action the RT thread asks for.
    /// The second is the ring that press opens, when it opens one.
    public var onAction: ((GlyoAction, ActionRingConfig?) -> Void)?
    /// Called on the main thread for each discrete wheel-layer step.
    public var onWheelLayer: ((WheelLayer, Int) -> Void)?
    /// A button whose hold action fired was released (M6: the action ring chooses on release).
    public var onHoldRelease: (() -> Void)?
    /// One wheel tick while the action ring is open (+1 up, -1 down).
    public var onRingScroll: ((Int) -> Void)?

    /// While the action ring is open, wheel ticks go to it instead of the app (M6).
    public func setRingCapturesWheel(_ on: Bool) {
        shared.ringCapturesWheel.store(on ? 1 : 0)
    }
    /// The video player's frame on screen (top-left origin), or nil. Vertical wheel ticks over it change the
    /// volume (Nov 17). Callable from any thread: it's one atomic store.
    public nonisolated func setVideoRegion(_ rect: CGRect?) {
        guard let rect else { shared.videoRegion.store(0); return }
        shared.videoRegion.store(packVideoRegion(minX: rect.minX, minY: rect.minY, maxX: rect.maxX, maxY: rect.maxY))
    }
    /// Whether scrolling a page keeps going when a video slides under the pointer, until a short pause.
    public func setVideoWaitsForPause(_ on: Bool) {
        shared.videoWaitsForPause.store(on ? 1 : 0)
    }
    private var linksInstalled = false
    private var timedRecordingChecked = false
    private var screenObserver: NSObjectProtocol?
    /// The settings currently handed to the RT thread.
    public private(set) var config = RuntimeConfig(passThrough: false)
    private var session: TapSession?
    private var watchdog: Watchdog?
    /// Ended sessions are kept alive in case a final callback is still in flight on the RT thread.
    private var retiredSessions: [TapSession] = []
    private var healthTimer: Timer?
    private var lastLogged = (reenables: UInt64(0), userInput: UInt64(0), trips: UInt64(0))
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "input")

    public init() {
        publisher = SnapshotPublisher(shared: shared)
        driver = ScrollDriver(shared: shared)
        buttons = ButtonDriver(shared: shared, scroll: driver)
        publish(config)
        installActionSource()
    }

    private func publish(_ config: RuntimeConfig) {
        publisher.publish(config)
        actionTables[publisher.currentGeneration] = (config.actions, config.rings)
        // Keep the last few tables only.
        let keep = Set(actionTables.keys.sorted().suffix(8))
        actionTables = actionTables.filter { keep.contains($0.key) }
    }

    /// The RT thread signals this source (lock-free) after queuing action messages.
    private func installActionSource() {
        let source = DispatchSource.makeUserDataAddSource(queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.drainActions() }
        }
        source.resume()
        actionSource = source
        shared.actions.signal.pointee = Unmanaged.passUnretained(source as AnyObject).toOpaque()
    }

    private func drainActions() {
        shared.actions.drain { packed in
            let message = ActionMessage(packed: packed)
            if message.layer == ActionMessage.holdReleaseLayer {
                onHoldRelease?()
            } else if message.layer == ActionMessage.ringScrollLayer {
                onRingScroll?(Int(message.direction))
            } else if message.layer != 0, let layer = WheelLayer(code: message.layer) {
                onWheelLayer?(layer, Int(message.direction))
            } else if let table = actionTables[message.generation], message.action >= 1, Int(message.action) <= table.actions.count {
                onAction?(table.actions[Int(message.action) - 1], table.rings[Int(message.action)])
            }
        }
    }

    /// Hands new settings to the RT thread (lock-free snapshot swap). Call whenever settings or devices change.
    public func apply(_ config: RuntimeConfig) {
        guard config != self.config else { return }
        self.config = config
        publish(config)
    }

    /// Creates the tap and starts handling events. Returns false if macOS refused, which usually
    /// means Accessibility permission is missing.
    @discardableResult
    public func start() -> Bool {
        if state == .running { return true }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "GlyoCheckScrollLocation") { checkScrollLocationAndExit() }
        #endif
        rt.start()
        installDisplayLinksIfNeeded()
        let buttons = self.buttons
        rt.performAsync { buttons.attach() }

        let session = TapSession(shared: shared, driver: driver, buttons: buttons)
        let refcon = Unmanaged.passUnretained(session).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: TapSession.eventMask,
            callback: TapSession.callback,
            userInfo: refcon
        ) else {
            log.error("Event tap could not be created (permission missing?)")
            state = .tapUnavailable
            return false
        }

        session.port = port
        shared.recoveryGaveUp.store(0)
        shared.watchdogHolding.store(0)
        shared.desiredEnabled.store(1)
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            state = .tapUnavailable
            return false
        }
        rt.add(source)
        CGEvent.tapEnable(tap: port, enable: true)

        let watchdog = Watchdog(session: session)
        watchdog.start()
        self.session = session
        self.watchdog = watchdog
        startHealthTimer()
        log.info("Event tap started")
        state = .running
        if !timedRecordingChecked {
            timedRecordingChecked = true
            startTimedRecordingIfRequested()
        }
        return true
    }

    /// Takes Glyo out of the event path. Safe to call any time, including from emergency off.
    public func stop(reason: State = .stopped) {
        // End any scroll gesture in progress, so no app thinks a finger is still down (PRD safety).
        let driver = self.driver
        let buttons = self.buttons
        rt.performAsync {
            buttons.cancel()
            driver.cancel()
        }
        healthTimer?.invalidate()
        healthTimer = nil
        watchdog?.stop()
        watchdog = nil
        shared.desiredEnabled.store(0)
        if let session, let port = session.port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
            retiredSessions.append(session)
        }
        session = nil
        if state != .stopped || reason != .stopped { log.info("Event tap stopped") }
        state = reason
    }

    public func stats() -> Stats {
        publisher.collectRetired()
        return Stats(
            eventsSeen: shared.eventsSeen.load(),
            tapReenables: shared.tapReenables.load(),
            userInputDisables: shared.userInputDisables.load(),
            watchdogTrips: shared.watchdogTrips.load(),
            latency: LatencySummary.make(fromTicks: shared.latency.recentTicks(), maxEverTicks: shared.latency.maxEverTicks),
            isRecording: shared.recorder.isRecording,
            recordedSamples: shared.recorder.recordedCount,
            lastScrollSender: shared.lastScrollSender.load()
        )
    }

    // MARK: Display links (upgrade 3)

    /// One display link per screen, all running on the RT thread. The driver uses the one under the
    /// pointer, so scrolling matches that screen's refresh rate (60 to 120 Hz).
    private func installDisplayLinksIfNeeded() {
        guard !linksInstalled else { return }
        linksInstalled = true
        installDisplayLinks()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.installDisplayLinks() }
        }
    }

    private func installDisplayLinks() {
        var entries: [(display: CGDirectDisplayID, link: CADisplayLink)] = []
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let link = screen.displayLink(target: driver, selector: #selector(ScrollDriver.step(_:)))
            entries.append((CGDirectDisplayID(number.uint32Value), link))
        }
        let box = UncheckedBox(entries)
        let driver = self.driver
        rt.performAsync { driver.installLinks(box.value) }
        log.info("Display links installed for \(entries.count) screen(s)")
    }

    // MARK: Feel lab recorder (upgrade 5)

    public func startRecording() { shared.recorder.start() }

    public func stopRecording(label: String) -> ScrollRecording {
        shared.recorder.stop(label: label)
    }

    /// Dev launch argument `-GlyoRecordScrollSeconds N`: records scrolling for N seconds from launch and saves it
    /// to Application Support/Glyo/recordings/auto-<date>.json, so a scroll bug can be captured without any clicks.
    private func startTimedRecordingIfRequested() {
        #if DEBUG
        let seconds = UserDefaults.standard.double(forKey: "GlyoRecordScrollSeconds")
        #else
        let seconds = 0.0
        #endif
        guard seconds > 0 else { return }
        startRecording()
        log.info("Timed scroll recording started (\(seconds, privacy: .public) s)")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let recording = self.stopRecording(label: "timed")
                let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("Glyo/recordings", isDirectory: true)
                let stamp = ISO8601DateFormatter().string(from: recording.recordedAt).replacingOccurrences(of: ":", with: "-")
                let url = folder.appendingPathComponent("auto-\(stamp).json")
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try recording.encoded().write(to: url)
                    self.log.info("Timed scroll recording saved: \(recording.samples.count, privacy: .public) samples")
                } catch {
                    self.log.error("Timed scroll recording not saved: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    // MARK: Debug

    /// Dev launch argument `-GlyoCheckScrollLocation YES` (Nov 11, 2026 stuck-cursor bug): posts one zero-distance
    /// scroll event like Glyo's glide frames, stamped 200 pt away from the pointer, logs whether macOS moved the
    /// pointer there, puts the pointer back and quits. The event tap is never started.
    private func checkScrollLocationAndExit() -> Never {
        let start = CGEvent(source: nil)?.location ?? .zero
        let target = CGPoint(x: start.x + 200, y: start.y + 120)
        for (label, momentum, scrollPhase) in [("momentum", Int64(2), Int64(0)), ("changed", Int64(0), Int64(2))] {
            if let event = ScrollGestureEvents.scrollWheel(deltaX: 0, deltaY: 0, pointX: 0, pointY: 0, scrollPhase: scrollPhase,
                                                           momentumPhase: momentum, location: target, flags: CGEventFlags(rawValue: 0)) {
                event.post(tap: .cgSessionEventTap)
            }
            usleep(200_000)
            let after = CGEvent(source: nil)?.location ?? .zero
            // Compared with where it started: the target may be clamped at a screen edge.
            let moved = hypot(after.x - start.x, after.y - start.y) > 2
            log.info("Scroll location check (\(label, privacy: .public)): pointer \(moved ? "MOVED to the event's location" : "stayed put", privacy: .public) (start \(start.x, privacy: .public),\(start.y, privacy: .public) after \(after.x, privacy: .public),\(after.y, privacy: .public))")
            CGWarpMouseCursorPosition(start)
            CGAssociateMouseAndMouseCursorPosition(1)
            usleep(100_000)
        }
        exit(0)
    }

    /// Blocks the RT thread on purpose, so the watchdog can be seen working. Debug menu only.
    public func simulateStall(milliseconds: UInt32) {
        let shared = self.shared
        rt.performAsync {
            shared.busySince.store(MachClock.now())
            usleep(milliseconds * 1000)
            shared.busySince.store(0)
        }
    }

    // MARK: Health check (main thread, once a second)

    private func startHealthTimer() {
        healthTimer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.healthCheck() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        healthTimer = timer
    }

    private func healthCheck() {
        guard state == .running, let session, let port = session.port else { return }
        publisher.collectRetired()

        if shared.recoveryGaveUp.load() == 1 {
            log.fault("macOS kept disabling the event tap (5 times in 10 s); stepping out of the event path")
            stop(reason: .unstable)
            return
        }
        // Re-enable a tap that macOS switched off without telling the callback (for example after
        // secure input), unless the watchdog is deliberately holding it off.
        if shared.watchdogHolding.load() == 0, !CGEvent.tapIsEnabled(tap: port) {
            CGEvent.tapEnable(tap: port, enable: true)
            shared.tapReenables.increment()
        }

        // The RT thread can't log, so the health check reports for it.
        let reenables = shared.tapReenables.load()
        let userInput = shared.userInputDisables.load()
        let trips = shared.watchdogTrips.load()
        if reenables != lastLogged.reenables {
            log.notice("Event tap re-enabled (total \(reenables))")
        }
        if userInput != lastLogged.userInput {
            log.notice("Event tap disabled by user input (total \(userInput))")
        }
        if trips != lastLogged.trips {
            log.error("Watchdog: RT thread stalled; events passed through untouched (total \(trips))")
        }
        lastLogged = (reenables, userInput, trips)
    }
}

/// Moves a non-Sendable value to the RT thread exactly once. The sender never touches it again.
struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}
