import Foundation
import GlyoModel
import Testing
@testable import Profiles

@Suite struct ProfileTransferTests {
    private func figma() -> Profile {
        var o = ProfileOverrides(scrolling: .init(preset: .precise))
        o.setBinding(ButtonBinding(button: 3, click: .system(.missionControl), hold: .shellCommand("rm -rf ~")), for: 3)
        return Profile(name: "Figma", match: .app("com.figma.Desktop"), overrides: o,
                       ring: ActionRingConfig(slots: [.action(.appleScript(source: "beep")), .action(.media(.mute)), .group(RingGroup(slots: [.shellCommand("ls"), .media(.next)])), nil]))
    }

    @Test func exportThenImportKeepsTheSettings() throws {
        let data = try ProfileTransfer.export([figma()])
        let preview = try ProfileTransfer.preview(data, into: [])
        let back = ProfileTransfer.profilesToAdd(preview, keepRisky: true)
        #expect(back.count == 1)
        #expect(back[0].overrides == figma().overrides)
        #expect(back[0].ring == figma().ring)
        #expect(back[0].id != figma().id, "imported profiles get fresh IDs")
    }

    @Test func riskyActionsAreListedAndStrippedUnlessKept() throws {
        let preview = try ProfileTransfer.preview(try ProfileTransfer.export([figma()]), into: [])
        #expect(preview.risky.count == 3)
        #expect(preview.risky.contains("Figma: Shell command"))
        let safe = ProfileTransfer.profilesToAdd(preview, keepRisky: false)[0]
        #expect(safe.overrides.binding(for: 3)?.hold == nil)
        #expect(safe.overrides.binding(for: 3)?.click == .system(.missionControl))
        #expect(safe.ring?.allActions == [.media(.mute), .media(.next)])
    }

    @Test func clashingNamesGetANumber() throws {
        var a = figma(), b = figma()
        a.match = .app("test.a")
        b.match = .app("test.b")
        let preview = try ProfileTransfer.preview(try ProfileTransfer.export([a, b]), into: [figma()])
        #expect(preview.profiles.map(\.name) == ["Figma 2", "Figma 3"])
    }

    private func loading(_ file: [Profile], into old: [Profile]) throws -> [Profile] {
        ProfileTransfer.merging(try ProfileTransfer.preview(try ProfileTransfer.export(file), into: old), keepRisky: true, into: old)
    }
    private func has(_ place: ProfileMatch, _ name: String) -> Profile {
        var p = Profile(name: name, match: place)
        p.overrides.thumbWheel = .init(layer: .volume)
        return p
    }

    /// An app, a mouse or a display has one place. What's loaded takes its seat and its ID, and its own name.
    @Test func loadingReplacesWhatIsThere() throws {
        for place in [ProfileMatch.app("x"), .device("x"), .display("x")] {
            let old = [has(.app("other"), "Other"), has(place, "Mine"), has(.app("last"), "Last")]
            let new = try loading([Profile(name: "Loaded", match: place, glyoOff: true)], into: old)
            #expect(new.map(\.name) == ["Other", "Loaded", "Last"])
            #expect(new.map(\.id) == old.map(\.id))
            #expect(new[1].glyoOff && new[1].overrides.thumbWheel == nil)
        }
        // The same ID means different things for an app and for a mouse.
        #expect(try loading([has(.device("x"), "G304")], into: [has(.app("x"), "X")]).count == 2)
    }

    @Test func theSameNameGetsNoNumberWhenItIsReplaced() throws {
        #expect(try loading([figma()], into: [figma()]).map(\.name) == ["Figma"])
    }

    /// Only the part that's loaded is replaced in a place that covers more.
    @Test func aPlaceForTwoAppsKeepsTheOther() throws {
        let old = [has(.app("a", "b"), "Both")]
        let new = try loading([has(.app("a"), "A")], into: old)
        #expect(new.map(\.match.ids) == [["b"], ["a"]])
        #expect(new[0].id == old[0].id)
    }

    /// The first of two was the only one that ever worked, in a file as well as in the settings.
    @Test func neverTwoForTheSameThing() throws {
        var first = figma(), second = figma()
        first.glyoOff = true
        second.name = "Figma 2"
        let fromFile = try loading([first, second], into: [])
        #expect(fromFile.count == 1 && fromFile[0].glyoOff)
        // Two from an older version: both make room for the one that's loaded.
        let old = [first, has(.app("other"), "Other"), second]
        let new = try loading([figma()], into: old)
        #expect(new.map(\.name) == ["Figma", "Other"])
        #expect(ProfileTransfer.replaced(by: try ProfileTransfer.preview(try ProfileTransfer.export([figma()]), into: old), in: old).map(\.name) == ["Figma", "Figma 2"])
    }

    /// A settings file with two places for one app keeps both, and the first one works.
    @Test func anOldFileWithTwoStaysAsItIs() throws {
        var s = GlyoSettings(), first = figma(), second = figma()
        first.overrides.thumbWheel = .init(layer: .volume)
        second.name = "Figma 2"
        s.profiles = [first, second]
        let back = try JSONDecoder().decode(GlyoSettings.self, from: JSONEncoder().encode(s))
        #expect(back.profiles == s.profiles)
        #expect(ProfileResolver.matching(back, ProfileContext(app: "com.figma.Desktop")).map(\.id) == [first.id])
    }

    @Test func rejectsOtherFiles() {
        #expect(throws: ProfileTransfer.ImportError.notAProfileFile) {
            try ProfileTransfer.preview(Data("{\"hello\":1}".utf8), into: [])
        }
        #expect(throws: ProfileTransfer.ImportError.newerVersion(9)) {
            try ProfileTransfer.preview(Data("{\"glyoProfiles\":9,\"profiles\":[]}".utf8), into: [])
        }
        #expect(throws: ProfileTransfer.ImportError.empty) {
            try ProfileTransfer.preview(Data("{\"glyoProfiles\":1,\"profiles\":[]}".utf8), into: [])
        }
    }

    /// Files exported while the app was still called Glide (before Nov 19, 2026) still import.
    @Test func importsFilesFromBeforeTheRename() throws {
        let old = #"{"glideProfiles":1,"profiles":[{"name":"Game","match":{"kind":"app","ids":["com.example.game"]},"glideOff":true}]}"#
        let preview = try ProfileTransfer.preview(Data(old.utf8), into: [])
        #expect(preview.profiles.count == 1)
        #expect(preview.profiles[0].glyoOff)
        let saved = try JSONEncoder().encode(preview.profiles[0])
        #expect(String(decoding: saved, as: UTF8.self).contains("\"glyoOff\":true"))
    }
}
