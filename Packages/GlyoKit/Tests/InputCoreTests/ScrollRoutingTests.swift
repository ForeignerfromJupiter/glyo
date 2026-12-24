import CoreGraphics
import Foundation
import GlyoModel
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
        #expect(session.handle(type: .scrollWheel, event: wheelTick(1)) == nil, "the raw tick is replaced by Glyo's smooth output")
        withExtendedLifetime(publisher) {}
    }

    /// M6: while the action ring is open, wheel ticks go to the ring (a message per tick) and never reach the app.
    @MainActor @Test func ringOpenSendsWheelTicksToTheRing() {
        let shared = RTShared()
        let driver = ScrollDriver(shared: shared)
        driver.installLinks([])
        let session = TapSession(shared: shared, driver: driver)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false))
        shared.ringCapturesWheel.store(1)
        #expect(session.handle(type: .scrollWheel, event: wheelTick(1)) == nil)
        #expect(session.handle(type: .scrollWheel, event: wheelTick(-1)) == nil)
        var messages: [ActionMessage] = []
        shared.actions.drain { messages.append(ActionMessage(packed: $0)) }
        #expect(messages.map(\.layer) == [ActionMessage.ringScrollLayer, ActionMessage.ringScrollLayer])
        #expect(messages.map(\.direction) == [1, -1])
        // Closed again: ticks go back to normal scrolling, and the ring hears nothing.
        shared.ringCapturesWheel.store(0)
        _ = session.handle(type: .scrollWheel, event: wheelTick(1))
        messages.removeAll()
        shared.actions.drain { messages.append(ActionMessage(packed: $0)) }
        #expect(messages.isEmpty)
        withExtendedLifetime(publisher) {}
    }

    /// Nov 17: over a video player, the vertical wheel turns the volume (a volume message per tick, the page
    /// doesn't scroll). Off the player, it scrolls as usual.
    @MainActor @Test func wheelOverAVideoTurnsTheVolume() {
        let shared = RTShared()
        let scroll = ScrollDriver(shared: shared)
        scroll.installLinks([])
        let buttons = ButtonDriver(shared: shared, scroll: scroll)
        buttons.attach()
        let session = TapSession(shared: shared, driver: scroll, buttons: buttons)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false))
        shared.videoRegion.store(packVideoRegion(minX: 100, minY: 200, maxX: 900, maxY: 650))
        func tick(_ lines: Int32, at point: CGPoint) -> CGEvent {
            let event = wheelTick(lines)
            event.location = point
            return event
        }
        #expect(session.handle(type: .scrollWheel, event: tick(1, at: CGPoint(x: 400, y: 300))) == nil)
        #expect(session.handle(type: .scrollWheel, event: tick(-1, at: CGPoint(x: 400, y: 300))) == nil)
        var messages: [ActionMessage] = []
        shared.actions.drain { messages.append(ActionMessage(packed: $0)) }
        #expect(messages.map(\.layer) == [WheelLayer.volume.code, WheelLayer.volume.code])
        #expect(messages.map(\.direction) == [1, -1])
        // Below the player: ordinary scrolling, no volume.
        _ = session.handle(type: .scrollWheel, event: tick(1, at: CGPoint(x: 400, y: 700)))
        messages.removeAll()
        shared.actions.drain { messages.append(ActionMessage(packed: $0)) }
        #expect(messages.isEmpty)
        withExtendedLifetime((publisher, buttons)) {}
    }

    /// Dec 24, Ashik's ask: a video that slides under a still pointer doesn't take the wheel from the page. A pause or
    /// a pointer move gives it the volume. With the setting off, it takes the wheel at once, as before.
    @MainActor @Test(arguments: [true, false]) func aVideoSlidingUnderThePointerWaitsForAPause(waits: Bool) {
        let shared = RTShared()
        let scroll = ScrollDriver(shared: shared)
        scroll.installLinks([])
        let buttons = ButtonDriver(shared: shared, scroll: scroll)
        buttons.attach()
        let session = TapSession(shared: shared, driver: scroll, buttons: buttons)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false))
        shared.videoWaitsForPause.store(waits ? 1 : 0)
        func volumeSteps(at point: CGPoint) -> Int {
            let event = wheelTick(-1)
            event.location = point
            #expect(session.handle(type: .scrollWheel, event: event) == nil)
            var count = 0
            shared.actions.drain { if ActionMessage(packed: $0).layer == WheelLayer.volume.code { count += 1 } }
            return count
        }
        let still = CGPoint(x: 400, y: 300)
        #expect(volumeSteps(at: still) == 0, "no video yet: the page scrolls")
        shared.videoRegion.store(packVideoRegion(minX: 100, minY: 200, maxX: 900, maxY: 650))
        #expect(volumeSteps(at: still) == (waits ? 0 : 1))
        #expect(volumeSteps(at: CGPoint(x: 405, y: 303)) == (waits ? 0 : 1), "a little drift is still the same scroll")
        #expect(volumeSteps(at: CGPoint(x: 500, y: 300)) == 1, "the pointer moved on the video: volume")
        session.pageScroll.pauseTicks = 0
        #expect(volumeSteps(at: still) == (waits ? 0 : 1), "the page still glides: not a pause yet")
        scroll.pause()
        #expect(volumeSteps(at: still) == 1, "at rest, after a pause: volume")
        withExtendedLifetime((publisher, buttons)) {}
    }

    @Test func aPageScrollEndsWithAPauseOrAMove() {
        var run = PageScrollRun(pauseTicks: 100)
        #expect(!run.continues(x: 0, y: 0, ticks: 5, moving: false), "nothing scrolled yet")
        run.note(x: 0, y: 0, ticks: 10, moving: false)
        #expect(run.continues(x: 0, y: 0, ticks: 109, moving: false))
        #expect(!run.continues(x: 0, y: 0, ticks: 110, moving: false))
        #expect(run.continues(x: 24, y: 0, ticks: 20, moving: false))
        #expect(!run.continues(x: 25, y: 0, ticks: 20, moving: false))
        #expect(run.continues(x: 0, y: 0, ticks: 500, moving: true), "the page still glides")
        #expect(!run.continues(x: 25, y: 0, ticks: 500, moving: true))
        // Each step keeps the run alive, but drift counts from where it began.
        run.note(x: 20, y: 0, ticks: 100, moving: false)
        #expect(run.continues(x: 20, y: 0, ticks: 190, moving: false))
        #expect(!run.continues(x: 40, y: 0, ticks: 110, moving: false))
    }

    /// Dec 24 review: a hi-res notch begun on the page doesn't finish as a volume step, and an empty wheel event over a
    /// video doesn't count as scrolling the page.
    @MainActor @Test func theFirstVolumeStepNeedsAWholeNotchOfItsOwn() {
        let shared = RTShared()
        let scroll = ScrollDriver(shared: shared)
        scroll.installLinks([])
        let buttons = ButtonDriver(shared: shared, scroll: scroll)
        buttons.attach()
        let session = TapSession(shared: shared, driver: scroll, buttons: buttons)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false))
        shared.videoWaitsForPause.store(1)
        func volumeSteps(_ event: CGEvent) -> Int {
            event.location = CGPoint(x: 400, y: 300)
            _ = session.handle(type: .scrollWheel, event: event)
            var count = 0
            shared.actions.drain { if ActionMessage(packed: $0).layer == WheelLayer.volume.code { count += 1 } }
            return count
        }
        let video = packVideoRegion(minX: 100, minY: 200, maxX: 900, maxY: 650)
        // An idle wheel over the video: an event with no movement, then a real step.
        shared.videoRegion.store(video)
        #expect(volumeSteps(wheelTick(0)) == 0)
        #expect(volumeSteps(wheelTick(-1)) == 1)
        // Fourteen fifteenths of a notch on the page, a pause, then one more step over the video.
        shared.videoRegion.store(0)
        for _ in 0..<14 { #expect(volumeSteps(hiResStep(-1.0 / 15)) == 0) }
        shared.videoRegion.store(video)
        scroll.pause()
        session.pageScroll.pauseTicks = 0
        #expect(volumeSteps(hiResStep(-1.0 / 15)) == 0)
        for _ in 0..<13 { #expect(volumeSteps(hiResStep(-1.0 / 15)) == 0) }
        #expect(volumeSteps(hiResStep(-1.0 / 15)) == 1)
        withExtendedLifetime((publisher, buttons)) {}
    }

    @Test func videoRegionPacksNegativeAndLargeScreenPoints() {
        let packed = packVideoRegion(minX: -1440, minY: -300, maxX: 2560, maxY: 1600)
        #expect(videoRegionContains(packed, x: -1000, y: 0))
        #expect(videoRegionContains(packed, x: 2559, y: 1599))
        #expect(!videoRegionContains(packed, x: 2560, y: 10))
        #expect(packVideoRegion(minX: 10, minY: 10, maxX: 10, maxY: 50) == 0, "an empty rect means no video")
        #expect(!videoRegionContains(0, x: 0, y: 0))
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

    /// What Logi Options+ posts for an MX Master wheel it has diverted over HID++ (recorded Nov 10, 2026):
    /// continuous, no scroll phase, no momentum phase, line and point deltas, no device behind it.
    private func optionsPlusWheel(lines: Int32, points: Int64) -> CGEvent {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)!
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: points)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(lines))
        return event
    }

    @MainActor @Test func logiOptionsRepostedWheelIsSmoothedLikeAWheel() {
        let shared = RTShared()
        let driver = ScrollDriver(shared: shared)
        driver.installLinks([])
        let session = TapSession(shared: shared, driver: driver)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false))
        #expect(session.handle(type: .scrollWheel, event: optionsPlusWheel(lines: -1, points: -13)) == nil,
                "a phaseless continuous event from software is a wheel tick: Glyo replaces it with smooth output")
        #expect(session.handle(type: .scrollWheel, event: optionsPlusWheel(lines: -10, points: -103)) == nil)
        withExtendedLifetime(publisher) {}
    }

    @MainActor @Test func logiOptionsRepostedWheelPassesThroughWhenSmoothingIsOff() {
        let shared = RTShared()
        let driver = ScrollDriver(shared: shared)
        driver.installLinks([])
        let session = TapSession(shared: shared, driver: driver)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false, defaultFlags: []))
        let event = optionsPlusWheel(lines: 3, points: 30)
        #expect(session.handle(type: .scrollWheel, event: event)?.takeUnretainedValue() === event)
        #expect(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 30)
        withExtendedLifetime(publisher) {}
    }

    @MainActor @Test func trackpadMomentumPassesThroughUntouched() {
        let shared = RTShared()
        let driver = ScrollDriver(shared: shared)
        driver.installLinks([])
        let session = TapSession(shared: shared, driver: driver)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false))
        let glide = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 5, wheel2: 0, wheel3: 0)!
        glide.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        glide.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
        #expect(session.handle(type: .scrollWheel, event: glide)?.takeUnretainedValue() === glide)
        withExtendedLifetime(publisher) {}
    }

    /// macOS moves the pointer to a posted scroll event's location. Glyo's glide frames must carry where the
    /// pointer is now, not where the wheel was turned, or the pointer is held in place for the whole glide (Nov 11, 2026).
    @MainActor @Test func glideOutputFollowsThePointerNotTheWheelPosition() {
        let shared = RTShared()
        let driver = ScrollDriver(shared: shared)
        driver.installLinks([])
        let session = TapSession(shared: shared, driver: driver)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false))
        let tick = wheelTick(-1)
        tick.location = CGPoint(x: 10, y: 20)   // where the wheel was turned
        #expect(session.handle(type: .scrollWheel, event: tick) == nil)
        driver.currentPointerLocation = { CGPoint(x: 640, y: 480) }   // the pointer has moved on since
        let frame = driver.outputEvent(deltaX: 0, deltaY: -4, pointX: 0, pointY: -4, scrollPhase: 0, momentumPhase: 2,
                                       flags: CGEventFlags(rawValue: 0))
        #expect(frame?.location == CGPoint(x: 640, y: 480))
        withExtendedLifetime(publisher) {}
    }

    @Test func repostedWheelNeedsNoPhaseAndNoDevice() {
        #expect(isRepostedWheel(scrollPhase: 0, momentumPhase: 0, senderID: 0), "Logi Options+")
        #expect(!isRepostedWheel(scrollPhase: 2, momentumPhase: 0, senderID: 0), "trackpad-style gesture")
        #expect(!isRepostedWheel(scrollPhase: 0, momentumPhase: 2, senderID: 0), "momentum after a gesture")
        #expect(!isRepostedWheel(scrollPhase: 0, momentumPhase: 0, senderID: 0x1000_0A1B), "a real device sent it")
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
        #expect(wheelTickLines(line: 3, fixed: 9) == 1, "macOS's own line acceleration is replaced by Glyo's curve")
        #expect(wheelTickLines(line: -1, fixed: -1) == -1)
        #expect(wheelTickLines(line: 0, fixed: 0.25) == 0.25, "hi-res fractions are kept")
        #expect(wheelTickLines(line: 0, fixed: .nan) == 0)
    }

    /// A step from a diverted Logitech hi-res wheel (as Glyo posts it): a fraction of a notch, tagged with the mouse.
    private func hiResStep(_ notches: Double, sender: UInt64 = 0x1_0000_0A3C) -> CGEvent {
        let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0)!
        e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: notches)
        e.setIntegerValueField(.eventSourceUserData, value: DivertedInput.mainWheelUserData(sender: sender))
        return e
    }

    @MainActor @Test func hiResWheelStepsAreSmoothed() {
        let shared = RTShared()
        let driver = ScrollDriver(shared: shared)
        driver.installLinks([])
        let session = TapSession(shared: shared, driver: driver)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false))
        #expect(session.handle(type: .scrollWheel, event: hiResStep(1.0 / 15)) == nil, "Glyo smooths it")
        withExtendedLifetime(publisher) {}
    }

    /// Smoothing off for this mouse or app (a game, say): apps get one ordinary tick per whole notch.
    @MainActor @Test func hiResWheelWithoutSmoothingBecomesWholeTicks() {
        let shared = RTShared()
        let driver = ScrollDriver(shared: shared)
        driver.installLinks([])
        let session = TapSession(shared: shared, driver: driver)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false, defaultFlags: []))
        for _ in 0..<14 {
            #expect(session.handle(type: .scrollWheel, event: hiResStep(1.0 / 15)) == nil, "nothing until a whole notch")
        }
        let last = hiResStep(1.0 / 15)
        let out = session.handle(type: .scrollWheel, event: last)?.takeUnretainedValue()
        #expect(out === last)
        #expect(last.getIntegerValueField(.scrollWheelEventDeltaAxis1) == 1)
        #expect(last.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 10)
        // The other way: the gathered remainder is dropped, and it takes a full notch again.
        for _ in 0..<14 { #expect(session.handle(type: .scrollWheel, event: hiResStep(-1.0 / 15)) == nil) }
        let back = hiResStep(-1.0 / 15)
        #expect(session.handle(type: .scrollWheel, event: back) != nil)
        #expect(back.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -1)
        withExtendedLifetime(publisher) {}
    }

    /// Dec 4 review: over a video, hi-res fractions are swallowed (the page doesn't creep) and each whole notch
    /// turns the volume exactly once, even with button bindings also looking at the wheel.
    @MainActor @Test func hiResOverAVideoTurnsTheVolumeOncePerNotch() {
        let shared = RTShared()
        let scroll = ScrollDriver(shared: shared)
        scroll.installLinks([])
        let buttons = ButtonDriver(shared: shared, scroll: scroll)
        buttons.attach()
        let session = TapSession(shared: shared, driver: scroll, buttons: buttons)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: false))
        shared.videoRegion.store(packVideoRegion(minX: 100, minY: 200, maxX: 900, maxY: 650))
        for _ in 0..<30 {
            let step = hiResStep(1.0 / 15)
            step.location = CGPoint(x: 400, y: 300)
            #expect(session.handle(type: .scrollWheel, event: step) == nil)
        }
        var messages: [ActionMessage] = []
        shared.actions.drain { messages.append(ActionMessage(packed: $0)) }
        #expect(messages.map(\.layer) == [WheelLayer.volume.code, WheelLayer.volume.code])
        withExtendedLifetime((publisher, buttons)) {}
    }

    /// Dec 4 review: Glyo off for the front app still turns hi-res steps into whole ticks, since the wheel stays
    /// diverted and apps can't read fractions.
    @MainActor @Test func hiResWithGlyoOffForTheAppBecomesWholeTicks() {
        let shared = RTShared()
        let driver = ScrollDriver(shared: shared)
        driver.installLinks([])
        let session = TapSession(shared: shared, driver: driver)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(RuntimeConfig(passThrough: true))
        for _ in 0..<14 { #expect(session.handle(type: .scrollWheel, event: hiResStep(1.0 / 15)) == nil) }
        let last = hiResStep(1.0 / 15)
        #expect(session.handle(type: .scrollWheel, event: last) != nil)
        #expect(last.getIntegerValueField(.scrollWheelEventDeltaAxis1) == 1)
        // Ordinary wheels pass untouched.
        let plain = wheelTick(1)
        #expect(session.handle(type: .scrollWheel, event: plain)?.takeUnretainedValue() === plain)
        withExtendedLifetime(publisher) {}
    }

    @Test func wholeNotchStepGathersFractions() {
        var gathered = 0.0
        var steps: [Double] = []
        for _ in 0..<30 { steps.append(wholeNotchStep(1.0 / 15, gathered: &gathered)) }
        #expect(steps.filter { $0 != 0 } == [1, 1])
        #expect(wholeNotchStep(-0.5, gathered: &gathered) == 0)
        #expect(gathered == -0.5, "a change of direction starts again")
        #expect(wholeNotchStep(1, gathered: &gathered) == 1, "ordinary ticks still count one each")
    }

    @Test func hiResTagCarriesTheMouse() {
        let id: UInt64 = 0x1_0000_0A3C
        #expect(DivertedInput.mainWheelSender(userData: DivertedInput.mainWheelUserData(sender: id)) == id)
        #expect(DivertedInput.mainWheelSender(userData: DivertedInput.thumbWheelUserData) == nil)
        #expect(DivertedInput.mainWheelSender(userData: 0) == nil)
        #expect(DivertedInput.virtualButtonSender(userData: DivertedInput.mainWheelUserData(sender: id)) == nil)
    }
}

