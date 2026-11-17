import CoreGraphics
import Foundation
import GlideModel
import Testing
@testable import InputCore

/// M6: settings for one display (or mouse) arrive as snapshot variants, and the tap picks one per event.
@Suite struct VariantRoutingTests {
    private func mouse(_ type: CGEventType, button: Int64, at point: CGPoint) -> CGEvent {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point,
                            mouseButton: CGMouseButton(rawValue: UInt32(button))!)!
        event.setIntegerValueField(.mouseEventButtonNumber, value: button)
        return event
    }

    /// Global: Back does nothing extra. On the display at x 1000...2000: Back is Mission Control.
    private func config() -> RuntimeConfig {
        var pool: [GlideAction] = []
        let global = GlideSettings()
        let onDisplay = GlideSettings(buttons: [ButtonBinding(button: 3, click: .system(.missionControl))])
        var root = global.runtimeConfig(devices: [], passThrough: false, keyButtons: [], actionPool: &pool)
        var other = onDisplay.runtimeConfig(devices: [], passThrough: false, keyButtons: [], actionPool: &pool)
        root.actions = pool
        other.actions = pool
        root.variants = RuntimeVariants(deviceSlots: 1, displaySlots: 2, configs: [root, other], senders: [],
                                        displays: [.init(x: 1000, y: 0, width: 1000, height: 800, slot: 1)])
        return root
    }

    @MainActor private func makeSession() -> (TapSession, RTShared, SnapshotPublisher) {
        let shared = RTShared()
        let scroll = ScrollDriver(shared: shared)
        scroll.installLinks([])
        let buttons = ButtonDriver(shared: shared, scroll: scroll)
        buttons.attach()
        let session = TapSession(shared: shared, driver: scroll, buttons: buttons)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(config())
        return (session, shared, publisher)
    }

    @MainActor @Test func pressOnTheProfiledDisplayUsesItsButtons() {
        let (session, shared, publisher) = makeSession()
        let at = CGPoint(x: 1500, y: 300)
        #expect(session.handle(type: .otherMouseDown, event: mouse(.otherMouseDown, button: 3, at: at)) == nil)
        #expect(session.handle(type: .otherMouseUp, event: mouse(.otherMouseUp, button: 3, at: at)) == nil)
        var messages: [ActionMessage] = []
        shared.actions.drain { messages.append(ActionMessage(packed: $0)) }
        #expect(messages.count == 1)
        #expect(messages.first?.action == 1)
        withExtendedLifetime(publisher) {}
    }

    @MainActor @Test func pressElsewhereUsesTheGlobalButtons() {
        let (session, shared, publisher) = makeSession()
        let at = CGPoint(x: 200, y: 300)
        let down = mouse(.otherMouseDown, button: 3, at: at)
        #expect(session.handle(type: .otherMouseDown, event: down)?.takeUnretainedValue() === down)
        var messages: [ActionMessage] = []
        shared.actions.drain { messages.append(ActionMessage(packed: $0)) }
        #expect(messages.isEmpty)
        withExtendedLifetime(publisher) {}
    }

    /// The worst case M6 allows (2 mouse profiles × 4 display profiles = 8 variants, 32 known mice) still keeps
    /// the tap callback under the 1 ms budget at p99.
    @MainActor @Test func callbackP99WithEightVariantsIsUnderOneMillisecond() {
        var pool: [GlideAction] = []
        var configs: [RuntimeConfig] = []
        for i in 0..<RuntimeVariants.maxVariants {
            let s = GlideSettings(buttons: [ButtonBinding(button: 3 + i % 2, click: .system(.missionControl))])
            configs.append(s.runtimeConfig(devices: [], passThrough: false, keyButtons: [], actionPool: &pool))
        }
        for i in configs.indices { configs[i].actions = pool }
        var root = configs[0]
        let senders = (0..<RuntimeVariants.maxSenders).map { RuntimeVariants.Sender(senderID: UInt64(1000 + $0), slot: UInt8($0 % 2)) }
        let displays = (0..<RuntimeVariants.maxDisplays).map {
            RuntimeVariants.Display(x: Double($0) * 1000, y: 0, width: 1000, height: 800, slot: UInt8($0))
        }
        root.variants = RuntimeVariants(deviceSlots: 2, displaySlots: 4, configs: configs, senders: senders, displays: displays)

        let shared = RTShared()
        let scroll = ScrollDriver(shared: shared)
        scroll.installLinks([])
        let buttons = ButtonDriver(shared: shared, scroll: scroll)
        buttons.attach()
        let session = TapSession(shared: shared, driver: scroll, buttons: buttons)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(root)

        var events: [(CGEventType, CGEvent)] = []
        for d in 0..<4 {
            let at = CGPoint(x: Double(d) * 1000 + 500, y: 300)
            let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)!
            wheel.location = at
            events.append((.scrollWheel, wheel))
            events.append((.otherMouseDown, mouse(.otherMouseDown, button: 5, at: at)))
            events.append((.otherMouseUp, mouse(.otherMouseUp, button: 5, at: at)))
        }
        shared.recorder.start()
        for i in 0..<60_000 {
            let (type, event) = events[i % events.count]
            _ = session.handle(type: type, event: event)
            if i % 512 == 0 { shared.actions.drain { _ in } }
        }
        let summary = LatencySummary.make(fromTicks: shared.latency.recentTicks(), maxEverTicks: shared.latency.maxEverTicks)
        #expect(summary.p99Micros < 1000, "p99 was \(summary.p99Micros) µs")
        withExtendedLifetime(publisher) {}
    }
}
