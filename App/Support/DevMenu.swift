#if DEBUG
import AppKit
import DeviceKit
import GlyoModel

/// Developer-only: `-GlyoMenu "devices mx,g304 open wait 0.5 shot two click 60 70 shot off close"` opens the menu bar
/// menu with stand-in mice, plays keys and clicks to it, and saves pictures of it. Nothing real is involved: the mice
/// connected to this Mac aren't opened, Glyo stays out of the event path, and the keys and clicks go only to this app's
/// own queue (no permission needed).
///
/// Commands: `devices A,B…` (mx, g304, pad, new, sleep, low, pairA, pairB, none), `open`, `close`, `wait SECONDS`, `key NAME`
/// (down, up, left, right, return, esc), `click X Y` and `hover X Y` (points from the menu's top left), `shot NAME`,
/// `bar NAME` (the menu bar icon), `pause SECONDS`, `state permission|aside|safe|active`, `app NAME`, `update VERSION`, `rival`,
/// `print` (the rows).
@MainActor
enum DevMenu {
    static let script = UserDefaults.standard.string(forKey: "GlyoMenu")
    /// What `AppDelegate.status` says in this mode, when it isn't paused.
    static var pretendStatus: GlyoStatus = .active
    private static let folder = URL(fileURLWithPath: UserDefaults.standard.string(forKey: "GlyoMenuFolder") ?? NSTemporaryDirectory())
    private static var words: [String] = []
    private static weak var app: AppDelegate?
    private static var statusItem: NSStatusItem!
    private static var menuWindow: NSWindow? { NSApp.windows.first { $0.isVisible && String(describing: type(of: $0)).contains("Menu") && $0.frame.height > 60 } }

    static func runIfAsked(_ app: AppDelegate, item: NSStatusItem) {
        guard let script else { return }
        self.app = app
        statusItem = item
        words = script.split(separator: " ").map(String.init)
        next(after: 1)
    }

    private static func say(_ text: String) { print(text); fflush(stdout) }

    /// Timers in the common modes, because an open menu runs its own loop.
    private static func next(after delay: Double) {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated { step() } }
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func step() {
        guard let app, !words.isEmpty else { say("done"); NSApp.terminate(nil); return }
        var delay = 0.12
        let command = words.removeFirst()
        func word() -> String { words.isEmpty ? "" : words.removeFirst() }
        func number() -> Double { Double(word()) ?? 0 }
        switch command {
        case "devices": app.devices.setDemoDevices(demoDevices(word()))
        case "open":
            // Opening blocks until the menu closes, so the next step is scheduled first.
            next(after: 0.6)
            // Menus follow the system's theme, not the app's.
            statusItem.menu?.appearance = NSAppearance(named: UserDefaults.standard.string(forKey: "GlyoAppearance") == "light" ? .aqua : .darkAqua)
            statusItem.button?.performClick(nil)
            return
        case "close": statusItem.menu?.cancelTracking(); delay = 0.3
        case "wait": delay = number()
        case "key": key(word()); delay = 0.25
        case "click": let p = CGPoint(x: number(), y: number()); mouse([.mouseMoved, .leftMouseDown, .leftMouseUp], p); delay = 0.4
        case "hover": let p = CGPoint(x: number(), y: number()); mouse([.mouseMoved], p); delay = 0.3
        case "shot": let name = word(); shoot(menuWindow, name); delay = 0.8
        case "bar": let name = word(); shootIcon(name)
        case "pause":
            app.pause(for: .hour)
            app.shortenPauseForTesting(to: number())
        case "state":
            switch word() {
            case "permission": pretendStatus = .needsPermission
            case "aside": pretendStatus = .unstable
            case "safe": pretendStatus = .paused(.safeMode(.optionKeyHeld))
            default: pretendStatus = .active
            }
            app.refreshMenuForTesting()
        case "app": app.runtime.frontmostApp = "test.app"; app.runtime.frontmostAppName = word(); app.refreshMenuForTesting()
        case "update": Updater.pretend(waiting: word())
        case "rival": app.optionsDetector.pretendRunning(); app.refreshMenuForTesting()
        case "print":
            let rows = (statusItem.menu?.items ?? []).filter { !$0.isHidden }.map { item in
                (item.isSeparatorItem ? "---" : item.title.isEmpty ? "[drawing \(Int(item.view?.frame.height ?? 0))]" : item.title)
                    + (item.isHighlighted ? " <" : "") + (item.submenu.map { " > " + $0.items.map(\.title).joined(separator: " | ") } ?? "")
            }
            say("status \(app.status), off \(app.settings.settings.offMice.sorted()), off now \(app.mouseSwitch.offNow.sorted()), app off \(app.isOffInFrontmostApp), left \(app.timedPause?.longLabel(at: Date()) ?? "-"), bar '\(statusItem.button?.title ?? "")', tip '\(statusItem.button?.toolTip?.replacingOccurrences(of: "\n", with: " / ") ?? "")', window \(menuWindow.map { "\(Int($0.frame.width))x\(Int($0.frame.height)) top \(Int($0.frame.maxY))" } ?? "none")\n  "
                + rows.joined(separator: "\n  "))
        default: say("unknown command \(command)")
        }
        next(after: delay)
    }

