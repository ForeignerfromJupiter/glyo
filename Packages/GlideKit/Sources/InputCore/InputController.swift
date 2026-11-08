import CoreGraphics
import Foundation
import GlideModel
import os

/// Main-thread owner of Glide's input path: the RT thread, the event tap, the watchdog and
/// the snapshot hand-off.
///
/// Pausing tears the tap down completely. A paused Glide is not in the event path at all,
/// so nothing it does can affect your mouse.
@MainActor
public final class InputController {
    public enum State: Equatable, Sendable {
        /// Not in the event path (not started yet, or paused).
        case stopped
        case running
        /// macOS refused to create the tap, almost always because a permission is missing.
        case tapUnavailable
        /// macOS kept disabling the tap, so Glide stepped out of the event path.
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
    }

    public let shared = RTShared()
    public private(set) var state: State = .stopped {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    public var onStateChange: ((State) -> Void)?

    private let rt = RealtimeThread()
    private let publisher: SnapshotPublisher
    private var session: TapSession?
    private var watchdog: Watchdog?
    /// Ended sessions are kept alive in case a final callback is still in flight on the RT thread.
    private var retiredSessions: [TapSession] = []
    private var healthTimer: Timer?
    private var lastLogged = (reenables: UInt64(0), userInput: UInt64(0), trips: UInt64(0))
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glide", category: "input")

    public init() {
        publisher = SnapshotPublisher(shared: shared)
        publisher.publish(passThrough: true)
    }

    /// Creates the tap and starts handling events. Returns false if macOS refused, which usually
    /// means Accessibility permission is missing.
    @discardableResult
    public func start() -> Bool {
        if state == .running { return true }
        rt.start()

        let session = TapSession(shared: shared)
        let refcon = Unmanaged.passUnretained(session).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: TapSession.eventMask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                return Unmanaged<TapSession>.fromOpaque(refcon)
                    ._withUnsafeGuaranteedRef { $0.handle(type: type, event: event) }
            },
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
        return true
    }

    /// Takes Glide out of the event path. Safe to call any time, including from emergency off.
    public func stop(reason: State = .stopped) {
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
            recordedSamples: shared.recorder.recordedCount
        )
    }

    // MARK: Feel lab recorder (upgrade 5)

    public func startRecording() { shared.recorder.start() }

    public func stopRecording(label: String) -> ScrollRecording {
        shared.recorder.stop(label: label)
    }

    // MARK: Debug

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
