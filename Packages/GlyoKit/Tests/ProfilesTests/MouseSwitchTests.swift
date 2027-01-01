import Foundation
import GlyoModel
import Testing
@testable import Profiles

@Suite struct MouseSwitchTests {
    private let mx = MouseSwitch.Mouse(id: "mx", senderIDs: [10, 11], isAwake: true)
    private let g304 = MouseSwitch.Mouse(id: "g304", senderIDs: [20], isAwake: true)
    private func asleep(_ m: MouseSwitch.Mouse) -> MouseSwitch.Mouse { .init(id: m.id, senderIDs: m.senderIDs, isAwake: false) }

    @Test func theOnlyMouseCannotBeTurnedOff() {
        let one = MouseSwitch(mice: [mx], chosenOff: [])
        #expect(!one.canTurnOff("mx"))
        #expect(one.toggled("mx") == [])
        // A sleeping second mouse doesn't count: the one in the hand would stop working with Glyo.
        #expect(!MouseSwitch(mice: [mx, asleep(g304)], chosenOff: []).canTurnOff("mx"))
    }

    @Test func aClickTurnsItOffAndTheNextOneOn() {
        var s = MouseSwitch(mice: [mx, g304], chosenOff: [])
        #expect(s.canTurnOff("mx") && s.canTurnOff("g304"))
        s.chosenOff = s.toggled("g304")
        #expect(s.offNow == ["g304"])
        // Now the MX is the last one on.
        #expect(!s.canTurnOff("mx"))
        #expect(s.toggled("mx") == ["g304"])
        s.chosenOff = s.toggled("g304")
        #expect(s.offNow == [])
    }

    @Test func miceOnOneReceiverGoTogether() {
        let a = MouseSwitch.Mouse(id: "a", senderIDs: [5, 6], isAwake: true), b = MouseSwitch.Mouse(id: "b", senderIDs: [5, 6], isAwake: true)
        #expect(!MouseSwitch(mice: [a, b], chosenOff: []).canTurnOff("a"))
        var s = MouseSwitch(mice: [a, b, mx], chosenOff: [])
        s.chosenOff = s.toggled("a")
        #expect(s.offNow == ["a", "b"])
        #expect(s.toggled("b") == [])
        // A third mouse paired to that receiver wants to be used, so its receiver is on again.
        s.mice.append(.init(id: "c", senderIDs: [5, 6], isAwake: true))
        #expect(s.offNow == [])
    }

    @Test func connectingAloneLendsIt() {
        var mice = MouseSwitch(mice: [g304], chosenOff: ["g304"])
        #expect(mice.offNow == ["g304"])
        mice.lent = mice.lentAfter(connecting: ["g304"])
        #expect(mice.offNow.isEmpty)
        // It stays lent while it's alone, and can't be turned off then.
        #expect(mice.lentAfter(connecting: []) == ["g304"])
        #expect(mice.toggled("g304") == ["g304"])
        // The other mouse is back: the choice counts again.
        mice.mice = [g304, mx]
        #expect(mice.lentAfter(connecting: ["mx"]) == [])
    }

    @Test func aMouseInUseWhileOffStaysOff() {
        // The other mouse goes to sleep: nothing connected, nothing changes.
        #expect(MouseSwitch(mice: [g304, asleep(mx)], chosenOff: ["g304"]).lentAfter(connecting: []) == [])
        // Both back after waking the Mac.
        #expect(MouseSwitch(mice: [g304, mx], chosenOff: ["g304"]).lentAfter(connecting: ["g304", "mx"]) == [])
    }

    @Test func aReceiverMouseThatWakesAloneIsLent() {
        // It was in the list all the time, asleep. Now it wakes and the other mouse is gone.
        let before = MouseSwitch(mice: [asleep(g304)], chosenOff: ["g304"])
        #expect(before.lentAfter(connecting: []) == [])
        #expect(MouseSwitch(mice: [g304], chosenOff: ["g304"]).lentAfter(connecting: ["g304"]) == ["g304"])
        // Asleep again: no longer lent, and lent once more when it wakes.
        #expect(MouseSwitch(mice: [asleep(g304)], chosenOff: ["g304"], lent: ["g304"]).lentAfter(connecting: []) == [])
    }

