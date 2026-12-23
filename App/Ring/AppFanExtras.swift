import AppKit
import CoreServices
import GlyoModel

/// Extra bubbles an app's fan can show beyond its windows and "New…" menu items (Nov 13, Ashik's ask):
/// a browser's video tabs (YouTube, Netflix…) and Figma's recent files.
///
/// Browser tabs come over AppleScript, which macOS guards with an "allow Glyo to control Brave?" prompt.
/// Glyo never triggers that prompt by surprise: until it's answered, the fan offers a "Show tabs" bubble
/// that asks.
enum BrowserTabs {
    struct Tab {
        var windowID: Int
        /// 1-based, as AppleScript counts.
        var index: Int
        var title: String
        var url: URL
        var isActive: Bool
    }

    /// Browsers whose tabs Glyo can read: the Chromium family shares one scripting dictionary, Safari has its own.
    static let chromium: Set<String> = ["com.brave.Browser", "com.google.Chrome", "com.microsoft.edgemac",
                                        "com.vivaldi.Vivaldi", "company.thebrowser.Browser", "com.google.Chrome.beta",
                                        "ai.perplexity.comet", "com.operasoftware.Opera"]
    static let safari: Set<String> = ["com.apple.Safari"]

    static func supports(_ bundleID: String) -> Bool { chromium.contains(bundleID) || safari.contains(bundleID) }

    enum Permission { case granted, notAsked, denied }

    /// Asks macOS whether Glyo may script this (running) app, without showing a prompt.
    static func permission(_ bundleID: String) -> Permission {
        switch status(bundleID, ask: false) {
        case noErr: .granted
        case OSStatus(errAEEventWouldRequireUserConsent): .notAsked
        default: .denied
        }
    }

    /// Shows macOS's permission prompt (it blocks until answered, so it runs off the main thread).
    static func requestPermission(_ bundleID: String, then done: @escaping @MainActor (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let granted = status(bundleID, ask: true) == noErr
            DispatchQueue.main.async { done(granted) }
        }
    }

    private static func status(_ bundleID: String, ask: Bool) -> OSStatus {
        guard let data = bundleID.data(using: .utf8) else { return OSStatus(procNotFound) }
        let target = NSAppleEventDescriptor(descriptorType: typeApplicationBundleID, data: data)
        guard let desc = target?.aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
    }

    /// Every tab of every window, read with four Apple events (not one per tab), so a browser with a hundred
    /// tabs still answers in a few milliseconds. Nil if the browser didn't answer.
    static func tabs(_ bundleID: String) -> [Tab]? {
        let isSafari = safari.contains(bundleID)
        let title = isSafari ? "name" : "title"
        let active = isSafari ? "index of current tab of every window" : "active tab index of every window"
        // A browser that hangs must not hang Glyo (the default wait is two minutes).
        let source = """
        with timeout of 1 second
            tell application id "\(bundleID)"
                return {id of every window, \(active), URL of every tab of every window, \(title) of every tab of every window}
            end tell
        end timeout
        """
        var error: NSDictionary?
        guard let result = NSAppleScript(source: source)?.executeAndReturnError(&error), result.numberOfItems == 4 else { return nil }
        func list(_ d: NSAppleEventDescriptor?) -> [NSAppleEventDescriptor] {
            guard let d, d.numberOfItems > 0 else { return [] }
            return (1...d.numberOfItems).compactMap { d.atIndex($0) }
        }
        let ids = list(result.atIndex(1)).map { Int($0.int32Value) }
        let actives = list(result.atIndex(2)).map { Int($0.int32Value) }
        let urls = list(result.atIndex(3)).map { list($0).map { $0.stringValue ?? "" } }
        let titles = list(result.atIndex(4)).map { list($0).map { $0.stringValue ?? "" } }
        var tabs: [Tab] = []
        for (w, id) in ids.enumerated() where w < urls.count && w < titles.count {
            for (t, string) in urls[w].enumerated() {
                guard let url = URL(string: string) else { continue }
                let name = t < titles[w].count ? titles[w][t] : ""
                tabs.append(Tab(windowID: id, index: t + 1, title: name, url: url, isActive: w < actives.count && actives[w] == t + 1))
            }
        }
        return tabs
    }

    /// The address of the tab in front, or nil if the browser didn't answer within a second.
    static func frontURL(_ bundleID: String) -> URL? {
        let tab = safari.contains(bundleID) ? "current tab" : "active tab"
        let source = """
        with timeout of 1 second
            tell application id "\(bundleID)"
                if (count of windows) is 0 then return ""
                return URL of \(tab) of front window
            end tell
        end timeout
        """
        var error: NSDictionary?
        guard let string = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue, !string.isEmpty else { return nil }
        return URL(string: string)
    }

    /// Brings one tab (and its window) to the front.
    static func show(_ tab: Tab, in bundleID: String) {
        let pick = safari.contains(bundleID)
            ? "set current tab of window id \(tab.windowID) to tab \(tab.index) of window id \(tab.windowID)"
            : "set active tab index of window id \(tab.windowID) to \(tab.index)"
        let source = """
        with timeout of 1 second
            tell application id "\(bundleID)"
                \(pick)
                set index of window id \(tab.windowID) to 1
                activate
            end tell
        end timeout
        """
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
    }
}

