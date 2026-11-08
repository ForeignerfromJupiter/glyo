// Pure decision logic for the tap's safety features. No OS calls, so it can be unit-tested
// with a fake clock.

/// What to do when macOS disables the event tap because a callback took too long.
///
/// PRD: re-enable immediately and log it. If macOS keeps disabling the tap
/// (`maxTimeouts` within `window`), something is badly wrong. We stop fighting, leave the tap
/// off so every event passes through untouched, and tell the user.
public struct TapRecoveryPolicy: Sendable, Equatable {
    public enum Decision: Equatable, Sendable {
        case reenable
        case giveUp
    }

    public let maxTimeouts: Int
    /// In the same time unit as the values passed to `tapDisabledByTimeout(at:)`. The RT thread
    /// uses mach ticks, so it never has to convert on the hot path.
    public let window: UInt64
    private var windowStart: UInt64 = 0
    private var countInWindow: Int = 0

    public init(maxTimeouts: Int = 5, window: UInt64) {
        self.maxTimeouts = maxTimeouts
        self.window = window
    }

    /// Fixed-size state, so this is safe to call on the RT thread.
    public mutating func tapDisabledByTimeout(at now: UInt64) -> Decision {
        if countInWindow == 0 || now &- windowStart > window {
            windowStart = now
            countInWindow = 0
        }
        countInWindow += 1
        return countInWindow >= maxTimeouts ? .giveUp : .reenable
    }

    public mutating func reset() {
        windowStart = 0
        countInWindow = 0
    }
}

/// Watchdog decision: is the RT thread stuck in the middle of a piece of work?
///
/// The RT thread stamps `busySince` when it starts handling an event and clears it to 0
/// when it's done. If a stamp is older than `thresholdNanos`, the thread is stalled. The watchdog
/// then disables the tap, so events flow through macOS untouched, and re-enables it when the
/// stamp clears. An idle thread has no stamp, so it costs nothing.
public struct StallDetector: Sendable, Equatable {
    public enum State: Equatable, Sendable {
        case healthy
        case stalled
    }

    public enum Transition: Equatable, Sendable {
        case none
        case becameStalled
        case recovered
    }

    public let thresholdNanos: UInt64
    public private(set) var state: State = .healthy

    public init(thresholdNanos: UInt64 = 250_000_000) {
        self.thresholdNanos = thresholdNanos
    }

    /// - Parameters:
    ///   - busySinceNanos: 0 if the RT thread is idle, otherwise when its current work started.
    ///   - nowNanos: current time on the same clock.
    public mutating func check(busySinceNanos: UInt64, nowNanos: UInt64) -> Transition {
        let stalledNow = busySinceNanos != 0 && nowNanos > busySinceNanos && nowNanos - busySinceNanos > thresholdNanos
        switch (state, stalledNow) {
        case (.healthy, true):
            state = .stalled
            return .becameStalled
        case (.stalled, false):
            state = .healthy
            return .recovered
        default:
            return .none
        }
    }
}

/// Crash-loop protection (upgrade 6).
///
/// Each launch is marked "pending" until Glide has run cleanly for a while. If the previous
/// launch was still pending, it never got there: it crashed or hung. After `failuresBeforeSafeMode`
/// such launches in a row, start in safe mode (paused, profiles and HID++ writes off).
public struct LaunchGuard: Sendable {
    public struct State: Codable, Equatable, Sendable {
        public var launchPending: Bool
        public var consecutiveFailedLaunches: Int

        public init(launchPending: Bool = false, consecutiveFailedLaunches: Int = 0) {
            self.launchPending = launchPending
            self.consecutiveFailedLaunches = consecutiveFailedLaunches
        }
    }

    public enum Reason: Equatable, Sendable {
        case repeatedFailedLaunches(Int)
        case optionKeyHeld
    }

    public struct LaunchDecision: Equatable, Sendable {
        /// Write this to disk before doing anything risky.
        public var stateToSave: State
        /// Non-nil means start in safe mode.
        public var safeModeReason: Reason?
    }

    public static let failuresBeforeSafeMode = 2
    /// How long Glide must run before a launch counts as clean.
    public static let cleanRunSeconds: Double = 10

    public static func evaluateLaunch(previous: State, optionKeyHeld: Bool) -> LaunchDecision {
        let failures = previous.launchPending ? previous.consecutiveFailedLaunches + 1 : 0
        let reason: Reason?
        if failures >= failuresBeforeSafeMode {
            reason = .repeatedFailedLaunches(failures)
        } else if optionKeyHeld {
            reason = .optionKeyHeld
        } else {
            reason = nil
        }
        return LaunchDecision(
            stateToSave: State(launchPending: true, consecutiveFailedLaunches: failures),
            safeModeReason: reason
        )
    }

    /// Call after `cleanRunSeconds` of normal running, and on a normal quit.
    public static func markClean() -> State {
        State(launchPending: false, consecutiveFailedLaunches: 0)
    }
}