    @Test func manyMiceOffAllStayOff() {
        // Four mice with ten senders each, all off beside one that's on: none may fall off the end of the table.
        let s = GlyoSettings()
        let off = (0..<4).map { m in (id: "m\(m)", senderIDs: (0..<10).map { UInt64(100 * (m + 1) + $0) }) }
        let config = ProfileCompiler.compile(s, app: nil, off: Set(off.map(\.id)), devices: off + [(id: "mx", senderIDs: [10])], displays: [])
        let snapshot = RuntimeSnapshot(generation: 1, config: config)
        for sender in off.flatMap(\.senderIDs) {
            let v = snapshot.variant(sender: sender, x: 0, y: 0)
            #expect(v.map { Unmanaged<RuntimeSnapshot>.fromOpaque($0).takeUnretainedValue().passThrough } == true)
        }
        let on = snapshot.variant(sender: 10, x: 0, y: 0)
        #expect(on.map { Unmanaged<RuntimeSnapshot>.fromOpaque($0).takeUnretainedValue().passThrough } == false)
    }

    @Test func nothingOffCompilesLikeBefore() {
        let s = GlyoSettings()
        let devices: [(id: String, senderIDs: [UInt64])] = [("mx", [10])]
        #expect(ProfileCompiler.compile(s, app: nil, off: ["gone"], devices: devices, displays: []) == s.runtimeConfig(devices: devices))
    }

    // MARK: Off since 1.0.5, by "Turn Glyo off for this mouse" in its profile

    private func since105(_ id: String = "g304", with overrides: ProfileOverrides = .init()) -> GlyoSettings {
        var s = GlyoSettings()
        s.profiles = [Profile(name: "G304", match: .device(id), glyoOff: true, overrides: overrides)]
        return s
    }
    private func mice(_ s: GlyoSettings, _ mice: [MouseSwitch.Mouse]? = nil, lent: Set<String> = []) -> MouseSwitch {
        MouseSwitch(mice: mice ?? [mx, g304], settings: s, lent: lent)
    }

    @Test func aProfileThatTurnsAMouseOffCounts() {
        let s = since105()
        #expect(mice(s).offNow == ["g304"])
        // The MX is the last one on then.
        #expect(!mice(s).canTurnOff("mx"))
    }

    @Test func oneClickTurnsItOnAndKeepsTheRestOfItsProfile() {
        var own = ProfileOverrides()
        own.scrolling = .init(preset: .fast)
        var s = since105(with: own)
        MouseSwitch.choose(mice(s).toggled("g304"), in: &s)
        #expect(mice(s).offNow.isEmpty)
        #expect(s.profiles.count == 1 && !s.profiles[0].glyoOff && s.profiles[0].overrides == own)
        // Off again the way it's done now.
        MouseSwitch.choose(mice(s).toggled("g304"), in: &s)
        #expect(s.offMice == ["g304"] && !s.profiles[0].glyoOff && mice(s).offNow == ["g304"])
    }

    @Test func aProfileWithNothingLeftInItGoes() {
        var s = since105()
        MouseSwitch.choose([], in: &s)
        #expect(s.profiles.isEmpty)
    }

    @Test func anotherMouseTurnedOffLeavesThatProfileAlone() {
        var s = since105()
        let third = MouseSwitch.Mouse(id: "third", senderIDs: [30], isAwake: true)
        let before = s.profiles
        MouseSwitch.choose(mice(s, [mx, g304, third]).toggled("mx"), in: &s)
        #expect(s.profiles == before && s.offMice == ["mx"])
        #expect(mice(s, [mx, g304, third]).offNow == ["mx", "g304"])
        #expect(!mice(s, [mx, g304, third]).canTurnOff("third"))
    }