/// Video and music sites, by address and by window title. Used for the fan's media tabs and for the thumb
/// wheel's automatic seeking.
enum MediaSites {
    struct Site {
        var name: String
        var hosts: [String]
        /// Only addresses with one of these path prefixes count as "playing something" (empty: any page).
        var paths: [String]
        /// Text a browser window's title contains on this site.
        var titleMarks: [String]
    }

    /// `paths`: the player pages (the address contains one of them). Browse, search and channel pages don't
    /// count, so the horizontal wheel still scrolls their rows sideways (Ashik, Nov 13).
    static let all: [Site] = [
        Site(name: "YouTube", hosts: ["youtube.com", "youtu.be"], paths: ["/watch", "/live/", "/embed/"], titleMarks: [" - YouTube"]),
        Site(name: "YouTube Music", hosts: ["music.youtube.com"], paths: ["/watch"], titleMarks: ["YouTube Music"]),
        Site(name: "Netflix", hosts: ["netflix.com"], paths: ["/watch/"], titleMarks: ["Netflix"]),
        Site(name: "Prime Video", hosts: ["primevideo.com"], paths: ["/detail/", "/watch"], titleMarks: ["Prime Video"]),
        Site(name: "Disney+", hosts: ["disneyplus.com"], paths: ["/video/", "/play/"], titleMarks: ["Disney+"]),
        Site(name: "Hotstar", hosts: ["hotstar.com"], paths: ["/watch"], titleMarks: ["Hotstar"]),
        Site(name: "JioCinema", hosts: ["jiocinema.com"], paths: ["/watch"], titleMarks: ["JioCinema"]),
        Site(name: "Crunchyroll", hosts: ["crunchyroll.com"], paths: ["/watch/"], titleMarks: ["Crunchyroll"]),
        Site(name: "Twitch", hosts: ["twitch.tv"], paths: ["/videos/"], titleMarks: [" - Twitch"]),
        Site(name: "Vimeo", hosts: ["vimeo.com"], paths: [], titleMarks: [" on Vimeo"]),
    ]

    /// The site this address plays media on, if any.
    static func site(for url: URL) -> Site? {
        guard let site = siteOwning(url) else { return nil }
        if site.paths.isEmpty { return site }
        let path = url.path().lowercased()
        return site.paths.contains { path.contains($0) } ? site : nil
    }

    /// The video site this address belongs to, on any of its pages (browse, search, player).
    static func siteOwning(_ url: URL) -> Site? {
        guard let host = url.host()?.lowercased() else { return nil }
        // Most specific host first (music.youtube.com before youtube.com).
        let matches = all.filter { site in site.hosts.contains { host == $0 || host.hasSuffix("." + $0) } }
        guard let site = matches.max(by: { a, b in (a.hosts.map(\.count).max() ?? 0) < (b.hosts.map(\.count).max() ?? 0) }) else {
            return nil
        }
        return site
    }

    /// The site a browser window's title says it's showing, if any.
    static func site(forTitle title: String) -> Site? {
        // YouTube's home page is titled just "YouTube".
        all.first { site in title == site.name || site.titleMarks.contains { title.localizedCaseInsensitiveContains($0) } }
    }

    /// Apps that are media players in their own right; ←/→ seeks in them.
    static let playerApps: Set<String> = ["com.colliderli.iina", "org.videolan.vlc", "com.netflix.Netflix"]
}

/// Figma's recently closed files, read from the Figma desktop app's own settings file (read only; if Figma ever
/// changes the file, this simply finds nothing).
enum FigmaRecents {
    static let bundleID = "com.figma.Desktop"

    struct File {
        var title: String
        var path: String
        var kind: String
    }

    static func recent(limit: Int = 3) -> [File] {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Figma/settings.json")
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let history = root["sharedTabHistory"] as? [[String: Any]] else { return [] }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE MMM dd yyyy HH:mm:ss 'GMT'Z"
        func date(_ entry: [String: Any]) -> Date {
            // "Tue Mar 17 2026 15:14:18 GMT+0530 (India Standard Time)": drop the zone name.
            guard let s = entry["dateClosed"] as? String else { return .distantPast }
            let trimmed = s.components(separatedBy: " (").first ?? s
            return formatter.date(from: trimmed) ?? .distantPast
        }
        var seen = Set<String>()
        var files: [File] = []
        for entry in history.sorted(by: { date($0) > date($1) }) {
            // Prototypes open in a viewer, not as files.
            guard let path = entry["path"] as? String, !path.hasPrefix("/proto"),
                  let title = entry["title"] as? String, !title.isEmpty else { continue }
            // One bubble per file, whatever page of it was open.
            let key = path.split(separator: "/").prefix(2).joined(separator: "/")
            guard seen.insert(key).inserted else { continue }
            files.append(File(title: title, path: path, kind: entry["editorType"] as? String ?? "design"))
            if files.count == limit { break }
        }
        return files
    }

    /// Opens a file in the Figma desktop app through its own `figma://` links.
    static func open(_ file: File) {
        guard let url = URL(string: "figma:/" + file.path) else { return }
        NSWorkspace.shared.open(url)
    }
}
