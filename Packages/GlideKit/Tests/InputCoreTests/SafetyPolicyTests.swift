import Foundation
import Testing
@testable import InputCore

private let ms: UInt64 = 1_000_000
private let s: UInt64 = 1_000_000_000

@Suite struct TapRecoveryPolicyTests {
    @Test func singleTimeoutReenablesImmediately() {
        var policy = TapRecoveryPolicy(window: 10 * s)
        #expect(policy.tapDisabledByTimeout(at: 100 * s) == .reenable)
    }

    @Test func repeatedTimeoutsInsideWindowGiveUp() {
        var policy = TapRecoveryPolicy(maxTimeouts: 5, window: 10 * s)
        let decisions = (0..<5).map { policy.tapDisabledByTimeout(at: 100 * s + UInt64($0) * s) }
        #expect(decisions == [.reenable, .reenable, .reenable, .reenable, .giveUp])
    }

    @Test func timeoutsSpreadOutNeverGiveUp() {
        var policy = TapRecoveryPolicy(maxTimeouts: 5, window: 10 * s)
        for i in 0..<50 {
            #expect(policy.tapDisabledByTimeout(at: UInt64(i) * 11 * s + 1) == .reenable)
        }
    }

    @Test func windowRestartsAfterQuietPeriod() {
        var policy = TapRecoveryPolicy(maxTimeouts: 3, window: 10 * s)
        _ = policy.tapDisabledByTimeout(at: 1 * s)
        _ = policy.tapDisabledByTimeout(at: 2 * s)
        // 20 s later the earlier two no longer count.
        #expect(policy.tapDisabledByTimeout(at: 22 * s) == .reenable)
        #expect(policy.tapDisabledByTimeout(at: 23 * s) == .reenable)
        #expect(policy.tapDisabledByTimeout(at: 24 * s) == .giveUp)
    }
}

@Suite struct StallDetectorTests {
    @Test func idleThreadIsNeverStalled() {
        var detector = StallDetector(thresholdNanos: 250 * ms)
        #expect(detector.check(busySinceNanos: 0, nowNanos: 999 * s) == .none)
        #expect(detector.state == .healthy)
    }

    @Test func shortWorkIsNotAStall() {
        var detector = StallDetector(thresholdNanos: 250 * ms)
        #expect(detector.check(busySinceNanos: 10 * s, nowNanos: 10 * s + 200 * ms) == .none)
    }

    @Test func longWorkTripsThenRecovers() {
        var detector = StallDetector(thresholdNanos: 250 * ms)
        #expect(detector.check(busySinceNanos: 10 * s, nowNanos: 10 * s + 300 * ms) == .becameStalled)
        #expect(detector.check(busySinceNanos: 10 * s, nowNanos: 10 * s + 900 * ms) == .none)
        #expect(detector.state == .stalled)
        #expect(detector.check(busySinceNanos: 0, nowNanos: 11 * s) == .recovered)
        #expect(detector.state == .healthy)
    }

    @Test func clockSkewNeverReportsStall() {
        var detector = StallDetector(thresholdNanos: 250 * ms)
        // Stamp written after "now" was read: must not underflow into a huge duration.
        #expect(detector.check(busySinceNanos: 10 * s, nowNanos: 9 * s) == .none)
    }
}

@Suite struct LaunchGuardTests {
    @Test func cleanHistoryStartsNormally() {
        let decision = LaunchGuard.evaluateLaunch(previous: .init(), optionKeyHeld: false)
        #expect(decision.safeModeReason == nil)
        #expect(decision.stateToSave == .init(launchPending: true, consecutiveFailedLaunches: 0))
    }

    @Test func oneFailedLaunchIsTolerated() {
        let decision = LaunchGuard.evaluateLaunch(previous: .init(launchPending: true, consecutiveFailedLaunches: 0), optionKeyHeld: false)
        #expect(decision.safeModeReason == nil)
        #expect(decision.stateToSave.consecutiveFailedLaunches == 1)
    }

    @Test func twoFailedLaunchesInARowTriggerSafeMode() {
        var state = LaunchGuard.State()
        // Launch 1 crashes, launch 2 crashes, launch 3 must be safe mode.
        state = LaunchGuard.evaluateLaunch(previous: state, optionKeyHeld: false).stateToSave
        state = LaunchGuard.evaluateLaunch(previous: state, optionKeyHeld: false).stateToSave
        let third = LaunchGuard.evaluateLaunch(previous: state, optionKeyHeld: false)
        #expect(third.safeModeReason == .repeatedFailedLaunches(2))
    }

    @Test func cleanRunResetsTheCount() {
        var state = LaunchGuard.evaluateLaunch(previous: .init(launchPending: true, consecutiveFailedLaunches: 1), optionKeyHeld: false).stateToSave
        #expect(state.consecutiveFailedLaunches == 2)
        state = LaunchGuard.markClean()
        let next = LaunchGuard.evaluateLaunch(previous: state, optionKeyHeld: false)
        #expect(next.safeModeReason == nil)
        #expect(next.stateToSave.consecutiveFailedLaunches == 0)
    }

    @Test func optionKeyForcesSafeMode() {
        let decision = LaunchGuard.evaluateLaunch(previous: .init(), optionKeyHeld: true)
        #expect(decision.safeModeReason == .optionKeyHeld)
    }

    @Test func storeRoundTrips() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LaunchGuardStore(directory: dir)
        #expect(store.load() == .init())
        store.save(.init(launchPending: true, consecutiveFailedLaunches: 3))
        #expect(store.load() == .init(launchPending: true, consecutiveFailedLaunches: 3))
    }
}