    private static func key(_ name: String) {
        let keys: [String: (UInt16, String)] = ["down": (125, "\u{F701}"), "up": (126, "\u{F700}"), "left": (123, "\u{F702}"),
                                                "right": (124, "\u{F703}"), "return": (36, "\r"), "esc": (53, "\u{1B}")]
        guard let (code, text) = keys[name] else { return }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: menuWindow?.windowNumber ?? 0, context: nil, characters: text,
                                            charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) { NSApp.postEvent(event, atStart: false) }
        }
    }

    private static func mouse(_ types: [NSEvent.EventType], _ point: CGPoint) {
        guard let window = menuWindow else { say("no menu window"); return }
        for type in types {
            if let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: point.x, y: window.frame.height - point.y), modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                              eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(event, atStart: false) }
        }
    }

    /// macOS's own capture tool. Started from a shell that may record the screen.
    private static func shoot(_ window: NSWindow?, _ name: String) {
        guard let window, window.windowNumber > 0 else { say("no window for \(name)"); return }
        if DevWindow.isLocked {
            let isLight = UserDefaults.standard.string(forKey: "GlyoAppearance") == "light"
            DevWindow.draw(window, ground: NSColor(white: isLight ? 1 : 0.12, alpha: 1), to: folder.appendingPathComponent(name + ".png"))
            return
        }
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // By place, not by window: macOS gives an empty picture for a menu's own window. The menu and a small edge.
        // Nothing waits for it, because a menu isn't drawn while its app is busy.
        let f = window.frame, top = (NSScreen.screens.first?.frame.maxY ?? 0) - f.maxY
        tool.arguments = ["-x", "-R\(Int(f.minX) - 16),\(max(0, Int(top) - 4)),\(Int(f.width) + 32),\(Int(f.height) + 20)",
                          folder.appendingPathComponent(name + ".png").path]
        do { try tool.run() } catch { say("no picture for \(name)") }
    }

    /// The menu bar icon as macOS gets it: drawn on its own, because its window belongs to the system.
    private static func shootIcon(_ name: String) {
        guard let button = statusItem.button, let rep = button.bitmapImageRepForCachingDisplay(in: button.bounds) else { return }
        button.cacheDisplay(in: button.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
    }

    private static func demoDevices(_ names: String) -> [(PointingDevice, LogitechDeviceState?)] {
        func device(_ id: String, _ name: String, _ connection: ConnectionKind, _ kind: PointingDevice.Identification = .known(entryID: "demo", reason: .productID),
                    battery: Int? = nil, online: Bool = true, senders: [UInt64]? = nil, charge: LogitechDeviceState.Battery? = nil) -> (PointingDevice, LogitechDeviceState?) {
            var state: LogitechDeviceState?
            if let charge { state = LogitechDeviceState(); state?.battery = charge }
            return (DeviceMonitor.demoDevice(id: id, name: name, connection: connection, identification: kind, battery: battery, online: online,
                                             senderIDs: senders ?? [UInt64(abs(id.utf8.reduce(1) { $0 * 31 % 99_991 + Int($1) }))]), state)
        }
        return names.split(separator: ",").compactMap {
            switch $0 {
            case "mx": device("mx", "MX Master 3S", .bluetooth, charge: .init(percent: 50, level: nil, charging: false))
            case "g304": device("g304", "G304", .lightspeed, charge: .init(percent: 75, level: nil, charging: false))
            case "low": device("g304", "G304", .lightspeed, charge: .init(percent: 12, level: nil, charging: false))
            case "charging": device("mx", "MX Master 3S", .bluetooth, charge: .init(percent: 62, level: nil, charging: true))
            case "word": device("m185", "M185", .unifying, charge: .init(percent: nil, level: "Good", charging: false))
            case "pad": device("pad", "Magic Trackpad", .bluetooth, .appleUntouched, battery: 75)
            case "new": device("new", "USB Optical Mouse", .usb, .needsSetup)
            case "sleep": device("g304", "G304", .lightspeed, online: false)
            case "pairA": device("a", "G304", .lightspeed, senders: [7], charge: .init(percent: 80, level: nil, charging: false))
            case "pairB": device("b", "G305", .lightspeed, senders: [7], charge: .init(percent: 60, level: nil, charging: false))
            case "long": device("long", "A Mouse With A Really Long Name That Someone Typed", .bluetooth, battery: 100)
            default: nil
            }
        }
    }
}
#endif
