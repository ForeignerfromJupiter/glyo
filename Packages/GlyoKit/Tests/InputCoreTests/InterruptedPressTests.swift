import CoreGraphics
import Foundation
import GlyoModel
import Testing
@testable import ActionEngine
@testable import InputCore

/// Every press that Glyo took must get its end, whatever happens in between: another button, or another app coming
/// to the front with other settings. Otherwise the pointer stays frozen or a wheel layer stays on (found Dec 24).
@Suite struct InterruptedPressTests {
    private func triggers(click: UInt16 = 0, hold: UInt16 = 0, dragToPan: Bool = false, wheelLayer: UInt8 = 0) -> ButtonTriggers {
        var t = ButtonTriggers()
        t.click = click
        t.hold = hold
        t.dragToPan = dragToPan
        t.wheelLayer = wheelLayer
        return t
    }

    // MARK: The recognizer

    @Test func anotherButtonDuringAPanEndsThePanAndStillWorks() {
        var r = ButtonRecognizer()
        _ = r.down(button: 2, triggers: triggers(dragToPan: true), chordAction: 0, at: 0)
        #expect(r.drag(deltaX: 30, deltaY: 0, at: 0.1).first == .panBegin)
        let second = r.down(button: 3, triggers: triggers(click: 7), chordAction: 0, at: 0.2)
        #expect(second.decision == .swallow)
        #expect(second.first == .panEnd)
        #expect(r.up(button: 2, at: 0.3).decision == .swallow, "the app never saw this press, so it gets no release")
        #expect(r.up(button: 3, at: 0.4).first == .fire(7))
        #expect(r.isIdle)
    }

    @Test func anotherButtonDuringAWheelLayerEndsTheLayer() {
        var r = ButtonRecognizer()
        _ = r.down(button: 4, triggers: triggers(wheelLayer: 3), chordAction: 0, at: 0)
        _ = r.wheel(lines: 1, at: 0.1)
        #expect(r.down(button: 3, triggers: triggers(click: 7), chordAction: 0, at: 0.2).first == .wheelLayerEnd(layer: 3))
        #expect(r.wheel(lines: 1, at: 0.25) == nil, "the wheel scrolls again")
    }

    @Test func anotherButtonWhileAHoldIsOpenDoesNotLoseItsRelease() {
        var r = ButtonRecognizer()
        _ = r.down(button: 4, triggers: triggers(hold: 9), chordAction: 0, at: 0)
        #expect(r.deadline(at: 0.5).first == .fire(9))
        #expect(r.down(button: 3, triggers: triggers(click: 7), chordAction: 0, at: 0.6) .decision == .swallow)
        #expect(r.up(button: 3, at: 0.7) .decision == .swallow)
        #expect(r.up(button: 4, at: 0.8).first == .holdEnd)
    }

    @Test func pressingAgainAfterALostReleaseEndsTheOldPan() {
        var r = ButtonRecognizer()
        _ = r.down(button: 2, triggers: triggers(dragToPan: true), chordAction: 0, at: 0)
        _ = r.drag(deltaX: 30, deltaY: 0, at: 0.1)
        #expect(r.down(button: 2, triggers: triggers(dragToPan: true), chordAction: 0, at: 5).first == .panEnd)
    }

    // MARK: Through the tap

    private func mouse(_ type: CGEventType, _ button: Int64, dx: Int64 = 0) -> CGEvent {
        let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: 100, y: 100),
                        mouseButton: CGMouseButton(rawValue: UInt32(button))!)!
        e.setIntegerValueField(.mouseEventButtonNumber, value: button)
        e.setIntegerValueField(.mouseEventDeltaX, value: dx)
        return e
    }

    @MainActor private func make(_ config: RuntimeConfig) -> (TapSession, RTShared, ButtonDriver, SnapshotPublisher) {
        let shared = RTShared()
        let scroll = ScrollDriver(shared: shared)
        scroll.installLinks([])
        let buttons = ButtonDriver(shared: shared, scroll: scroll)
        buttons.attach()
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(config)
        return (TapSession(shared: shared, driver: scroll, buttons: buttons), shared, buttons, publisher)
    }

    private func settings(_ binding: ButtonBinding) -> RuntimeConfig {
        var s = GlyoSettings()
        s.buttons = [binding]
        return s.runtimeConfig(devices: [])
    }

    /// The app that comes to the front mid-press: Glyo off there, or simply no buttons set.
    @MainActor @Test(arguments: [true, false])
    func aReleaseAfterAnAppSwitchStillEndsTheHold(glyoOff: Bool) {
        let (session, shared, buttons, publisher) = make(settings(ButtonBinding(button: 3, click: .system(.missionControl))))
        #expect(session.handle(type: .otherMouseDown, event: mouse(.otherMouseDown, 3)) == nil)
        publisher.publish(GlyoSettings().runtimeConfig(devices: [], passThrough: glyoOff))
        #expect(session.handle(type: .otherMouseUp, event: mouse(.otherMouseUp, 3)) == nil, "the app never saw the press")
        #expect(buttons.activeButton == 0)
        #expect(shared.actions.head.load() == 1)
        // Afterwards the new app's buttons are its own again.
        let next = mouse(.otherMouseDown, 3)
        #expect(session.handle(type: .otherMouseDown, event: next)?.takeUnretainedValue() === next)
        withExtendedLifetime(publisher) {}
    }

    /// Action numbers are given out per app, so a press must keep the table it started with.
    @MainActor @Test func aPressRunsTheActionOfTheAppItStartedIn() {
        let (session, shared, _, publisher) = make(settings(ButtonBinding(button: 3, click: .system(.missionControl))))
        let started = publisher.currentGeneration
        _ = session.handle(type: .otherMouseDown, event: mouse(.otherMouseDown, 3))
        publisher.publish(settings(ButtonBinding(button: 3, click: .media(.playPause))))
        _ = session.handle(type: .otherMouseUp, event: mouse(.otherMouseUp, 3))
        var generations: [UInt64] = []
        shared.actions.drain { generations.append(ActionMessage(packed: $0).generation) }
        #expect(generations == [started])
        withExtendedLifetime(publisher) {}
    }

    @MainActor @Test func aKeyButtonReleasedAfterAnAppSwitchStillEnds() {
        var s = GlyoSettings()
        s.buttons = [ButtonBinding(button: 27, click: .system(.missionControl))]
        let (session, _, buttons, publisher) = make(s.runtimeConfig(devices: [], keyButtons: [(senderIDs: [0], keyCode: 0x69, button: 27)]))
        func key(down: Bool) -> CGEvent { CGEvent(keyboardEventSource: nil, virtualKey: 0x69, keyDown: down)! }
        #expect(session.handle(type: .keyDown, event: key(down: true)) == nil)
        publisher.publish(GlyoSettings().runtimeConfig(devices: []))
        #expect(session.handle(type: .keyUp, event: key(down: false)) == nil)
        #expect(buttons.activeButton == 0)
        let later = key(down: true)
        #expect(session.handle(type: .keyDown, event: later)?.takeUnretainedValue() === later)
        withExtendedLifetime(publisher) {}
    }
}
