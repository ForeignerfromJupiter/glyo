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
