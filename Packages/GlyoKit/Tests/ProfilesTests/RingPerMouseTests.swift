import Foundation
import GlyoModel
import Testing
@testable import Profiles

/// Which ring a press opens (Jan 2027). A ring set for one mouse was saved but never opened: the app looked only at the
/// app in front. The press itself has to say it, because only it knows which mouse and which display it came from.
@Suite struct RingPerMouseTests {
    private let mice: [(id: String, senderIDs: [UInt64])] = [("mx", [10, 11]), ("g304", [20])]
    private let screens = [ProfileCompiler.DisplayInfo(uuid: "D1", x: 0, y: 0, width: 1512, height: 982),
                           ProfileCompiler.DisplayInfo(uuid: "D2", x: 1512, y: 0, width: 2560, height: 1440)]
    private let everywhere = ActionRingConfig(actions: [.system(.copy), nil, nil, nil])
    private let mxRing = ActionRingConfig(actions: [.media(.next), .media(.previous), nil, nil])
    private let figmaRing = ActionRingConfig(actions: [.system(.undo), nil, nil, nil])
    private let bigRing = ActionRingConfig(actions: [.media(.mute), nil, nil, nil])

    private func settings(_ profiles: [Profile]) -> GlyoSettings {
        var s = GlyoSettings(buttons: [ButtonBinding(button: 3, click: .actionRing, hold: .system(.missionControl))])
        s.ring = everywhere
        s.profiles = profiles
        return s
    }

    private func variant(_ snap: RuntimeSnapshot, _ sender: UInt64, _ x: Double) -> RuntimeSnapshot {
        guard let found = snap.variant(sender: sender, x: x, y: 10) else { return snap }
        return Unmanaged<RuntimeSnapshot>.fromOpaque(found).takeUnretainedValue()
    }

    /// Presses a button the way the event tap does: the mouse and the place pick the variant, the variant has the number.
    private func ringOpened(_ s: GlyoSettings, app: String? = nil, sender: UInt64, x: Double = 10, button: Int64 = 3) -> ActionRingConfig? {
        let config = ProfileCompiler.compile(s, app: app, devices: mice, displays: screens)
        let snap = RuntimeSnapshot(generation: 1, config: config)
        let number = variant(snap, sender, x).triggers(forButton: button).click
        #expect(snap.action(number) == .actionRing)
        return config.rings[Int(number)]
    }

    @Test func aRingForOneMouseOpensOnThatMouse() {
        let s = settings([Profile(name: "MX", match: .device("mx"), ring: mxRing)])
        #expect(ringOpened(s, sender: 10) == mxRing)
        #expect(ringOpened(s, sender: 11) == mxRing)
        #expect(ringOpened(s, sender: 20) == everywhere)
        #expect(ringOpened(s, sender: 0) == everywhere)  // macOS didn't say which mouse
    }

    @Test func aRingForOneDisplayOpensThere() {
        let s = settings([Profile(name: "Big", match: .display("D2"), ring: bigRing)])
        #expect(ringOpened(s, sender: 10, x: 2000) == bigRing)
        #expect(ringOpened(s, sender: 10, x: 10) == everywhere)
    }

    @Test func appMouseAndDisplayGoInTheUsualOrder() {
        let s = settings([Profile(name: "Figma", match: .app("figma"), ring: figmaRing), Profile(name: "MX", match: .device("mx"), ring: mxRing),
                          Profile(name: "Big", match: .display("D2"), ring: bigRing)])
        #expect(ringOpened(s, app: "figma", sender: 20) == figmaRing)
        #expect(ringOpened(s, app: "figma", sender: 10) == mxRing)
        #expect(ringOpened(s, app: "figma", sender: 10, x: 2000) == bigRing)
        #expect(ringOpened(s, app: "else", sender: 20) == everywhere)
    }

    /// The button can be the mouse's own too, and the other jobs keep their numbers.
    @Test func aButtonOfThatMouseOpensItsRing() {
        let s = settings([Profile(name: "MX", match: .device("mx"), overrides: ProfileOverrides(buttons: [ButtonBinding(button: 4, click: .actionRing)]), ring: mxRing)])
        #expect(ringOpened(s, sender: 10, button: 4) == mxRing)
        let snap = RuntimeSnapshot(generation: 1, config: ProfileCompiler.compile(s, app: nil, devices: mice, displays: screens))
        #expect(snap.action(variant(snap, 10, 0).triggers(forButton: 3).hold) == .system(.missionControl))
    }

    /// Changing only the ring has to reach the press, or the old one would open.
    @Test func changingTheRingIsAChange() {
        var s = settings([])
        let before = ProfileCompiler.compile(s, app: nil, devices: mice, displays: screens)
        s.ring = mxRing
        #expect(before != ProfileCompiler.compile(s, app: nil, devices: mice, displays: screens))
    }
}
