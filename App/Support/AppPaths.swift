import Foundation
import os

/// Where Glyo keeps its files. Everything stays on this Mac (PRD privacy rules).
enum AppPaths {
    static var support: URL { supportFolder }

    /// Worked out once, on first use, so the old folder is carried over before anything reads settings.
    private static let supportFolder: URL = {
        // Developer shortcut: `-GlyoSupportFolder /path` runs with a separate settings folder (screenshots, demos).
        #if DEBUG
        if let path = UserDefaults.standard.string(forKey: "GlyoSupportFolder"), !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        #endif
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // Debug builds are their own app ("Glyo Dev"), so they never write into the installed Glyo's settings.
        if Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true {
            return base.appendingPathComponent("Glyo Dev", isDirectory: true)
        }
        let folder = base.appendingPathComponent("Glyo", isDirectory: true)
        carryOver(from: base.appendingPathComponent("Glide", isDirectory: true), to: folder)
        return folder
    }()

    /// Glyo was called Glide until Nov 2026. The first time Glyo runs, it copies the old folder (settings,
    /// learned mice, the diverts note, recordings), so nothing has to be set up again. The old folder is left
    /// alone; it can be deleted by hand.
    static func carryOver(from old: URL, to new: URL, fileManager: FileManager = .default) {
        guard !fileManager.fileExists(atPath: new.path), fileManager.fileExists(atPath: old.path) else { return }
        let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "app")
        do {
            try fileManager.copyItem(at: old, to: new)
            log.notice("Carried settings over from the Glide folder")
        } catch {
            log.error("Couldn't carry settings over from the Glide folder: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Device files made by setup (M5), in the same format as Glyo's bundled ones.
    static var devices: URL {
        support.appendingPathComponent("devices", isDirectory: true)
    }

    /// Feel-lab scroll recordings (upgrade 5).
    static var recordings: URL {
        support.appendingPathComponent("recordings", isDirectory: true)
    }
}
