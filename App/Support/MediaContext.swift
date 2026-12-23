import AppKit
import ApplicationServices
import os

/// Notices when a video is in front (Nov 13, Ashik's ask): a media player app (IINA, VLC), or a browser window
/// whose title says YouTube, Netflix, Prime Video… Then the horizontal wheel seeks instead of scrolling sideways.
///
/// Watches only the frontmost app, over Accessibility: its focused window and that window's title (switching
/// tabs changes the title). On a video site, the tab's address decides (player page or not), read over
/// AppleScript once Glyo is allowed to. Nothing is stored.
@MainActor
final class MediaContext {
    private(set) var isMedia = false
    /// A video site's other pages (Netflix rows, Hotstar trays): the horizontal wheel pages their rows (Nov 14).
    private(set) var isBrowse = false
    /// Which site or app, for the log and the menu ("YouTube").
    private(set) var source: String?
    /// The browser in front, while `isBrowse`.
    private(set) var browserPID: pid_t?
    private var state: String?
    private var pid: pid_t?
    var onChange: (() -> Void)?

    private var observer: AXObserver?
    private var appElement: AXUIElement?
    private var watchedWindow: AXUIElement?
    private var bundleID: String?
    private var poll: Timer?
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "media")

    /// Follows a newly frontmost app.
    func follow(_ app: NSRunningApplication?) {
        stopWatching()
        bundleID = app?.bundleIdentifier
        pid = app?.processIdentifier
        if let app, let id = app.bundleIdentifier, BrowserTabs.supports(id) {
            watch(app.processIdentifier)
        }
        evaluate()
    }

    private func watch(_ pid: pid_t) {
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let me = Unmanaged<MediaContext>.fromOpaque(refcon).takeUnretainedValue()
            let name = notification as String
            MainActor.assumeIsolated {
                if name == kAXFocusedWindowChangedNotification || name == kAXMainWindowChangedNotification { me.watchFocusedWindow() }
                me.evaluate()
            }
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
        observer = created
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        appElement = app
        let me = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification] {
            AXObserverAddNotification(created, app, n as CFString, me)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        watchFocusedWindow()
    }

    /// Title changes are reported per window, so the observer moves with the focused window.
    private func watchFocusedWindow() {
        guard let observer, let app = appElement else { return }
        if let old = watchedWindow { AXObserverRemoveNotification(observer, old, kAXTitleChangedNotification as CFString) }
        watchedWindow = Self.focusedWindow(app)
        if let window = watchedWindow {
            AXObserverAddNotification(observer, window, kAXTitleChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
        }
    }

    private func stopWatching() {
        poll?.invalidate()
        poll = nil
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        appElement = nil
        watchedWindow = nil
    }

    /// Looks again (after the browser permission changes, say).
    func refresh() { evaluate() }

    private func evaluate() {
        var found: String?
        var browse: String?
        var onMediaSite = false
        var onOtherPage = false
        var how = ""
        if !isEnabled { scannedURL = nil }   // look again once it's back on
        if isEnabled, let id = bundleID {
            if MediaSites.playerApps.contains(id) {
                found = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName ?? "Player"
            } else if let app = appElement, let window = Self.focusedWindow(app) {
                var rawTitle: CFTypeRef?
                AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &rawTitle)
                let title = rawTitle as? String ?? ""
                if let site = MediaSites.site(forTitle: title) {
                    // The title says YouTube or Netflix, but that's true of browse and search pages too. Only a player
                    // page (its address) seeks; elsewhere the wheel keeps scrolling rows sideways (Ashik, Nov 13).
                    onMediaSite = true
                    // The address: over Accessibility first (no extra permission; Nov 14, after Ashik's Brave never
                    // got its Automation prompt answered), then AppleScript, else the title alone.
                    how = "accessibility"
                    var url = pageURL(app: app, window: window)
                    if url == nil, BrowserTabs.permission(id) == .granted {
                        url = BrowserTabs.frontURL(id)
                        how = "AppleScript"
                    }
                    if let url {
                        found = MediaSites.site(for: url)?.name
                        if found == nil { browse = MediaSites.siteOwning(url)?.name }
                        // Where the player is, for volume over it (Nov 17).
                        if found != nil, url != scannedURL { scan(window, url) }
                    } else {
                        found = site.name   // can't read the address: go by the title, as before
                        how = "title only"
                    }
                } else if let url = pageURL(app: app, window: window) {
                    // Any other page (Crunchyroll, an anime site's player, a video in a blog): seek when the page
                    // has a video player on it (Ashik, Nov 14). Looked for once per address, off the main thread.
                    onOtherPage = true
                    how = "a video on the page"
                    if url != scannedURL { scan(window, url) }
                    if videoOnPage { found = url.host()?.replacingOccurrences(of: "www.", with: "") ?? "Video" }
                }
            }
        }
        // Netflix keeps the title "Netflix" from browsing into a film, so no title change says the page changed.
        // While a video site is in front (and only then), its address is checked every 1.5 s.
        if onMediaSite || onOtherPage {
            if poll == nil {
                poll = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.evaluate() }
                }
            }
        } else {
            poll?.invalidate()
            poll = nil
        }
        trackPlayer(found != nil && volumeEnabled)
        let next = found.map { "play " + $0 } ?? browse.map { "rows " + $0 }
        guard next != state else { return }
        state = next
        source = found ?? browse
        isMedia = found != nil
        isBrowse = found == nil && browse != nil
        browserPID = isBrowse ? pid : nil
        // Never which site: the system log can be read by other apps, and private windows count too.
        let what = found != nil ? "video" : browse != nil ? "video site rows" : "no video"
        log.notice("In front: \(what, privacy: .public) (address by \(how, privacy: .public))")
        onChange?()
    }

    // MARK: A video player on any page

    private var scannedURL: URL?
    private var videoOnPage = false
    private let scanQueue = DispatchQueue(label: "Glyo.VideoScan", qos: .utility)

    /// Looks through the page for a video player, now and again 3 s and 8 s later (players often load late, or
    /// only after a click on "play").
    private func scan(_ window: AXUIElement, _ url: URL) {
        scannedURL = url
        videoOnPage = false
        player = nil
        let box = UncheckedWindow(element: window)
        for delay in [0.0, 3.0, 8.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    // Still the same page, still wanted (no pause since), nothing found yet.
                    guard let self, self.scannedURL == url, !self.videoOnPage else { return }
                    Self.look(in: box, on: self.scanQueue) { [weak self] found, nodes in
                        guard let self, self.scannedURL == url, !self.videoOnPage else { return }
                        self.log.notice("Video scan after \(Int(delay))s: \(found != nil ? "player found" : "no player", privacy: .public) (\(nodes) nodes)")
                        guard let found else { return }
                        self.videoOnPage = true
                        self.player = found
                        self.trackedPlayer = nil   // start tracking the new one
                        self.evaluate()
                    }
                }
            }
        }
    }

    /// Reads the page on `queue`, then answers on the main thread. Outside the main actor on purpose (see `frameReader`).
    nonisolated private static func look(in window: UncheckedWindow, on queue: DispatchQueue,
                                         then done: @escaping @MainActor @Sendable (Player?, Int) -> Void) {
        queue.async {
            let (found, nodes) = hasVideo(in: window.element)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(found, nodes) } }
        }
    }

    private struct UncheckedWindow: @unchecked Sendable { let element: AXUIElement }

    /// The player found on the page, and the page's own area (the player is clipped to it, so a video scrolled
    /// half under the toolbar doesn't turn the toolbar into a volume wheel).
    struct Player: @unchecked Sendable {
        let element: AXUIElement
        let page: AXUIElement?
    }

    // MARK: Volume over the player (Nov 17, Ashik's ask)

    /// Off while Glyo is paused or both video settings are off: then no page or address is read at all.
    var isEnabled = false { didSet { if oldValue != isEnabled { evaluate() } } }
    /// Off when the setting is off. Set by the app delegate.
    var volumeEnabled = true { didSet { if oldValue != volumeEnabled { evaluate() } } }
    /// Called with the player's frame on screen (top-left origin), or nil. Called on a background queue.
    var onPlayerFrame: (@Sendable (CGRect?) -> Void)?
    private var player: Player?
    private var trackedPlayer: AXUIElement?
    private var tracker: DispatchSourceTimer?
    private let trackQueue = DispatchQueue(label: "Glyo.VideoFrame", qos: .userInitiated)

    /// While a video is in front, re-reads where its player is four times a second (the page scrolls, the
    /// video goes full screen), so the wheel knows when the pointer is over it.
    private func trackPlayer(_ active: Bool) {
        guard active, let player else {
            if tracker != nil || trackedPlayer != nil {
                tracker?.cancel()
                tracker = nil
                trackedPlayer = nil
                // On the tracking queue, after any reading still under way: that one would switch the area back on.
                if let report = onPlayerFrame { Self.clear(report, on: trackQueue) }
                log.notice("Volume over the player: off")
            }
            return
        }
        if let trackedPlayer, CFEqual(trackedPlayer, player.element), tracker != nil { return }
        tracker?.cancel()
        trackedPlayer = player.element
        let report = onPlayerFrame
        let timer = DispatchSource.makeTimerSource(queue: trackQueue)
        timer.schedule(deadline: .now(), repeating: 0.25, leeway: .milliseconds(30))
        // Built outside this main-actor method: a closure written here would be main-actor isolated, and running
        // it on the tracking queue trapped (Glyo quit, Nov 18).
        timer.setEventHandler(handler: Self.frameReader(player, report))
        tracker = timer
        timer.resume()
        log.notice("Volume over the player: on")
    }

    nonisolated private static func clear(_ report: @escaping @Sendable (CGRect?) -> Void, on queue: DispatchQueue) {
        queue.async { report(nil) }
    }

    /// Reads where the player is, for the tracking queue (not the main thread).
    nonisolated private static func frameReader(_ player: Player, _ report: (@Sendable (CGRect?) -> Void)?) -> @Sendable () -> Void {
        {
            guard var rect = frame(player.element), rect.width >= 100, rect.height >= 60 else { report?(nil); return }
            if let page = player.page, let area = frame(page) { rect = rect.intersection(area) }
            report?(rect.isNull || rect.width < 100 || rect.height < 60 ? nil : rect)
        }
    }

    nonisolated private static func frame(_ element: AXUIElement) -> CGRect? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, [kAXPositionAttribute, kAXSizeAttribute] as CFArray, [], &values) == .success,
              let list = values as? [Any], list.count == 2 else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        let p = list[0] as CFTypeRef, s = list[1] as CFTypeRef
        guard CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
              AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    /// Player names that mark a video player even where the page doesn't expose the video itself.
    nonisolated private static let playerMarks = ["video-js", "vjs-tech", "jwplayer", "jw-video", "plyr", "art-video", "artplayer",
                                      "shaka-video", "vilos", "html5-video", "video-player", "videoplayer"]

    /// True if the page has a video at least 300 × 150 pt (Chromium and Safari call a <video> "video";
    /// players inside frames from other sites are part of the same tree).
    nonisolated private static func hasVideo(in window: AXUIElement) -> (Player?, Int) {
        let names = [kAXRoleAttribute, kAXRoleDescriptionAttribute, "AXDOMClassList", kAXChildrenAttribute,
                     kAXSizeAttribute] as CFArray
        var queue: [AXUIElement] = [window]
        var index = 0
        var page: AXUIElement?
        while index < queue.count, index < 6000 {
            let node = queue[index]
            index += 1
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(node, names, [], &values) == .success,
                  let list = values as? [Any], list.count == 5 else { continue }
            let role = list[0] as? String ?? ""
            if role == "AXWebArea", page == nil { page = node }
            if role == "AXTabGroup" || role == "AXToolbar" || role == "AXMenuBar" || role == "AXButton" { continue }
            let description = (list[1] as? String ?? "").lowercased()
            let classes = ((list[2] as? [String]) ?? []).joined(separator: " ").lowercased()
            if description == "video" || playerMarks.contains(where: classes.contains) {
                var size = CGSize.zero
                if let raw = list[4] as CFTypeRef?, CFGetTypeID(raw) == AXValueGetTypeID(),
                   AXValueGetValue(raw as! AXValue, .cgSize, &size), size.width >= 300, size.height >= 150 { return (Player(element: node, page: page), index) }
            }
            if let children = list[3] as? [AXUIElement] { queue += children }
        }
        return (nil, index)
    }

    /// Chromium browsers fill in their page's Accessibility tree only once asked; asked once per browser.
    private var manualAccessibility: Set<pid_t> = []

    /// The address of the page in this browser window, read over Accessibility: the web area's AXURL.
    /// Looks from the focused element up first (cheap), then through the window, skipping tabs and toolbars.
    private func pageURL(app: AXUIElement, window: AXUIElement) -> URL? {
        if let pid, !manualAccessibility.contains(pid) {
            manualAccessibility.insert(pid)
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        func role(_ e: AXUIElement) -> String? { Self.attribute(e, kAXRoleAttribute) as? String }
        func url(_ e: AXUIElement) -> URL? {
            switch Self.attribute(e, kAXURLAttribute) {
            case let u as URL: u
            case let s as String: URL(string: s)
            default: nil
            }
        }
        // The outermost web area is the page itself. Once a player inside a frame from another site has focus
        // (Ashik clicked the video, Nov 15), the nearest one is that frame, whose address isn't the page's.
        if let focused = Self.attribute(app, kAXFocusedUIElementAttribute) {
            var node = focused as! AXUIElement
            var outermost: URL?
            for _ in 0..<60 {
                if role(node) == "AXWebArea", let u = url(node), u.host() != nil { outermost = u }
                guard let parent = Self.attribute(node, kAXParentAttribute) else { break }
                node = parent as! AXUIElement
            }
            if let outermost { return outermost }
        }
        var queue: [AXUIElement] = [window]
        var visited = 0
        while !queue.isEmpty, visited < 400 {
            let node = queue.removeFirst()
            visited += 1
            let r = role(node)
            if r == "AXWebArea" {
                if let u = url(node), u.host() != nil { return u }
                continue   // a web area's own contents never hold the page's web area
            }
            if r == "AXTabGroup" || r == "AXToolbar" || r == "AXMenuBar" { continue }
            if let children = Self.attribute(node, kAXChildrenAttribute) as? [AXUIElement] { queue += children }
        }
        return nil
    }

    private static func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
    }

    private static func focusedWindow(_ app: AXUIElement) -> AXUIElement? {
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success, let window else { return nil }
        return (window as! AXUIElement)
    }
}
