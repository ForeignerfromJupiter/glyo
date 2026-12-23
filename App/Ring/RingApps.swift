import AppKit
import GlyoModel

/// Picks the apps for the starting ring's app bubbles (Nov 12, 2026): your default browser first, then the
/// first apps in your Dock. Only apps installed in /Applications count, so system utilities and web apps stay
/// out. Read once, when an untouched starting ring is loaded; after that the ring is yours to edit.
enum RingApps {
    static func suggested(limit: Int = ActionRingConfig.appSlots.count) -> [String] {
        var paths: [String] = []
        func add(_ url: URL?) {
            guard var path = url?.standardizedFileURL.path.trimmingTrailingSlash else { return }
            // Safari lives in a protected system folder; Applications only has a link to it.
            if path.hasSuffix("/System/Applications/Safari.app") { path = "/Applications/Safari.app" }
            guard path.hasPrefix("/Applications/"),
                  path.hasSuffix(".app"), !paths.contains(path), path != Bundle.main.bundleURL.standardizedFileURL.path,
                  FileManager.default.fileExists(atPath: path) else { return }
            paths.append(path)
        }
        add(URL(string: "https://example.com").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) })
        let dock = UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps") as? [[String: Any]] ?? []
        for tile in dock where paths.count < limit {
            let file = (tile["tile-data"] as? [String: Any])?["file-data"] as? [String: Any]
            add((file?["_CFURLString"] as? String).flatMap(URL.init(string:)))
        }
        return Array(paths.prefix(limit))
    }
}

private extension String {
    var trimmingTrailingSlash: String { hasSuffix("/") && count > 1 ? String(dropLast()) : self }
}
