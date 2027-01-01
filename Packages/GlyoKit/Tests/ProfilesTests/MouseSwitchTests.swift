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

    /// The last one awake works for now, whichever way it was turned off. The tap hears the same as the menu.
    @Test func theTapDoesWhatTheMenuSays() {
        let s = since105()
        let devices = [(id: "mx", senderIDs: [UInt64(10)]), (id: "g304", senderIDs: [UInt64(20)])]
        func passes(_ sender: UInt64, _ m: MouseSwitch) -> Bool {
            let run = ProfileCompiler.compile(s, app: nil, off: m.offNow, devices: devices, displays: [])
            guard let v = run.variants else { return run.passThrough }
            let slot = v.senders.first { $0.senderID == sender }.map { Int($0.slot) } ?? 0
            return v.configs[slot * v.displaySlots].passThrough
        }
        #expect(passes(20, mice(s)) && !passes(10, mice(s)))
        let alone = mice(s, [asleep(mx), g304])
        #expect(alone.lentAfter(connecting: ["g304"]) == ["g304"])
        #expect(!passes(20, mice(s, [asleep(mx), g304], lent: ["g304"])))
    }
}
