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
    private func away(_ s: GlyoSettings, here: Set<String> = ["here"]) -> [AwayMouse] { AwayMouse.all(in: s, connected: here) { $0 == "old" ? "MX Master 3S" : nil } }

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
