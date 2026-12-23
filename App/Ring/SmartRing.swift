import AppKit
import ApplicationServices
import GlyoModel

/// Fills the action ring's smart groups when it opens (M6): what's under the pointer, windows, the clipboard,
/// running apps and what's playing. Reads only what's needed, at the moment the ring opens, and keeps nothing.
@MainActor
final class SmartRing {
    let clipboard = ClipboardHistory()
    /// Runs a saved action (keyboard shortcuts, Look Up...) through the normal action performer.
    var perform: ((GlyoAction) -> Void)?

    /// What was under the pointer just before the ring appeared. Looking later would find the ring itself.
    private var capturedHit: AXUIElement?

    /// Looks under the pointer. The ring calls this before it shows, and smart groups use the result.
    func capture(at point: NSPoint) {
        let cg = Self.cgPoint(point)
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.15)
        var hit: AXUIElement?
        capturedHit = AXUIElementCopyElementAtPosition(system, Float(cg.x), Float(cg.y), &hit) == .success ? hit : nil
        if let element = capturedHit {
            AXUIElementSetMessagingTimeout(element, 0.15)
            var pid: pid_t = 0
            // Never our own windows (the settings window, say): treat that as nothing under the pointer.
            if AXUIElementGetPid(element, &pid) == .success, pid == getpid() { capturedHit = nil }
        }
    }

    // MARK: Building the ring

    /// A smart group's bubbles for this moment, opened from a ring that appeared at `point`.
    func items(for group: SmartGroup, at point: NSPoint) -> [RingItem?] {
        let items: [RingItem?] = switch group {
        case .underPointer: contextItems(readContext())
        case .windows: windowItems()
        case .clipboard: clipboardItems()
        case .apps: appItems()
        case .nowPlaying: nowPlayingItems()
        }
        return items.isEmpty ? [placeholder(group)] : items
    }

    nonisolated static func symbol(_ group: SmartGroup) -> String {
        switch group {
        case .underPointer: "sparkles"
        case .windows: "macwindow.on.rectangle"
        case .clipboard: "list.clipboard"
        case .apps: "square.grid.2x2"
        case .nowPlaying: "music.note"
        }
    }

    private func placeholder(_ group: SmartGroup) -> RingItem {
        let text = switch group {
        case .underPointer: "Select text or point at a link"
        case .windows: "No window here"
        case .clipboard: "Copy something first"
        case .apps: "No other apps open"
        case .nowPlaying: "Nothing playing"
        }
        return RingItem(title: text, icon: .symbol("info.circle"), tint: .more, kind: .run {})
    }

    // MARK: Under the pointer

    struct Context {
        var selectedText: String?
        var link: URL?
    }

    /// The link under the pointer, and selected text only when the pointer is over the text that holds it
    /// (a selection somewhere else in the app shouldn't take over the ring). Uses the Accessibility API Glyo
    /// already has permission for, with short timeouts so a slow app never holds the ring up.
    func readContext() -> Context {
        var context = Context()
        guard let hit = capturedHit else { return context }
        // The element under the pointer and a few of its parents.
        var chain: [AXUIElement] = []
        var element = hit
        for _ in 0..<6 {
            chain.append(element)
            guard let parent = Self.value(element, kAXParentAttribute).map({ $0 as! AXUIElement }) else { break }
            element = parent
        }
        for e in chain where Self.string(e, kAXRoleAttribute) == "AXLink" {
            if let url = Self.value(e, kAXURLAttribute).flatMap({ $0 as? URL }) { context.link = url }
            break
        }
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.15)
            if let focused = Self.value(app, kAXFocusedUIElementAttribute).map({ $0 as! AXUIElement }),
               chain.contains(where: { CFEqual($0, focused) }),
               let text = Self.string(focused, kAXSelectedTextAttribute),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                context.selectedText = text
            }
        }
        return context
    }

    func contextItems(_ context: Context) -> [RingItem?] {
        var items: [RingItem?] = []
        if let text = context.selectedText {
            let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let short = query.count > 24 ? String(query.prefix(23)) + "…" : query
            items.append(RingItem.from(.system(.copy)))
            items.append(run("Search “\(short)”", "magnifyingglass", .web) { Self.open("https://www.google.com/search?q=", query) })
            items.append(run("Translate", "translate", .web) { Self.open("https://translate.google.com/?sl=auto&op=translate&text=", query) })
            items.append(RingItem.from(.system(.lookUp)))
            if let url = URL(string: query), url.scheme?.hasPrefix("http") == true {
                items.append(run("Open Link", "safari", .web) { NSWorkspace.shared.open(url) })
            }
        }
        if let link = context.link, items.count < ActionRingConfig.slotRange.upperBound {
            let host = link.host() ?? "link"
            items.append(run("Open \(host)", "safari", .web) { NSWorkspace.shared.open(link) })
            items.append(run("Copy Link", "link", .clipboard) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link.absoluteString, forType: .string)
            })
        }
        return Array(items.prefix(ActionRingConfig.slotRange.upperBound))
    }

    // MARK: Windows

    func windowItems() -> [RingItem?] {
        guard let window = window() else { return [] }
        func tile(_ title: String, _ symbol: String, _ frame: @escaping (NSRect) -> NSRect) -> RingItem {
            run(title, symbol, .window) { Self.move(window, to: frame) }
        }
        return [
            tile("Left Half", "rectangle.lefthalf.inset.filled", { NSRect(x: $0.minX, y: $0.minY, width: $0.width / 2, height: $0.height) }),
            tile("Top Half", "rectangle.tophalf.inset.filled", { NSRect(x: $0.minX, y: $0.midY, width: $0.width, height: $0.height / 2) }),
            tile("Right Half", "rectangle.righthalf.inset.filled", { NSRect(x: $0.midX, y: $0.minY, width: $0.width / 2, height: $0.height) }),
            tile("Bottom Half", "rectangle.bottomhalf.inset.filled", { NSRect(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height / 2) }),
            tile("Maximize", "arrow.up.left.and.arrow.down.right", { $0 }),
            tile("Center", "rectangle.center.inset.filled", { $0.insetBy(dx: $0.width * 0.15, dy: $0.height * 0.1) }),
            run("Next Display", "display.2", .window) { Self.moveToNextDisplay(window) },
            run("Minimize", "minus.rectangle", .window) { AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) },
        ]
    }

    /// The window under the pointer, or the frontmost app's focused window.
    private func window() -> AXUIElement? {
        if let hit = capturedHit {
            if Self.string(hit, kAXRoleAttribute) == (kAXWindowRole as String) { return hit }
            if let w = Self.value(hit, kAXWindowAttribute).map({ $0 as! AXUIElement }) { return w }
        }
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        return Self.value(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute).map { $0 as! AXUIElement }
    }

    /// Moves and resizes a window to a rect given in Cocoa screen coordinates (inside that screen's visible area).
    private static func move(_ window: AXUIElement, to frame: (NSRect) -> NSRect) {
        guard let screen = screen(of: window) else { return }
        set(window, frame: frame(screen.visibleFrame))
    }

    private static func moveToNextDisplay(_ window: AXUIElement) {
        let screens = NSScreen.screens
        guard screens.count > 1, let current = screen(of: window), let i = screens.firstIndex(of: current),
              let size = size(of: window) else { return }
        let next = screens[(i + 1) % screens.count].visibleFrame
        let w = min(size.width, next.width), h = min(size.height, next.height)
        set(window, frame: NSRect(x: next.midX - w / 2, y: next.midY - h / 2, width: w, height: h))
    }

    private static func set(_ window: AXUIElement, frame: NSRect) {
        guard let primary = NSScreen.screens.first else { return }
        var origin = CGPoint(x: frame.minX, y: primary.frame.maxY - frame.maxY)
        var size = CGSize(width: frame.width, height: frame.height)
        // Position, size, then position again: some apps clamp the size against the old position.
        if let p = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p) }
        if let s = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s) }
        if let p = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p) }
    }

    private static func screen(of window: AXUIElement) -> NSScreen? {
        guard let primary = NSScreen.screens.first, let pos = position(of: window), let size = size(of: window) else { return NSScreen.main }
        let center = NSPoint(x: pos.x + size.width / 2, y: primary.frame.maxY - (pos.y + size.height / 2))
        return NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? NSScreen.main
    }

    private static func position(of window: AXUIElement) -> CGPoint? {
        guard let v = value(window, kAXPositionAttribute) else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v as! AXValue, .cgPoint, &p) ? p : nil
    }

    private static func size(of window: AXUIElement) -> CGSize? {
        guard let v = value(window, kAXSizeAttribute) else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v as! AXValue, .cgSize, &s) ? s : nil
    }

    // MARK: Clipboard

    func clipboardItems() -> [RingItem?] {
        clipboard.entries.map { entry in
            RingItem(title: entry.preview, icon: .symbol(entry.isLink ? "link" : "doc.text"), tint: .clipboard,
                     kind: .run { [weak self] in
                         self?.clipboard.restore(entry)
                         // Paste it where you were.
                         self?.perform?(.keyboardShortcut(KeyShortcut(keyCode: 0x09, modifiers: 1 << 20, keyLabel: "V")))
                     })
        }
    }

    // MARK: Apps

    func appItems() -> [RingItem?] {
        let me = Bundle.main.bundleIdentifier
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != me && $0.processIdentifier != front }
            .prefix(ActionRingConfig.slotRange.upperBound)
            .map { app in
                RingItem(title: app.localizedName ?? "App", icon: app.icon.map { .image($0) } ?? .symbol("app.fill"), tint: .app,
                         kind: .run { app.activate() })
            }
    }

    // MARK: One app's fan

    /// What resting on an app bubble fans out: that app's open windows (up to 4) and its "New window" style
    /// commands from the File menu (New Window, New Private Window, New Tab...). Read over Accessibility when the
    /// fan opens. An app that isn't running offers just "Open".
    func appFanItems(path: String) -> [RingItem] {
        let target = URL(fileURLWithPath: path).standardizedFileURL.path
        let name = RingItem.appName(path)
        // Safari's own path isn't the one in Applications (that's a link), so its bundle ID counts too.
        let id = Bundle(path: target)?.bundleIdentifier
        guard let app = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleURL?.standardizedFileURL.path == target || (id != nil && $0.bundleIdentifier == id && target == "/Applications/Safari.app")
        }) else {
            return [RingItem(title: "Open \(name)", icon: .symbol("arrow.up.forward.app.fill"), tint: .app, kind: .action(.openApp(path: path)))]
        }
        let bundleID = app.bundleIdentifier ?? ""
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.2)
        var items: [RingItem] = []

        // A browser's video tabs first (YouTube, Netflix…), so what's playing is one move away.
        var mediaTitles = Set<String>()
        var askForTabs = false
        if BrowserTabs.supports(bundleID) {
            switch BrowserTabs.permission(bundleID) {
            case .granted:
                for tab in Self.mediaTabs(bundleID).prefix(2) {
                    let site = MediaSites.site(for: tab.url)?.name ?? "Video"
                    mediaTitles.insert(tab.title)
                    var item = run(Self.short("\(site) · \(Self.trimSite(tab.title))"), "play.rectangle.fill", .media) {
                        BrowserTabs.show(tab, in: bundleID)
                    }
                    item.subtitle = tab.title
                    items.append(item)
                }
            case .notAsked:
                askForTabs = true
            case .denied:
                break
            }
        }

        // Open windows, the one you used last first. A window already shown as a video tab isn't repeated.
        let windows = (Self.value(ax, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        var windowCount = 0
        for window in windows where windowCount < (items.isEmpty ? 3 : 2) {
            guard Self.string(window, kAXSubroleAttribute) == (kAXStandardWindowSubrole as String),
                  let title = Self.string(window, kAXTitleAttribute)?.trimmingCharacters(in: .whitespaces), !title.isEmpty,
                  !mediaTitles.contains(where: { title.hasPrefix($0) }) else { continue }
            let minimized = (Self.value(window, kAXMinimizedAttribute) as? Bool) == true
            items.append(run(Self.short(title), minimized ? "minus.rectangle" : "macwindow", .window) { Self.bringForward(window, of: app) })
            windowCount += 1
        }

        // Figma: the files you had open most recently.
        if bundleID == FigmaRecents.bundleID {
            for file in FigmaRecents.recent() {
                let symbol = file.kind == "whiteboard" ? "rectangle.on.rectangle.angled" : file.kind == "slides" ? "rectangle.split.3x1" : "doc.richtext"
                items.append(run(Self.short(file.title), symbol, .web) { FigmaRecents.open(file) })
            }
        }

        // "New…" commands (New Window, New Private Window, New design file…) and "Reopen Closed Tab".
        for (title, item) in Self.menuCommands(ax) {
            let lower = title.lowercased()
            let symbol = lower.hasPrefix("reopen") ? "arrow.uturn.backward.square"
                : lower.contains("private") || lower.contains("incognito") ? "eyeglasses"
                : lower.contains("tab") ? "plus.square.on.square"
                : lower.contains("window") ? "plus.rectangle.on.rectangle" : "doc.badge.plus"
            items.append(run(title, symbol, .system) {
                app.activate()
                AXUIElementPerformAction(item, kAXPressAction as CFString)
            })
        }

        if askForTabs {
            items.append(run("Show \(name) tabs", "play.rectangle.on.rectangle", .more) {
                BrowserTabs.requestPermission(bundleID) { _ in }
            })
        }
        if items.isEmpty {
            items.append(run("Switch to \(name)", "arrow.up.forward.app.fill", .app) { app.unhide(); app.activate() })
        }
        return Array(items.prefix(ActionRingConfig.slotRange.upperBound))
    }

    /// A browser's tabs on video and music sites, the tab in front of its window first.
    private static func mediaTabs(_ bundleID: String) -> [BrowserTabs.Tab] {
        let tabs = (BrowserTabs.tabs(bundleID) ?? []).filter { MediaSites.site(for: $0.url) != nil }
        return tabs.filter(\.isActive) + tabs.filter { !$0.isActive }
    }

    /// "Song name - YouTube" → "Song name".
    private static func trimSite(_ title: String) -> String {
        var t = title
        for mark in [" - YouTube", " | Netflix", " - Twitch", " on Vimeo"] where t.hasSuffix(mark) { t.removeLast(mark.count) }
        if t.hasPrefix("("), let close = t.firstIndex(of: ")") { t = String(t[t.index(after: close)...]).trimmingCharacters(in: .whitespaces) }
        return t
    }

    private static func short(_ text: String) -> String {
        text.count > 30 ? String(text.prefix(29)) + "…" : text
    }

    /// Raises one window and brings its app forward (un-minimizing it if needed).
    private static func bringForward(_ window: AXUIElement, of app: NSRunningApplication) {
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        app.unhide()
        app.activate()
    }

    /// Enabled menu items that open something new or bring back what was closed, in menu order: up to three
    /// "New…" items from the File menu (New Tab, New Window, New Private Window, New design file…) and one
    /// "Reopen…" item from File or History (Reopen Closed Tab, Reopen Last Closed Window).
    private static func menuCommands(_ app: AXUIElement) -> [(String, AXUIElement)] {
        guard let bar = value(app, kAXMenuBarAttribute).map({ $0 as! AXUIElement }) else { return [] }
        let menus = (value(bar, kAXChildrenAttribute) as? [AXUIElement]) ?? []
        func entries(_ menu: AXUIElement?) -> [(String, AXUIElement)] {
            guard let menu, let list = (value(menu, kAXChildrenAttribute) as? [AXUIElement])?.first else { return [] }
            return ((value(list, kAXChildrenAttribute) as? [AXUIElement]) ?? []).compactMap { entry in
                guard let title = string(entry, kAXTitleAttribute), !title.isEmpty,
                      (value(entry, kAXEnabledAttribute) as? Bool) != false,
                      // A submenu (Open Recent ▸) can't be pressed.
                      (value(entry, kAXChildrenAttribute) as? [AXUIElement])?.isEmpty != false else { return nil }
                return (title, entry)
            }
        }
        // The File menu: by name, or the one after the app's own menu.
        let file = entries(menus.first(where: { string($0, kAXTitleAttribute) == "File" }) ?? (menus.count > 2 ? menus[2] : nil))
        let history = entries(menus.first(where: { string($0, kAXTitleAttribute) == "History" }))
        let new = file.filter { $0.0.hasPrefix("New ") }.prefix(3)
        let reopen = (file + history).first { $0.0.hasPrefix("Reopen") }
        return Array(new) + (reopen.map { [$0] } ?? [])
    }

    // MARK: Now playing

    func nowPlayingItems() -> [RingItem?] {
        let track = Self.nowPlaying()
        let title = track.map { "\($0.name) · \($0.artist)" }
        return [
            RingItem(title: "Previous", icon: .symbol("backward.fill"), tint: .media, kind: .action(.media(.previous))),
            RingItem(title: title ?? "Play / Pause", icon: .symbol("playpause.fill"), tint: .media, kind: .action(.media(.playPause))),
            RingItem(title: "Next", icon: .symbol("forward.fill"), tint: .media, kind: .action(.media(.next))),
            RingItem(title: "Volume Up", icon: .symbol("speaker.wave.3.fill"), tint: .media, kind: .action(.media(.volumeUp))),
            RingItem(title: "Mute", icon: .symbol("speaker.slash.fill"), tint: .media, kind: .action(.media(.mute))),
            RingItem(title: "Volume Down", icon: .symbol("speaker.wave.1.fill"), tint: .media, kind: .action(.media(.volumeDown))),
        ]
    }

    /// The track playing in Music or Spotify, asked over AppleScript (only if one of them is running, so it never
    /// launches them). macOS asks once for permission, off the main thread, so the ring keeps working meanwhile; the
    /// title shows from the next time on.
    static func nowPlaying() -> (name: String, artist: String)? {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        for bundle in ["com.spotify.client", "com.apple.Music"] where running.contains(bundle) {
            switch BrowserTabs.permission(bundle) {
            case .granted: break
            case .notAsked: BrowserTabs.requestPermission(bundle) { _ in }; continue
            case .denied: continue
            }
            let source = """
            with timeout of 1 second
                tell application id "\(bundle)"
                    if player state is playing then return (name of current track) & "\\n" & (artist of current track)
                end tell
            end timeout
            """
            var error: NSDictionary?
            if let out = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue {
                let parts = out.split(separator: "\n", maxSplits: 1).map(String.init)
                if parts.count == 2 { return (parts[0], parts[1]) }
            }
        }
        return nil
    }

    // MARK: Helpers

    private func run(_ title: String, _ symbol: String, _ tint: RingTint, _ work: @escaping @MainActor () -> Void) -> RingItem {
        RingItem(title: title, icon: .symbol(symbol), tint: tint, kind: .run(work))
    }

    private static func open(_ base: String, _ text: String) {
        let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?"))) ?? ""
        if let url = URL(string: base + encoded) { NSWorkspace.shared.open(url) }
    }

    static func cgPoint(_ p: NSPoint) -> CGPoint {
        CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y)
    }

    static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &v) == .success ? v : nil
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        value(element, attribute) as? String
    }
}
