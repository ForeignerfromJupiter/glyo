import GlyoModel
import Testing
@testable import WindowLogic

@Suite struct MouseNameTests {
    @Test func aNameOfYourOwnAndBack() throws {
        var s = GlyoSettings()
        s.devices["mx"] = DeviceScrollSettings(smoothScrolling: false)
        let old = s
        let change = try #require(MouseName.change(to: " Desk mouse ", of: "mx", named: "MX Master 3S", in: s))
        #expect(change.text == "This mouse is called Desk mouse now")
        change.apply(to: &s)
        #expect(s.devices["mx"]?.nickname == "Desk mouse")
        #expect(change.canUndo(in: s))
        change.undo(in: &s)
        #expect(s == old)
    }

    @Test func itsOwnNameOrNoneIsNoNickname() throws {
        var s = GlyoSettings()
        #expect(MouseName.change(to: "MX Master 3S", of: "mx", named: "MX Master 3S", in: s) == nil)
        s.devices["mx"] = DeviceScrollSettings(nickname: "Desk mouse")
        let change = try #require(MouseName.change(to: "  ", of: "mx", named: "MX Master 3S", in: s))
        #expect(change.text == "This mouse is called MX Master 3S again")
        change.apply(to: &s)
        #expect(s.devices["mx"] == nil)
    }
}