    @Test func oneProfileForTwoMiceTurnsOnlyOneOn() {
        var s = GlyoSettings()
        s.profiles = [Profile(name: "Both", match: ProfileMatch(kind: .device, ids: ["mx", "g304"]), glyoOff: true)]
        #expect(mice(s).offNow == ["mx", "g304"])
        MouseSwitch.choose(mice(s).toggled("mx"), in: &s)
        #expect(mice(s).offNow == ["g304"])
    }

    @Test func onlyTheProfileThatWinsCounts() {
        var s = GlyoSettings()
        s.profiles = [Profile(name: "First", match: .device("g304")), Profile(name: "Second", match: .device("g304"), glyoOff: true)]
        #expect(mice(s).offNow.isEmpty)
    }

    /// Off in 1.0.5 is off as in 1.0.5: also as the only one awake, until you click it. The tap hears the same as the menu.
    @Test func theOnlyOneAwakeStaysOffAsIn105() {
        var s = since105()
        #expect(passes(20, s, [mx, g304]) && !passes(10, s, [mx, g304]))
        for together in [[g304], [asleep(mx), g304]] {
            let alone = mice(s, together)
            #expect(alone.lentAfter(connecting: ["g304"]).isEmpty)
            #expect(alone.offNow == ["g304"] && passes(20, s, together))
            // Not by a mark from before either.
            #expect(mice(s, together, lent: ["g304"]).offNow == ["g304"])
        }
        // One click, and from then on it's like every other mouse: off is off, and alone it works for now.
        MouseSwitch.choose(mice(s, [asleep(mx), g304]).toggled("g304"), in: &s)
        #expect(mice(s).offNow.isEmpty && !passes(20, s, [asleep(mx), g304]))
        #expect(!mice(s, [asleep(mx), g304]).canTurnOff("g304"))
        MouseSwitch.choose(mice(s).toggled("g304"), in: &s)
        #expect(mice(s, [asleep(mx), g304]).lentAfter(connecting: ["g304"]) == ["g304"])
    }

    @Test func oneTurnedOffSinceIsLentBesideOneThatIsnt() {
        var s = since105()
        s.offMice = ["mx"]
        #expect(mice(s).lentAfter(connecting: ["mx", "g304"]) == ["mx"])
        #expect(mice(s, lent: ["mx"]).offNow == ["g304"])
        // The menu and the window say which one that is.
        #expect(mice(s, lent: ["mx"]).onForNow == ["mx"])
        #expect(mice(s).onForNow.isEmpty && mice(GlyoSettings(), lent: ["mx"]).onForNow.isEmpty)
    }

    // MARK: Two mice on one receiver, one of them off since 1.0.5

    private let left = MouseSwitch.Mouse(id: "left", senderIDs: [30], isAwake: true)
    private let right = MouseSwitch.Mouse(id: "right", senderIDs: [30], isAwake: true)

    /// macOS can't tell them apart, so 1.0.5 went by the first one in the list with changes of its own.
    @Test func onOneReceiverTheFirstWithChangesOfItsOwnDecides() {
        var s = since105("right")
        // The other one has none: both are off.
        #expect(mice(s, [mx, left, right]).offNow == ["left", "right"])
        #expect(passes(30, s, [mx, left, right]))
        // It has some and comes first: both are on.
        s.profiles.append(Profile(name: "Left", match: .device("left"), overrides: fast))
        #expect(mice(s, [mx, left, right]).offNow.isEmpty && !passes(30, s, [mx, left, right]))
        // It comes second: both are off.
        #expect(mice(s, [mx, right, left]).offNow == ["left", "right"] && passes(30, s, [mx, right, left]))
    }

    @Test func oneClickTurnsBothOn() {
        var s = since105("right")
        #expect(mice(s, [left, right]).offNow == ["left", "right"])
        MouseSwitch.choose(mice(s, [left, right]).toggled("left"), in: &s)
        #expect(mice(s, [left, right]).offNow.isEmpty && s.profiles.isEmpty)
    }

