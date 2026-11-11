import Foundation

/// Where Glide keeps its files. Everything stays on this Mac (PRD privacy rules).
enum AppPaths {
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Glide", isDirectory: true)
    }

    /// Device files made by setup (M5), in the same format as Glide's bundled ones.
    static var devices: URL {
        support.appendingPathComponent("devices", isDirectory: true)
    }

    /// Feel-lab scroll recordings (upgrade 5).
    static var recordings: URL {
        support.appendingPathComponent("recordings", isDirectory: true)
    }
}
