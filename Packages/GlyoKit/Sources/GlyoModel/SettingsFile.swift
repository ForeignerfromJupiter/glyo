import Foundation

/// Glyo's settings on disk, and whether what's there is what Glyo has.
///
/// Opening and quitting a new version changes nothing: the file is only written when something differs from it. So going back
/// to the version before works as long as you haven't changed anything.
public struct SettingsFile {
    public let url: URL
    /// The file isn't what Glyo has.
    public private(set) var isUnsaved: Bool

    public init(_ url: URL) {
        self.url = url
        isUnsaved = true
    }

    /// Nil: there is none yet. `complete` is false when some of it couldn't be read; then the next save replaces it.
    public mutating func load() -> (settings: GlyoSettings, complete: Bool)? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let loaded = (try? Data(contentsOf: url)).map(GlyoSettings.load) ?? (settings: GlyoSettings(), complete: false)
        isUnsaved = !loaded.complete
        return loaded
    }

    public mutating func changed() { isUnsaved = true }

    public mutating func save(_ settings: GlyoSettings) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(settings).write(to: url, options: .atomic)
        isUnsaved = false
    }

    /// When Glyo quits.
    public mutating func saveIfNeeded(_ settings: GlyoSettings) throws { if isUnsaved { try save(settings) } }
}
