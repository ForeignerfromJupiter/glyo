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
        LoadedPlaces(try ProfileTransfer.preview(ProfileTransfer.export(places), existingNames: Set(s.profiles.map(\.name))))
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
}
