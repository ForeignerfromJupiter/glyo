import CoreGraphics
import Foundation
import GlyoModel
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
        var pool = ActionPool()
        let global = GlyoSettings()
        let onDisplay = GlyoSettings(buttons: [ButtonBinding(button: 3, click: .system(.missionControl))])
        var root = global.runtimeConfig(devices: [], passThrough: false, keyButtons: [], actionPool: &pool)
        var other = onDisplay.runtimeConfig(devices: [], passThrough: false, keyButtons: [], actionPool: &pool)
        root.actions = pool.actions
        other.actions = pool.actions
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

    /// A Logitech button is posted by Glyo itself, so the event has no sender; its tag carries the mouse instead.
    /// Global: the gesture button does nothing. For mouse 0x1_0000_0A3C: it's Mission Control.
    @MainActor @Test func virtualButtonFromAProfiledMouseUsesThatMousesButtons() {
        let mouseID: UInt64 = 0x1_0000_0A3C
        var pool = ActionPool()
        let global = GlyoSettings()
        let forMouse = GlyoSettings(buttons: [ButtonBinding(button: VirtualButton.gesture, click: .system(.missionControl))])
        var root = global.runtimeConfig(devices: [], passThrough: false, keyButtons: [], actionPool: &pool)
        var other = forMouse.runtimeConfig(devices: [], passThrough: false, keyButtons: [], actionPool: &pool)
        root.actions = pool.actions
        other.actions = pool.actions
        root.variants = RuntimeVariants(deviceSlots: 2, displaySlots: 1, configs: [root, other],
                                        senders: [.init(senderID: mouseID, slot: 1)], displays: [])
        let shared = RTShared()
        let scroll = ScrollDriver(shared: shared)
        scroll.installLinks([])
        let buttons = ButtonDriver(shared: shared, scroll: scroll)
        buttons.attach()
        let session = TapSession(shared: shared, driver: scroll, buttons: buttons)
        let publisher = SnapshotPublisher(shared: shared)
        publisher.publish(root)
        func press(from sender: UInt64) -> Int {
            func virtual(_ type: CGEventType) -> CGEvent {
                let e = mouse(type, button: Int64(VirtualButton.gesture), at: CGPoint(x: 100, y: 100))
                e.setIntegerValueField(.eventSourceUserData, value: DivertedInput.buttonUserData(sender: sender))
                return e
            }
            #expect(session.handle(type: .otherMouseDown, event: virtual(.otherMouseDown)) == nil, "never reaches apps")
            #expect(session.handle(type: .otherMouseUp, event: virtual(.otherMouseUp)) == nil)
            var count = 0
            shared.actions.drain { _ in count += 1 }
            return count
        }
        #expect(press(from: mouseID) == 1, "the profiled mouse's binding runs")
        #expect(press(from: 0x1_0000_0FFF) == 0, "another mouse uses the global (unbound) button")
        #expect(press(from: 0) == 0, "an unknown mouse too")
        withExtendedLifetime(publisher) {}
    }

    @Test func virtualButtonTagRoundTrips() {
        #expect(DivertedInput.virtualButtonSender(userData: DivertedInput.buttonUserData) == 0)
        #expect(DivertedInput.buttonUserData(sender: 0) == DivertedInput.buttonUserData)
        let id: UInt64 = 0x1_0000_0A3C
        #expect(DivertedInput.virtualButtonSender(userData: DivertedInput.buttonUserData(sender: id)) == id)
        #expect(DivertedInput.virtualButtonSender(userData: 0) == nil)
        #expect(DivertedInput.virtualButtonSender(userData: DivertedInput.thumbWheelUserData) == nil)
        #expect(DivertedInput.virtualButtonSender(userData: 0x474C_4944_4500) == nil, "Glyo's own scroll output")
        // A sender too big for 48 bits falls back to "unknown mouse" rather than a wrong one.
        #expect(DivertedInput.buttonUserData(sender: 1 << 50) == DivertedInput.buttonUserData)
    }

    /// The worst case M6 allows (2 mouse profiles × 4 display profiles = 8 variants, 32 known mice) still keeps
    /// the tap callback under the 1 ms budget at p99.
    @MainActor @Test func callbackP99WithEightVariantsIsUnderOneMillisecond() {
        var pool = ActionPool()
        var configs: [RuntimeConfig] = []
        for i in 0..<RuntimeVariants.maxVariants {
            let s = GlyoSettings(buttons: [ButtonBinding(button: 3 + i % 2, click: .system(.missionControl))])
            configs.append(s.runtimeConfig(devices: [], passThrough: false, keyButtons: [], actionPool: &pool))
        }
        for i in configs.indices { configs[i].actions = pool.actions }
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
