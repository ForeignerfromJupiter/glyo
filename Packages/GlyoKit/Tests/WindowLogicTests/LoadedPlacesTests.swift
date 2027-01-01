import Foundation
import GlyoModel
import Profiles
import Testing
@testable import WindowLogic

@Suite struct LoadedPlacesTests {
    private func place(_ name: String, _ action: GlyoAction? = nil) -> Profile {
        var p = Profile(name: name, match: .app("test.\(name.lowercased())"))
        if let action { p.overrides.buttons = [ButtonBinding(button: 4, click: action)] }
        return p
    }

    private func loaded(_ places: [Profile], into s: GlyoSettings = GlyoSettings()) throws -> LoadedPlaces {
        LoadedPlaces(try ProfileTransfer.preview(ProfileTransfer.export(places), into: s.profiles))
    }

    @Test func theQuestionNamesThePlaces() throws {
        #expect(try loaded([place("Figma")]).question == "Load what’s different in Figma?")
        #expect(try loaded([place("Figma"), place("Slack")]).question == "Load what’s different in Figma and Slack?")
        #expect(try loaded((1...5).map { place("App \($0)") }).question == "Load what’s different in 5 places?")
        #expect(try loaded([place("Figma")]).risky.isEmpty)
    }

    /// The same check as today: what runs code or opens things is listed, and can be left out.
    @Test func whatCouldDoHarmIsLeftOutOrKept() throws {
        var s = GlyoSettings()
        s.profiles = [place("Mail")]
        let old = s
        let file = try loaded([place("Figma", .shellCommand("rm x"))], into: s)
        #expect(file.risky.count == 1)
        let without = file.change(keepRisky: false, in: s), with = file.change(keepRisky: true, in: s)
        without.apply(to: &s)
        #expect(s.profiles.map(\.name) == ["Mail", "Figma"])
        #expect(s.profiles[1].overrides.buttons.contains { $0.click == .shellCommand("rm x") } == false)
        #expect(without.canUndo(in: s))
        without.undo(in: &s)
        #expect(s == old)
        with.apply(to: &s)
        #expect(s.profiles[1].overrides.buttons.first?.click == .shellCommand("rm x"))
        #expect(with.text == "Loaded what’s different in Figma")
    }

    /// Never two places for the same app: only the first of them would ever work.
    @Test func whatIsThereIsReplaced() throws {
        var s = GlyoSettings()
        s.profiles = [place("Mail"), place("Figma", .system(.copy)), place("Slack")]
        let old = s
        let file = try loaded([place("Figma", .system(.paste))], into: s)
        #expect(file.question == "Load what’s different in Figma?")
        #expect(file.replacing(in: s) == "What’s different in Figma now will be replaced. Undo brings it back.")
        let change = file.change(keepRisky: true, in: s)
        change.apply(to: &s)
        #expect(s.profiles.map(\.name) == ["Mail", "Figma", "Slack"])
        #expect(s.profiles[1].overrides.buttons.first?.click == .system(.paste))
        // The place that's picked at the bottom is still the same one.
        #expect(s.profiles[1].id == old.profiles[1].id)
        #expect(ProfileResolver.matching(s, ProfileContext(app: "test.figma")).first?.overrides.buttons.first?.click == .system(.paste))
        change.undo(in: &s)
        #expect(s == old)
        #expect(try loaded([place("Brave")], into: s).replacing(in: s) == "It’s added to what you have. Undo takes it out again.")
        #expect(try loaded([place("Brave"), place("Figma"), place("Mail")], into: s).replacing(in: s) == "What’s different in Mail and Figma now will be replaced, and the rest is added. Undo brings it back.")
    }
}
