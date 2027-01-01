import Foundation
import GlyoModel
import Testing

private extension Optional {
    func unwrapped() throws -> Wrapped { try #require(self) }
}

@Suite struct SettingsFileTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("glyo-settings-\(UUID().uuidString)")
    private var url: URL { folder.appendingPathComponent("Glyo/settings.json") }
    private func load(_ file: inout SettingsFile) -> (settings: GlyoSettings, complete: Bool)? { file.load() }
    private func put(_ text: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    /// An older version's file, with a part this one writes differently: quitting leaves every byte.
    @Test func quittingLeavesAFileNobodyChanged() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = #"{"version":2,  "mediaSeek":false}"#
        try put(old)
        var file = SettingsFile(url)
        let loaded = try load(&file).unwrapped()
        #expect(loaded.complete && !loaded.settings.mediaSeek && !file.isUnsaved)
        try file.saveIfNeeded(loaded.settings)
        #expect(try String(contentsOf: url, encoding: .utf8) == old)
    }

    @Test func quittingRightAfterAChangeSavesIt() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try put(#"{"version":2}"#)
        var file = SettingsFile(url)
        var settings = try load(&file).unwrapped().settings
        settings.mediaSeek = false
        file.changed()
        try file.saveIfNeeded(settings)
        #expect(!file.isUnsaved)
        var again = SettingsFile(url)
        let after = try load(&again).unwrapped()
        #expect(after.settings == settings)
    }

    /// The change was saved in the meantime: quitting doesn't write a second time.
    @Test func quittingLaterWritesNothing() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var file = SettingsFile(url)
        try file.save(GlyoSettings())
        try put("somebody else's")
        try file.saveIfNeeded(GlyoSettings())
        #expect(try String(contentsOf: url, encoding: .utf8) == "somebody else's")
    }

    @Test func theFirstTimeThereIsNoFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var file = SettingsFile(url)
        let nothing = file.load()
        #expect(nothing == nil && file.isUnsaved)
        // Its folder isn't there either.
        try file.saveIfNeeded(GlyoSettings())
        let after = try load(&file).unwrapped()
        #expect(after.complete)
    }

    /// A damaged file is replaced by what could be read. The app keeps a copy first.
    @Test(arguments: ["", "{", #"{"mediaSeek": "no", "mediaVolume": false}"#])
    func aDamagedFileIsReplaced(text: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try put(text)
        var file = SettingsFile(url)
        let loaded = try load(&file).unwrapped()
        #expect(!loaded.complete && file.isUnsaved)
        try file.saveIfNeeded(loaded.settings)
        let after = try load(&file).unwrapped()
        #expect(after.complete)
    }

    /// It couldn't be written, so it's tried again.
    @Test func aFailedSaveIsntForgotten() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var file = SettingsFile(url)
        #expect((try? file.save(GlyoSettings())) == nil)
        #expect(file.isUnsaved)
    }
}
