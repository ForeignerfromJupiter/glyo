import CoreGraphics
import Foundation
import GlideModel
import Testing
@testable import InputCore

/// How the tap routes scroll events in M2.
@Suite struct ScrollRoutingTests {
    private func wheelTick(_ lines: Int32) -> CGEvent {
        CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)!
    }

    @MainActor @Test func mouseTicksAreSwallowedAndSmoothed() {
        let shared = RTShared()
        let driver = ScrollDriver(shared: shared)
        driver.installLinks([])   // no screens in tests: uses the fallback timer, which makes the driver ready
        #expect(driver.isReady)
        let session = TapSession(shared: shared, driver: driver)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false))
        #expect(session.handle(type: .scrollWheel, event: wheelTick(1)) == nil, "the raw tick is replaced by Glide's smooth output")
        withExtendedLifetime(publisher) {}
    }

    @MainActor @Test func trackpadScrollingPassesThroughUntouched() {
        let shared = RTShared()
        let driver = ScrollDriver(shared: shared)
        driver.installLinks([])
        let session = TapSession(shared: shared, driver: driver)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false))
        let trackpad = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 7, wheel2: 0, wheel3: 0)!
        trackpad.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        trackpad.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)
        #expect(session.handle(type: .scrollWheel, event: trackpad)?.takeUnretainedValue() === trackpad)
        #expect(trackpad.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 7)
        withExtendedLifetime(publisher) {}
    }

    @MainActor @Test func reversedMouseWithoutSmoothingIsFlippedInPlace() {
        let shared = RTShared()
        let session = TapSession(shared: shared, driver: nil)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false, defaultFlags: [.reverseVertical]))
        let tick = wheelTick(1)
        let before = tick.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        #expect(session.handle(type: .scrollWheel, event: tick)?.takeUnretainedValue() === tick)
        #expect(tick.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -before)
        withExtendedLifetime(publisher) {}
    }

    @MainActor @Test func passThroughModeChangesNothing() {
        let shared = RTShared()
        let driver = ScrollDriver(shared: shared)
        driver.installLinks([])
        let session = TapSession(shared: shared, driver: driver)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: true, defaultFlags: [.smooth, .reverseVertical]))
        let tick = wheelTick(1)
        #expect(session.handle(type: .scrollWheel, event: tick)?.takeUnretainedValue() === tick)
        #expect(tick.getIntegerValueField(.scrollWheelEventDeltaAxis1) == 1)
        withExtendedLifetime(publisher) {}
    }

    @Test func perDeviceRulesResolveBySender() {
        let snapshot = RuntimeSnapshot(generation: 1, config: RuntimeConfig(
            passThrough: false, defaultFlags: [.smooth],
            deviceRules: [(senderID: 42, flags: [.smooth, .reverseVertical]), (senderID: 7, flags: [])]
        ))
        #expect(snapshot.needsSenderLookup)
        #expect(snapshot.flags(forSender: 42).reversesVertical)
        #expect(snapshot.flags(forSender: 7).isSmooth == false)
        #expect(snapshot.flags(forSender: 999) == [.smooth], "unknown mice use the default")
        #expect(snapshot.flags(forSender: 0) == [.smooth], "unknown sender uses the default")
        let uniform = RuntimeSnapshot(generation: 2, config: RuntimeConfig(passThrough: false, deviceRules: [(senderID: 42, flags: [.smooth])]))
        #expect(uniform.needsSenderLookup == false, "no lookup cost when every mouse uses the default")
    }

    @Test func wheelTickLinesUsesOneTickPerEvent() {
        #expect(wheelTickLines(line: 3, fixed: 9) == 1, "macOS's own line acceleration is replaced by Glide's curve")
        #expect(wheelTickLines(line: -1, fixed: -1) == -1)
        #expect(wheelTickLines(line: 0, fixed: 0.25) == 0.25, "hi-res fractions are kept")
        #expect(wheelTickLines(line: 0, fixed: .nan) == 0)
    }
}
