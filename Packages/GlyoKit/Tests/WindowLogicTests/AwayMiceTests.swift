import Foundation
import GlyoModel
import Profiles
import Testing
@testable import WindowLogic

/// Mice that aren't connected: what's saved for them, and forgetting one.
@Suite struct AwayMiceTests {
    private func settings() -> GlyoSettings {
        var s = GlyoSettings()
        s.devices["desk"] = DeviceScrollSettings(reverseVertical: true, logitech: LogitechSettings(dpi: 1600), nickname: "Desk mouse", pointer: PointerSettings(acceleration: .on, speed: 3))
        s.devices["trip"] = DeviceScrollSettings(smoothScrolling: false)
        s.offMice = ["trip", "old"]
        var both = Profile(name: "Two mice", match: ProfileMatch(kind: .device, ids: ["desk", "here"]))
        both.overrides.setBinding(ButtonBinding(button: 3, click: .system(.copy)), for: 3)
        var own = Profile(name: "Travel mouse", match: .device("trip"))
        own.overrides.scrolling = .init(preset: .fast)
        s.profiles = [Profile(name: "Figma", match: .app("com.figma.Desktop")), own, both]
        return s
    }
    private func away(_ s: GlyoSettings, here: Set<String> = ["here"]) -> [AwayMouse] { away(s, here.map { .init(id: $0) }) }
    private func away(_ s: GlyoSettings, _ here: [AwayMouse.Connected], taught: Bool = false) -> [AwayMouse] {
        AwayMouse.all(in: s, connected: here) { .init(name: $0 == "old" || $0.contains("-b034-") ? "MX Master 3S" : nil, isTaught: taught) }
    }
    private func saved(_ ids: String...) -> GlyoSettings {
        var s = GlyoSettings()
        for id in ids { s.devices[id] = DeviceScrollSettings(reverseVertical: true) }
        return s
    }

    // MARK: Connected after all

    /// Right after connecting, a receiver is there before Glyo knows which mice are on it.
    @Test func aReceiverThatIsntReadYet() {
        let s = saved("USB-046d-c53f-02100000-slot1", "USB-046d-c53f-02100000-slot2", "USB-046d-c548-01100000-slot1")
        // No mouse known yet, and with the first of two.
        #expect(away(s, [.init(id: "USB-046d-c53f-02100000", isReading: true)]).map(\.id) == ["USB-046d-c548-01100000-slot1"])
        #expect(away(s, [.init(id: "USB-046d-c53f-02100000-slot1", isReading: true)]).map(\.id) == ["USB-046d-c548-01100000-slot1"])
        // Read: the second one really isn't on it any more.
        #expect(away(s, [.init(id: "USB-046d-c53f-02100000-slot1")]).map(\.id) == ["USB-046d-c53f-02100000-slot2", "USB-046d-c548-01100000-slot1"])
        #expect(away(s, [.init(id: "USB-046d-c53f-02100000-slot1")]).allSatisfy { !$0.mayBeConnected })
    }

    @Test func inAnotherPortItMayBeTheSameOne() {
        let cable = saved("USB-046d-c08b-02100000"), receiver = saved("USB-046d-c53f-02100000-slot1", "USB-046d-c53f-02100000-slot2")
        #expect(away(cable, [.init(id: "USB-046d-c08b-01200000")]).map(\.mayBeConnected) == [true])
        #expect(away(cable, [.init(id: "USB-046d-c077-01200000")]).map(\.mayBeConnected) == [false])
        #expect(away(receiver, [.init(id: "USB-046d-c53f-01200000-slot1")]).map(\.mayBeConnected) == [true, false])
        // Not read yet, so it may be any of them.
        #expect(away(receiver, [.init(id: "USB-046d-c53f-01200000", isReading: true)]).map(\.mayBeConnected) == [true, true])
    }

    /// An MX has another Bluetooth address on each of its channels, and can be on a receiver too.
    @Test func theSameModelByAnotherWay() {
        let s = saved("Bluetooth Low Energy-046d-b034-0a1b2c3d")
        #expect(away(s, [.init(id: "Bluetooth Low Energy-046d-b034-99999999")]).map(\.mayBeConnected) == [true])
        #expect(away(s, [.init(id: "USB-046d-c548-01100000-slot1", model: "MX Master 3S")]).map(\.mayBeConnected) == [true])
        #expect(away(s, [.init(id: "USB-046d-c548-01100000-slot1", model: "G304")]).map(\.mayBeConnected) == [false])
    }

    @Test func whatTheListIsCalled() {
        let gone = away(saved("USB-046d-c08b-02100000"), []), elsewhere = away(saved("USB-046d-c08b-02100000"), [.init(id: "USB-046d-c08b-01200000")])
        #expect(AwayMouse.title(gone + elsewhere) == "Mice that aren’t connected")
        #expect(AwayMouse.title(elsewhere) == "Saved for another port")
    }

    // MARK: More than one

    /// The row stays where it is, so a second press can't hit the mouse below it.
    @Test func aForgottenOneKeepsItsRow() throws {
        var s = settings()
        let shown = away(s)
        try #require(SettingChange.forgetting(shown[0], in: s)).apply(to: &s)
        let rows = AwayMouse.rows(shown, now: away(s), in: s)
        #expect(rows.map(\.mouse.id) == shown.map(\.id) && rows.map(\.isForgotten) == [true, false, false])
        #expect(SettingChange.forgetting(rows[0].mouse, in: s) == nil)
        // One that came back is gone from the list, and one that left is added at the end.
        s.devices["late"] = DeviceScrollSettings(reverseVertical: true)
        #expect(AwayMouse.rows(shown, now: away(s, here: ["here", "old"]), in: s).map(\.mouse.id) == ["desk", "trip", "late"])
    }

