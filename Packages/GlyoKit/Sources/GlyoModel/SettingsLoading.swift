import Foundation

extension GlyoSettings {
    /// Reads a settings file and keeps everything it can. `complete` is false when something had to be left out,
    /// for example a damaged part, or an action that only a newer Glyo knows. The caller keeps the original then.
    public static func load(_ data: Data) -> (settings: GlyoSettings, complete: Bool) {
        if let all = try? JSONDecoder().decode(GlyoSettings.self, from: data) { return (all, true) }
        guard let file = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return (GlyoSettings(), false) }

        func reads(_ part: [String: Any]) -> GlyoSettings? {
            guard let data = try? JSONSerialization.data(withJSONObject: part) else { return nil }
            return try? JSONDecoder().decode(GlyoSettings.self, from: data)
        }
        // One setting at a time; in a list (buttons, profiles) or per mouse, one entry at a time.
        var kept: [String: Any] = [:]
        for (key, value) in file {
            if reads([key: value]) != nil {
                kept[key] = value
            } else if let list = value as? [Any] {
                kept[key] = list.filter { reads([key: [$0]]) != nil }
            } else if key == "devices", let mice = value as? [String: Any] {
                kept[key] = mice.filter { reads([key: [$0.key: $0.value]]) != nil }
            }
        }
        return (reads(kept) ?? GlyoSettings(), false)
    }
}

/// A settings file that couldn't be read whole. Said once, in plain words, with the old file kept.
public struct UnreadSettings: Codable, Equatable, Sendable {
    /// Nil: it couldn't be kept either.
    public var copy: URL?
    /// Nothing in it could be read.
    public var isAll: Bool

    public init(copy: URL?, isAll: Bool) { (self.copy, self.isAll) = (copy, isAll) }

    public var text: String {
        (isAll ? "Glyo couldn’t read its settings, so it started fresh." : "Glyo couldn’t read some of its settings, so those are as they came. The rest is still yours.")
            + (copy == nil ? "" : " It kept a copy of the old file.")
    }

    // Glyo may have started long before anyone opens its window, so this waits beside the settings until it's read.
    private static func note(in folder: URL) -> URL { folder.appendingPathComponent("unread-settings.json") }

    public static func waiting(in folder: URL) -> UnreadSettings? {
        guard let data = try? Data(contentsOf: note(in: folder)), var found = try? JSONDecoder().decode(UnreadSettings.self, from: data) else { return nil }
        if let copy = found.copy, !FileManager.default.fileExists(atPath: copy.path) { found.copy = nil }
        return found
    }

    public func wait(in folder: URL) { try? JSONEncoder().encode(self).write(to: Self.note(in: folder), options: .atomic) }

    public static func wasRead(in folder: URL) { try? FileManager.default.removeItem(at: note(in: folder)) }

    /// Keeps the original beside it, because the next save replaces it. The same file is only kept once.
    public static func keepCopy(of url: URL, now: Date = Date()) throws -> URL {
        let folder = url.deletingLastPathComponent(), files = FileManager.default
        if let old = try? Data(contentsOf: url),
           let same = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.first(where: {
               $0.lastPathComponent.hasPrefix("settings-unreadable-") && (try? Data(contentsOf: $0)) == old
           }) { return same }
        let stamp = now.formatted(.iso8601.year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: false).timeSeparator(.omitted))
        let copy = folder.appendingPathComponent("settings-unreadable-\(stamp).json")
        // An unreadable file can't be copied, but it can still be moved out of the way.
        do { try files.copyItem(at: url, to: copy) } catch { try files.moveItem(at: url, to: copy) }
        return copy
    }
}
