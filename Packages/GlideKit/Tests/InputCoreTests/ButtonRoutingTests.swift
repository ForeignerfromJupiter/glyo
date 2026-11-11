import CoreGraphics
import Foundation
import GlideModel
import Testing
@testable import InputCore

@Suite struct ButtonRoutingTests {
    private func mouse(_ type: CGEventType, button: Int64) -> CGEvent {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: 100, y: 100),
                            mouseButton: CGMouseButton(rawValue: UInt32(button))!)!
        event.setIntegerValueField(.mouseEventButtonNumber, value: button)
        return event
    }

    @MainActor private func makeSession(_ settings: GlideSettings) -> (TapSession, RTShared, ButtonDriver, SnapshotPublisher) {
        let shared = RTShared()
        let scroll = ScrollDriver(shared: shared)
        scroll.installLinks([])
        let buttons = ButtonDriver(shared: shared, scroll: scroll)
        buttons.attach()
        let session = TapSession(shared: shared, driver: scroll, buttons: buttons)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(settings.runtimeConfig(devices: []))
        return (session, shared, buttons, publisher)
    }

    @MainActor @Test func boundBackButtonIsSwallowedAndQueuesItsAction() {
        var settings = GlideSettings()
        settings.buttons = [ButtonBinding(button: 3, click: .system(.missionControl))]
        let (session, shared, _, publisher) = makeSession(settings)
        #expect(session.handle(type: .otherMouseDown, event: mouse(.otherMouseDown, button: 3)) == nil)
        #expect(session.handle(type: .otherMouseUp, event: mouse(.otherMouseUp, button: 3)) == nil)
        var messages: [ActionMessage] = []
        shared.actions.drain { messages.append(ActionMessage(packed: $0)) }
        #expect(messages.count == 1)
        #expect(messages.first?.action == 1)
        withExtendedLifetime(publisher) {}
    }

    @MainActor @Test func unboundButtonsAndLeftClickPassThrough() {
        var settings = GlideSettings()
        settings.buttons = [ButtonBinding(button: 3, click: .system(.missionControl))]
        let (session, _, _, publisher) = makeSession(settings)
        let forward = mouse(.otherMouseDown, button: 4)
        #expect(session.handle(type: .otherMouseDown, event: forward)?.takeUnretainedValue() === forward)
        let left = mouse(.leftMouseDown, button: 0)
        #expect(session.handle(type: .leftMouseDown, event: left)?.takeUnretainedValue() === left)
        withExtendedLifetime(publisher) {}
    }

    @MainActor @Test func plainDragOfABoundButtonBecomesAPress() {
        var settings = GlideSettings()
        settings.buttons = [ButtonBinding(button: 2, click: .media(.playPause))]
        let (session, _, _, publisher) = makeSession(settings)
        #expect(session.handle(type: .otherMouseDown, event: mouse(.otherMouseDown, button: 2)) == nil)
        let drag = mouse(.otherMouseDragged, button: 2)
        drag.setIntegerValueField(.mouseEventDeltaX, value: 30)
        let out = session.handle(type: .otherMouseDragged, event: drag)
        #expect(out?.takeUnretainedValue().type == .otherMouseDown, "the app sees a normal press before the drag")
        withExtendedLifetime(publisher) {}
    }

    /// M4: a diverted Logitech button arrives as an event Glide posted itself. It goes through the
    /// recognizer like any button, and is never passed on to apps, bound or not.
    @MainActor @Test func virtualLogitechButtonsNeverReachApps() {
        var settings = GlideSettings()
        settings.buttons = [ButtonBinding(button: VirtualButton.gesture, click: .system(.missionControl))]
        let (session, shared, _, publisher) = makeSession(settings)
        func virtual(_ type: CGEventType, _ number: Int) -> CGEvent {
            let e = mouse(type, button: Int64(number))
            e.setIntegerValueField(.eventSourceUserData, value: DivertedInput.buttonUserData)
            return e
        }
        #expect(session.handle(type: .otherMouseDown, event: virtual(.otherMouseDown, VirtualButton.gesture)) == nil)
        #expect(shared.pressedButtons.load() & (1 << UInt64(VirtualButton.gesture)) != 0, "the diagram sees it held")
        #expect(session.handle(type: .otherMouseUp, event: virtual(.otherMouseUp, VirtualButton.gesture)) == nil)
        var messages: [ActionMessage] = []
        shared.actions.drain { messages.append(ActionMessage(packed: $0)) }
        #expect(messages.count == 1)
        // An unbound virtual button (settings window preview) is swallowed too.
        #expect(session.handle(type: .otherMouseDown, event: virtual(.otherMouseDown, VirtualButton.thumbTouch)) == nil)
        #expect(session.handle(type: .otherMouseUp, event: virtual(.otherMouseUp, VirtualButton.thumbTouch)) == nil)
        withExtendedLifetime(publisher) {}
    }

    @MainActor @Test func pressedMaskTracksRealButtons() {
        let (session, shared, _, publisher) = makeSession(GlideSettings())
        _ = session.handle(type: .leftMouseDown, event: mouse(.leftMouseDown, button: 0))
        _ = session.handle(type: .otherMouseDown, event: mouse(.otherMouseDown, button: 3))
        #expect(shared.pressedButtons.load() == 0b1001)
        _ = session.handle(type: .leftMouseUp, event: mouse(.leftMouseUp, button: 0))
        _ = session.handle(type: .otherMouseUp, event: mouse(.otherMouseUp, button: 3))
        #expect(shared.pressedButtons.load() == 0)
        withExtendedLifetime(publisher) {}
    }

    /// M5: a mouse button that sends a keystroke. Only that key, from that mouse, and only while bound.
    @MainActor @Test func mouseKeyButtonsAreRecognizedOnlyFromThatMouse() {
        var settings = GlideSettings()
        settings.buttons = [ButtonBinding(button: 27, click: .system(.missionControl))]
        let shared = RTShared()
        let scroll = ScrollDriver(shared: shared)
        scroll.installLinks([])
        let buttons = ButtonDriver(shared: shared, scroll: scroll)
        buttons.attach()
        let session = TapSession(shared: shared, driver: scroll, buttons: buttons)
        let publisher = SnapshotPublisher(shared: shared)
        // Synthetic test events carry sender 0, so the "mouse" here is sender 0.
        publisher.publish(settings.runtimeConfig(devices: [], keyButtons: [(senderIDs: [0], keyCode: 0x69, button: 27)]))
        func key(_ code: UInt16, down: Bool) -> CGEvent { CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)! }

        #expect(session.handle(type: .keyDown, event: key(0x69, down: true)) == nil)
        #expect(session.handle(type: .keyUp, event: key(0x69, down: false)) == nil)
        var messages: [ActionMessage] = []
        shared.actions.drain { messages.append(ActionMessage(packed: $0)) }
        #expect(messages.count == 1)
        // Any other key passes straight through.
        let a = key(0x00, down: true)
        #expect(session.handle(type: .keyDown, event: a)?.takeUnretainedValue() === a)

        // Not bound: the learned key passes through too.
        publisher.publish(GlideSettings().runtimeConfig(devices: [], keyButtons: [(senderIDs: [0], keyCode: 0x69, button: 27)]))
        let f13 = key(0x69, down: true)
        #expect(session.handle(type: .keyDown, event: f13)?.takeUnretainedValue() === f13)
        withExtendedLifetime(publisher) {}
    }

    @Test func messagesRoundTrip() {
        let m = ActionMessage(generation: 0x1234_5678, action: 513, layer: 4, direction: -1)
        #expect(ActionMessage(packed: m.packed) == m)
    }

    /// Upgrade 1, buttons included: a mix of scroll ticks and button events stays far under 1 ms at p99.
    @MainActor @Test func buttonPathStaysFast() {
        var settings = GlideSettings()
        settings.buttons = [ButtonBinding(button: 3, click: .media(.playPause), hold: .media(.mute))]
        let (session, shared, _, publisher) = makeSession(settings)
        let events = [mouse(.otherMouseDown, button: 3), mouse(.otherMouseUp, button: 3), mouse(.otherMouseDown, button: 4)]
        for i in 0..<30_000 {
            let e = events[i % 3]
            _ = session.handle(type: e.type, event: e)
        }
        let summary = LatencySummary.make(fromTicks: shared.latency.recentTicks(), maxEverTicks: shared.latency.maxEverTicks)
        #expect(summary.p99Micros < 1000, "p99 \(summary.p99Micros) µs")
        withExtendedLifetime(publisher) {}
    }
}
