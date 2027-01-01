import DeviceDatabase
import Foundation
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

    // MARK: Who makes it

    private let taught = DeviceEntry(id: "user-x", name: "X", brand: "Unknown", controls: [], source: "Learned with Glyo setup on 2026-12-30")

    @Test func whoMakesAMouseYouTaught() throws {
        var s = GlyoSettings()
        let old = s
        #expect(MouseMaker.name(taught, id: "x", in: s) == "")
        let change = try #require(MouseMaker.change(to: " Acme ", of: "x", taught, in: s))
        #expect(change.text == "Its maker is Acme now" && change.deviceID == "x")
        change.apply(to: &s)
        #expect(MouseMaker.name(taught, id: "x", in: s) == "Acme")
        // The file you save for others says it too. What it's called inside Glyo stays yours.
        #expect(MouseMaker.entry(taught, id: "x", in: s).brand == "Acme" && MouseMaker.entry(taught, id: "x", in: s).id == "user-x")
        #expect(change.canUndo(in: s))
        change.undo(in: &s)
        #expect(s == old)
    }

    /// A file from before has no maker in it, and one without a maker looks as it always did.
    @Test func oldSettingsStayAsTheyWere() throws {
        let old = Data(#"{"smoothScrolling":false,"reverseVertical":false,"reverseHorizontal":false,"nickname":"Desk"}"#.utf8)
        var device = try JSONDecoder().decode(DeviceScrollSettings.self, from: old)
        #expect(device.maker == nil && device.nickname == "Desk")
        #expect(try !String(decoding: JSONEncoder().encode(device), as: UTF8.self).contains("maker"))
        device.maker = "Acme"
        #expect(try JSONDecoder().decode(DeviceScrollSettings.self, from: JSONEncoder().encode(device)) == device)
    }

    @Test func theMakerFromSetupIsNoChange() throws {
        var s = GlyoSettings(), entry = taught
        entry.brand = "Acme"
        #expect(MouseMaker.name(entry, id: "x", in: s) == "Acme")
        #expect(MouseMaker.change(to: "Acme", of: "x", entry, in: s) == nil)
        s.devices["x"] = DeviceScrollSettings(maker: "Other")
        #expect(try #require(MouseMaker.change(to: "", of: "x", entry, in: s)).text == "Its maker is Acme again")
        s.devices["x"] = DeviceScrollSettings(maker: "Other")
        #expect(try #require(MouseMaker.change(to: "", of: "x", taught, in: s)).text == "Its maker is gone")
    }
}