    /// What 1.0.5 itself did with these settings, mouse by mouse: the first profile that fits a sender wins.
    @Test func theSameAs105() {
        func in105(_ s: GlyoSettings, _ list: [MouseSwitch.Mouse], _ sender: UInt64) -> Bool {
            let own = list.first { m in m.senderIDs.contains(sender) && s.profiles.contains { $0.match.ids.contains(m.id) } }
            return own.flatMap { m in s.profiles.first { $0.match.ids.contains(m.id) } }?.glyoOff ?? false
        }
        let all: [Profile] = [Profile(name: "a", match: .device("left"), glyoOff: true), Profile(name: "b", match: .device("right"), glyoOff: true),
                              Profile(name: "c", match: .device("left"), overrides: fast), Profile(name: "d", match: ProfileMatch(kind: .device, ids: ["right", "mx"]), glyoOff: true),
                              Profile(name: "e", match: .device("g304"), glyoOff: true)]
        for picked in 0..<(1 << all.count) {
            var s = GlyoSettings()
            s.profiles = all.indices.filter { picked & (1 << $0) != 0 }.map { all[$0] }
            for list in [[mx, g304, left, right], [right, left, mx], [asleep(left), right], [left], [g304]] {
                for sender: UInt64 in [10, 20, 30] where list.contains(where: { $0.senderIDs.contains(sender) }) {
                    #expect(passes(sender, s, list) == in105(s, list, sender), "profiles \(picked), sender \(sender), \(list.map(\.id))")
                }
            }
        }
    }

    // MARK: Undo

    /// An Undo never ends with Glyo off for every mouse that's awake.
    @Test func undoLeavesOneOn() {
        // Off since 1.0.5, and the MX was turned off in the menu since.
        var s = since105(with: fast), was = mice(GlyoSettings()).offNow
        s.offMice = ["mx"]
        was = ["mx"]
        let lent = MouseSwitch.afterUndo(&s, mice: [mx, g304], lent: [], offBefore: was)
        #expect(lent == ["g304"] && mice(s, lent: lent).offNow == ["mx"])
        // It's still remembered, the way it's done now, with the rest of its changes.
        #expect(s.offMice == ["mx", "g304"] && !s.profiles[0].glyoOff && s.profiles[0].overrides == fast)
        // With the MX on again it's off.
        #expect(mice(s, [mx, g304], lent: []).lentAfter(connecting: []).isEmpty)
    }

    @Test func undoIsPlainWhenAnotherOneIsOn() {
        var s = since105()
        let same = s
        #expect(MouseSwitch.afterUndo(&s, mice: [mx, g304], lent: [], offBefore: []).isEmpty && s == same)
        // Nothing was on before either, so the Undo didn't do it.
        #expect(MouseSwitch.afterUndo(&s, mice: [asleep(mx), g304], lent: [], offBefore: ["g304"]).isEmpty && s == same)
        // Nothing awake at all.
        #expect(MouseSwitch.afterUndo(&s, mice: [asleep(mx), asleep(g304)], lent: [], offBefore: []).isEmpty && s == same)
    }

    private var fast: ProfileOverrides {
        var own = ProfileOverrides()
        own.scrolling = .init(preset: .fast)
        return own
    }
    /// Whether the event tap leaves a mouse alone.
    private func passes(_ sender: UInt64, _ s: GlyoSettings, _ list: [MouseSwitch.Mouse]) -> Bool {
        let run = ProfileCompiler.compile(s, app: nil, off: mice(s, list).offNow, devices: list.map { ($0.id, $0.senderIDs) }, displays: [])
        guard let v = run.variants else { return run.passThrough }
        let slot = v.senders.first { $0.senderID == sender }.map { Int($0.slot) } ?? 0
        return v.configs[slot * v.displaySlots].passThrough
    }
}
