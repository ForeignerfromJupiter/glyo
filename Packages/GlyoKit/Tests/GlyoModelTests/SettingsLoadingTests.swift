import Foundation
import Testing
@testable import GlyoModel

/// A settings file Glyo can't fully read must cost as little as possible (found Dec 24: one bad value reset everything).
@Suite struct SettingsLoadingTests {
    private func file(_ change: (inout [String: Any]) -> Void = { _ in }) throws -> Data {
        var s = GlyoSettings()
        s.scrolling.choose(.fast)
        s.buttons = [ButtonBinding(button: 3, click: .actionRing), ButtonBinding(button: 4, click: .actionRing)]
        s.mediaSeek = false
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
        change(&json)
        return try JSONSerialization.data(withJSONObject: json)
    }

    @Test func aGoodFileLoadsCompletely() throws {
        let loaded = GlyoSettings.load(try file())
        #expect(loaded.complete)
        #expect(loaded.settings.scrolling.preset == .fast)
        #expect(loaded.settings.buttons.count == 2)
    }

    /// The preset "No glide" had another name until 1.0.4. Files keep the old one, so they work in both directions.
    @Test func theRenamedPresetReadsOldFilesAndWritesTheSameName() throws {
        #expect(try JSONDecoder().decode([ScrollPreset].self, from: Data(#"["mosLike"]"#.utf8)) == [.noGlide])
        #expect(String(decoding: try JSONEncoder().encode([ScrollPreset.noGlide]), as: UTF8.self) == #"["mosLike"]"#)
        #expect(ScrollPreset.allCases.map(\.displayName) == ["Precise", "Natural", "Fast", "No glide"])
    }

    /// Settings from 1.0.4 and earlier don't have the switch: it starts on.
    @Test func scrollingThePageFirstStartsOn() throws {
        #expect(GlyoSettings.load(try file { $0["mediaVolumeWaits"] = nil }).settings.mediaVolumeWaits)
        #expect(!GlyoSettings.load(try file { $0["mediaVolumeWaits"] = false }).settings.mediaVolumeWaits)
    }

    @Test func oneBadSettingLosesOnlyItself() throws {
        let loaded = GlyoSettings.load(try file { $0["profiles"] = "oops" })
        #expect(!loaded.complete)
        #expect(loaded.settings.scrolling.preset == .fast)
        #expect(loaded.settings.buttons.count == 2)
        #expect(!loaded.settings.mediaSeek)
    }

    @Test func anUnknownButtonActionLosesOnlyThatButton() throws {
        let loaded = GlyoSettings.load(try file { json in
            var buttons = json["buttons"] as? [Any] ?? []
            buttons[0] = ["button": 3, "click": ["fromTheFuture": [:]]]
            json["buttons"] = buttons
        })
        #expect(!loaded.complete)
        #expect(loaded.settings.buttons.map(\.button) == [4])
        #expect(loaded.settings.scrolling.preset == .fast)
    }

    @Test(arguments: ["", "not json {{{", "[]", "{\"version\": 2, \"scrol"])
    func anUnreadableFileGivesDefaultsAndSaysSo(_ text: String) {
        let loaded = GlyoSettings.load(Data(text.utf8))
        #expect(!loaded.complete)
        #expect(loaded.settings == GlyoSettings())
    }

    @Test func hugeNumbersAreBroughtBackIntoRange() throws {
        let loaded = GlyoSettings.load(try file { $0["scrolling"] = ["preset": "natural", "tuning": ["speed": 1e300, "acceleration": -5, "glide": 1e300, "momentum": true]] })
        #expect(loaded.settings.scrolling.tuning == ScrollTuning(speed: 2, acceleration: 0, glide: 2, momentum: true))
    }
}
