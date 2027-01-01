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

    // MARK: Saying so, and the copy

    @Test func itSaysWhatIsGone() {
        let copy = URL(fileURLWithPath: "/tmp/x.json")
        #expect(UnreadSettings(copy: copy, isAll: true).text == "Glyo couldn’t read its settings, so it started fresh. It kept a copy of the old file.")
        #expect(UnreadSettings(copy: copy, isAll: false).text == "Glyo couldn’t read some of its settings, so those are as they came. The rest is still yours. It kept a copy of the old file.")
        #expect(!UnreadSettings(copy: nil, isAll: true).text.contains("copy"))
    }

    /// Opened again and again before anyone has read the note: one copy, not one for each time.
    @Test func theSameFileIsKeptOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("glyo-unread-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("settings.json")
        try Data("{ not json".utf8).write(to: file)
        let first = try UnreadSettings.keepCopy(of: file, now: Date(timeIntervalSince1970: 0)), again = try UnreadSettings.keepCopy(of: file, now: Date(timeIntervalSince1970: 60))
        #expect(first.resolvingSymlinksInPath() == again.resolvingSymlinksInPath())
        #expect(try Data(contentsOf: first) == Data("{ not json".utf8))
        #expect(FileManager.default.fileExists(atPath: file.path))
        try Data("{ also not".utf8).write(to: file)
        let other = try UnreadSettings.keepCopy(of: file, now: Date(timeIntervalSince1970: 120))
        #expect(other.lastPathComponent != first.lastPathComponent)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 3)
    }

    /// Most people open the window long after Glyo started. It's still said then, and never again once it was read.
    @Test func itWaitsUntilSomeoneReadsIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("glyo-waiting-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(UnreadSettings.waiting(in: folder) == nil)
        let copy = folder.appendingPathComponent("settings-unreadable-1.json")
        try Data("{".utf8).write(to: copy)
        UnreadSettings(copy: copy, isAll: false).wait(in: folder)
        #expect(UnreadSettings.waiting(in: folder)?.isAll == false)
        #expect(UnreadSettings.waiting(in: folder)?.copy?.lastPathComponent == copy.lastPathComponent)
        // Thrown away meanwhile: then it isn't promised.
        try FileManager.default.removeItem(at: copy)
        #expect(UnreadSettings.waiting(in: folder)?.copy == nil && UnreadSettings.waiting(in: folder) != nil)
        UnreadSettings.wasRead(in: folder)
        #expect(UnreadSettings.waiting(in: folder) == nil)
    }
}