    /// Two that shared a change, in either order: one Undo brings all of it back.
    @Test(arguments: [["desk", "trip"], ["trip", "desk"], ["desk", "old", "trip"]])
    func oneUndoForAllOfThem(ids: [String]) throws {
        var s = settings()
        s.profiles[2].match.ids = ["desk", "trip"]
        let old = s
        var whole: SettingChange?
        for id in ids {
            let mouse = try #require(away(s).first { $0.id == id }), new = try #require(SettingChange.forgetting(mouse, in: s))
            whole = whole.map(new.together) ?? new
            whole?.apply(to: &s)
        }
        let change = try #require(whole)
        #expect(change.text == "Forgot \(ids.count) mice" && change.isForgetting)
        #expect(!away(s).contains { ids.contains($0.id) })
        #expect(change.canUndo(in: s))
        var touched = s
        touched.devices["desk"] = DeviceScrollSettings(reverseVertical: true)
        #expect(!change.canUndo(in: touched))
        change.undo(in: &s)
        #expect(s == old)
    }

    // MARK: What's saved

    /// A place that was made and never changed, and settings that are as they come.
    @Test func nothingSavedIsntListed() {
        var s = GlyoSettings()
        s.profiles = [Profile(name: "Empty", match: .device("x"))]
        s.devices["y"] = DeviceScrollSettings()
        s.setupDeclined = ["z"]
        #expect(away(s, here: []).isEmpty)
    }

    @Test func whatItWasTaughtStays() {
        #expect(away(saved("x"), [], taught: true).map(\.detail) == ["Its wheel. What you taught Glyo about its buttons stays"])
    }

    /// "Do This Later" goes along: a mouse that's forgotten is a new one when it comes back.
    @Test func forgettingAlsoForgetsNotNow() throws {
        var s = saved("x")
        s.setupDeclined = ["x", "y"]
        let old = s, change = try #require(SettingChange.forgetting(away(s, here: [])[0], in: s))
        change.apply(to: &s)
        #expect(s.setupDeclined == ["y"])
        change.undo(in: &s)
        #expect(s == old)
    }

    @Test func onlyTheOnesThatArentThere() {
        let all = away(settings())
        #expect(all.map(\.name) == ["Desk mouse", "MX Master 3S", "Travel mouse"])
        #expect(all.map(\.detail) == ["Its name, sensor, pointer speed, wheel and buttons", "Glyo is off for it", "Its wheel and scrolling. Glyo is off for it"])
        #expect(away(settings(), here: ["here", "desk", "trip", "old"]).isEmpty)
        #expect(away(GlyoSettings()).isEmpty)
    }

    /// A mouse with a profile from 1.0.5 that only says off.
    @Test func offSinceAnOlderVersion() {
        var s = GlyoSettings()
        s.profiles = [Profile(name: "", match: .device("x"), glyoOff: true)]
        #expect(away(s).map(\.detail) == ["Glyo is off for it"])
        #expect(away(s).map(\.name) == ["A mouse without a name"])
        #expect(SettingChange.forgetting(away(s)[0], in: s)?.text == "Forgot a mouse without a name")
    }

    @Test func forgettingTakesOnlyItsOwn() throws {
        var s = settings()
        let old = s, desk = away(s)[0]
        let change = try #require(SettingChange.forgetting(desk, in: s))
        #expect(change.text == "Forgot the Desk mouse")
        change.apply(to: &s)
        #expect(s.devices["desk"] == nil && s.devices["trip"] == old.devices["trip"] && s.offMice == old.offMice)
        // What it shared with a mouse that's there stays for that one.
        #expect(s.profiles.map(\.match.ids) == [["com.figma.Desktop"], ["trip"], ["here"]])
        #expect(s.profiles[2].overrides == old.profiles[2].overrides)
        #expect(!away(s).contains { $0.id == "desk" })
        #expect(SettingChange.forgetting(desk, in: s) == nil)
        #expect(change.canUndo(in: s))
        change.undo(in: &s)
        #expect(s == old)
    }

    @Test func itsPlaceInTheListComesBack() throws {
        var s = settings()
        let old = s, change = try #require(SettingChange.forgetting(away(s)[2], in: s))
        change.apply(to: &s)
        #expect(s.profiles.map(\.name) == ["Figma", "Two mice"] && s.offMice == ["old"])
        change.undo(in: &s)
        #expect(s == old)
    }

    /// Forgotten, and then it came back and got something new: Undo doesn't write over that.
    @Test func noUndoOverSomethingNewer() throws {
        var s = settings()
        let change = try #require(SettingChange.forgetting(away(s)[0], in: s))
        change.apply(to: &s)
        s.devices["desk"] = DeviceScrollSettings(reverseVertical: true)
        #expect(!change.canUndo(in: s))
    }

    /// With an app picked at the bottom it's still about the mouse.
    @Test func itIsNeverAboutAnApp() throws {
        let s = settings(), change = try #require(SettingChange.forgetting(away(s)[0], in: s))
        #expect(Scope(s, .profile(s.profiles[0].id)).placing(change) == change)
    }
}
