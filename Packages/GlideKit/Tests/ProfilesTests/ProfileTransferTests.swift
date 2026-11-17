import Foundation
import GlideModel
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
        let preview = try ProfileTransfer.preview(data, existingNames: [])
        let back = ProfileTransfer.profilesToAdd(preview, keepRisky: true)
        #expect(back.count == 1)
        #expect(back[0].overrides == figma().overrides)
        #expect(back[0].ring == figma().ring)
        #expect(back[0].id != figma().id, "imported profiles get fresh IDs")
    }

    @Test func riskyActionsAreListedAndStrippedUnlessKept() throws {
        let preview = try ProfileTransfer.preview(try ProfileTransfer.export([figma()]), existingNames: [])
        #expect(preview.risky.count == 3)
        #expect(preview.risky.contains("Figma: Shell command"))
        let safe = ProfileTransfer.profilesToAdd(preview, keepRisky: false)[0]
        #expect(safe.overrides.binding(for: 3)?.hold == nil)
        #expect(safe.overrides.binding(for: 3)?.click == .system(.missionControl))
        #expect(safe.ring?.allActions == [.media(.mute), .media(.next)])
    }

    @Test func clashingNamesGetANumber() throws {
        let preview = try ProfileTransfer.preview(try ProfileTransfer.export([figma(), figma()]), existingNames: ["Figma"])
        #expect(preview.profiles.map(\.name) == ["Figma 2", "Figma 3"])
    }

    @Test func rejectsOtherFiles() {
        #expect(throws: ProfileTransfer.ImportError.notAProfileFile) {
            try ProfileTransfer.preview(Data("{\"hello\":1}".utf8), existingNames: [])
        }
        #expect(throws: ProfileTransfer.ImportError.newerVersion(9)) {
            try ProfileTransfer.preview(Data("{\"glideProfiles\":9,\"profiles\":[]}".utf8), existingNames: [])
        }
        #expect(throws: ProfileTransfer.ImportError.empty) {
            try ProfileTransfer.preview(Data("{\"glideProfiles\":1,\"profiles\":[]}".utf8), existingNames: [])
        }
    }
}
