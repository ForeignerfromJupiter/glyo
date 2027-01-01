#if DEBUG
import ActionEngine
import AppKit
import DeviceDatabase
import DeviceKit
import GlyoModel
import HIDPP
import SwiftUI
import WindowLogic

/// Developer-only: `-GlyoNewWindow YES` opens the main window at launch (`docs/plans/new-window.md`), and
/// `-GlyoWindowScript "mouse mx settings drawn wait 1 shot home click 800 142 wait 1 shot wheel"` plays clicks and keys to it and
/// saves pictures. With a script nothing real is involved: the mice connected to this Mac aren't opened, Glyo stays out of
/// the event path, and everything goes to this app's own queue. `-GlyoCalm YES` is the look with Reduce Motion,
/// `-GlyoStrong YES` with Increase Contrast.
///
/// A script that starts with `real` shows the mice connected to this Mac instead. It only runs in safe mode, so nothing is
/// written to them.
///
/// Commands: `open` (behind every other window), `close`, `front` (needed for `measure`), `mouse A,B…` (mx, stuck, g304, basic, travel, everyday, vertical, trackball, ambidextrous, mmo, low, none), `settings plain|drawn`,
/// `state active|paused|permission`, `browser unasked|denied`, `click X Y`, `hover X Y`, `drag X Y X2 Y2` (points from the window's top left), `key NAME`,
/// `go PART`, `rest next|previous|up|down|left|right|off`, `press N` (a button on the mouse), `search TEXT`, `flick`, `quick N` (N parts in a row, without waiting), `wait SECONDS`, `shot NAME`,
/// `way settings|again|permission|setup ID`, `typed SECONDS` (lets the window open by itself), `use` (prints what it's doing), `film NAME COUNT` (pictures one after the other), `measure NAME` … `measured` (frame times), `tree NAME` (what VoiceOver reads), `print`, and the pointer's looks (`DevLooks`).
@MainActor
enum DevWindow {
    static let isAsked = UserDefaults.standard.bool(forKey: "GlyoNewWindow") || script != nil
    static let script = UserDefaults.standard.string(forKey: "GlyoWindowScript")
    /// Set by `typed`: the window may open by itself in this script, and this is how long ago the last key was.
    private(set) static var typed: Double?
    static let isReal = script?.hasPrefix("real") == true
    private static let folder = URL(fileURLWithPath: UserDefaults.standard.string(forKey: "GlyoWindowFolder") ?? NSTemporaryDirectory())
    private static var words: [String] = []
    private static weak var app: AppDelegate?
    private static var controller: WindowController?
    private static var window: NSWindow? { controller?.window }
    private static var frames: [(time: CFTimeInterval, work: CFTimeInterval)] = []
    private static var measuring = ""

    static func run(_ app: AppDelegate, controller: WindowController) {
        self.app = app
        self.controller = controller
        // The pointer of whoever works on this Mac isn't over a window that's behind theirs.
        if script != nil { controller.model.takesPresses = { true } }
        guard let script else { controller.show(); return }
        if isReal, !app.isInSafeMode { say("real mice only in safe mode"); NSApp.terminate(nil); return }
        if !isReal { app.resume() }   // a script never starts the event path, so "paused by safe mode" would only hide what's being tried
        words = script.split(separator: " ").map(String.init)
        next(after: 0.5)
    }

    private static func say(_ text: String) { print(text); fflush(stdout) }

    private static func next(after delay: Double) {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated { step() } }
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func step() {
        guard let app, let controller, !words.isEmpty else { say("done"); NSApp.terminate(nil); return }
        var delay = 0.05
        let command = words.removeFirst()
        func word() -> String { words.isEmpty ? "" : words.removeFirst() }
        func number() -> Double { Double(word()) ?? 0 }
        func point() -> CGPoint { let x = number(); return CGPoint(x: x, y: number()) }
        switch command {
        case "mouse" where !isReal: app.devices.setDemoDevices(mice(word(), database: app.devices.database))
        case "settings": app.settings.settings = word() == "drawn" ? drawn(app.settings.settings) : GlyoSettings()
        // The first mouse gets settings of its own, as with "Only the MX Master 3S".
        case "own":
            let model = controller.model, id = model.device?.id ?? ""
            var own = Profile(name: model.mouseName, match: .device(id))
            own.overrides.scrolling = .init(preset: .fast)
            own.overrides.setBinding(ButtonBinding(button: 3, click: .system(.copy)), for: 3)
            app.settings.settings.profiles.append(own)
        case "rename": if let id = controller.model.device?.id { app.settings.updateDevice(id) { $0.nickname = word().replacingOccurrences(of: "_", with: " ") } }
        case "real": break
        case "state" where !isReal:
            switch word() {
            case "paused": app.pause(for: .untilResumed)
            case "hour": app.pause(for: .hour)
            case "emergency": app.toggleEmergencyOff()
            case "permission": app.resume(); DevMenu.pretendStatus = .needsPermission; app.reconcile()
            case "aside": app.resume(); DevMenu.pretendStatus = .unstable; app.reconcile()
            case "safe": app.resume(); DevMenu.pretendStatus = .paused(.safeMode(.optionKeyHeld)); app.reconcile()
            case "other": controller.model.runtime.logiOptionsRunning = true
            case "off": app.settings.settings.offMice = [controller.model.device?.id ?? ""]
            default: DevMenu.pretendStatus = .active; app.resume()
            }
        case "browser": BrowserPermissions.pretend = word() == "denied" ? .denied : .notAsked
        case "open": controller.showBehind(); delay = 0.8
        // `typed SECONDS`: how long ago somebody typed, and from here on the window may open by itself.
        case "typed": typed = number(); app.openByItself()
        case "use": say("window \(controller.use), in front \(controller.isInFront), key \(window?.isKeyWindow == true), page \(controller.model.page), mouse \(controller.model.mouseName)")
        // What every way in does: `way settings`, `way permission`, `way setup ID`, `way again` (Glyo opened a second time).
        case "way":
            switch word() {
            case "settings": app.openWindow()
            case "again": _ = app.applicationShouldHandleReopen(NSApp, hasVisibleWindows: controller.isOpen)
            case "permission": app.showPermissions()
            case "setup": app.showSetup(deviceID: word())
            default: say("no such way")
            }
            delay = 0.5
        case "minimise": window?.miniaturize(nil); delay = 0.8
        case "close" where OldWindows.isAsked: NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.closable) }.forEach { $0.close() }; delay = 0.3
        case "close": window?.performClose(nil); window?.close(); delay = 0.3
        case "front": controller.show(); delay = 0.8
        case "click": click([.mouseMoved, .leftMouseDown, .leftMouseUp], at: point())
        case "hover": click([.mouseMoved], at: point()); delay = 0.2
        case "screen":
            // "screen 1024x553": a smaller display than the real one. "screen real" is back to it.
            let size = word().split(separator: "x").compactMap { Double($0) }
            controller.standInScreen = size.count == 2 ? CGSize(width: size[0], height: size[1]) : nil
            say("window \(window?.frame.size ?? .zero), stands at \(window?.frame.origin ?? .zero)")
        case "wheel": wheel(at: point(), by: number())
        case "slide":
            // A window narrower than what's in it, moved sideways.
            guard let content = window?.contentView, let area = firstWide(in: content) else { say("nothing is wider than the window"); break }
            area.contentView.scroll(to: NSPoint(x: number(), y: 0))
            area.reflectScrolledClipView(area.contentView)
            say("slid to \(area.contentView.bounds.minX)")
        // As if the display it was on had been unplugged.
        case "lost": window?.setFrameOrigin(NSPoint(x: 9000, y: 9000))
        case "where": say("window at \(window?.frame ?? .zero), on a display: \(window?.screen != nil)")
        case "drag":
            let from = point(), to = point()
            click([.mouseMoved, .leftMouseDown], at: from)
            for i in 1...12 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.03) {
                    click([.leftMouseDragged], at: CGPoint(x: from.x + (to.x - from.x) * Double(i) / 12, y: from.y + (to.y - from.y) * Double(i) / 12))
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { click([.leftMouseUp], at: to) }
            delay = 0.6
        case "key": key(word())
        case "place":
            let name = word()
            controller.model.pick(controller.model.places.first { $0.name == name }.map { .profile($0.id) } ?? .every)
        case "only": if let d = controller.model.device { controller.model.pick(.mouse(d.id, name: app.settings.displayName(d))) }
        case "places": app.settings.settings.profiles = places(Int(number()))
        case "popup":
            let all: [String: WindowModel.Popup] = ["add": .addPlace, "more": .morePlaces, "mice": .whichMice, "dots": .placeMenu, "forget": .forget, "mouse": .mouse, "putback": .putBack, "gear": .glyo, "moremice": .moreMice, "licenses": .licenses, "away": .awayMice]
            if let popup = all[word()] { controller.model.toggle(popup) }
        case "type":
            // Into the field of this window that has the cursor, in place of what's there.
            let text = word().replacingOccurrences(of: "_", with: " ")
            if let field = window?.firstResponder as? NSTextView { field.selectAll(nil); field.insertText(text, replacementRange: field.selectedRange()) } else { say("no field to type in") }
        // Return in a field. A posted key only gets there while the window is in front.
        case "enter": if let field = window?.firstResponder as? NSTextView { field.insertNewline(nil) } else { say("no field to press Return in") }
        case "ring": controller.model.showRing()
        case "find":
            if controller.model.page != .search { controller.model.toggleSearch() }
            controller.model.asked = word().replacingOccurrences(of: "_", with: " ")
        case "check": controller.model.showCheck()
        case "updates": Updater.pretendToRun()
        case "load": controller.model.load(URL(fileURLWithPath: word()))
        case "setup": controller.model.startSetup()
        case "offer": controller.model.offerSetup()
        case "show":
            let pages: [String: WindowModel.Page] = ["numbers": .numbers, "record": .record, "shapes": .shapes, "try": .tryPage, "more": .wheelMore, "looks": .looks]
            if let page = pages[word()] { controller.model.show(page) }
        case "turn": controller.model.turned(word() == "right" ? .right : .down, steps: Int(number()))
        // The app in front, as if you had gone there.
        case "app" where !isReal: app.pretendFront(word())
        case "maker": if let m = controller.model.device { controller.model.drag(MouseMaker.change(to: word().replacingOccurrences(of: "_", with: " "), of: m.id, m.entry, in: app.settings.settings), of: .mouseMaker(m.id)) }
        case "finish": controller.model.finishSetup()
        case "guess": controller.model.setup?.pretendGuess(word())
        case "learn": controller.model.setup?.pretend(Int(words.first ?? "").map { _ in .button(Int(number())) } ?? (word() == "sideways" ? .wheelHorizontal : .wheelVertical))
        case "bubble": controller.model.toggle(.bubble(Int(number())))
        case "press": controller.model.pressed(Int(number()))
        case "search": controller.model.search = word().replacingOccurrences(of: "_", with: " ")
        case "keepb": controller.model.tryOut(.compare); controller.model.feel(.b); controller.model.keepTrial()
        case "undo": controller.model.undo()
        case "job":
            // The list of jobs for the press of a button, and one of two picked from it: "job 3 copy".
            let place = JobPlace.press(Int(number())), action: GlyoAction = word() == "copy" ? .system(.copy) : .system(.paste)
            controller.model.show(.pick(place, nil))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { controller.model.choose(action, at: place) }
            delay = 0.5
        // What the menu, the window and the tap go by.
        case "who": say("off \(app.mouseSwitch.offNow.sorted()), lent \(app.settings.lentMice.sorted()), saved off \(app.settings.settings.offMice.sorted()), note \(controller.model.note ?? "-")")
        case "toggle": app.toggleMouse(word())
        case "feel": if let feel = ScrollPreset(rawValue: word()) { controller.model.make(controller.model.words.choosing(feel: feel)) }
        case "flick": controller.model.addForTesting(flick())
        case "quick": for _ in 0..<Int(number()) { controller.model.next() }
        case "go": MousePart.Kind(rawValue: word()).map { controller.model.go(to: $0) }
        case "point": controller.model.restingPart = MousePart.Kind(rawValue: word())
        case "rest":
            let on = word()
            controller.model.restingWay = ["next": 1, "previous": -1][on]
            controller.model.restingMove = MoveDirection(rawValue: on)
        case "ringshot":
            // The ring that opens on the screen, off the screen: its name, the bubble you're on, its fan (53: five in it, on the fourth; -1: none), and where
            // on the screen ("middle", "bottomright").
            ringShot(word(), on: Int(number()), fan: Int(number()), spot: word())
            delay = 1.2
        // Every size and number of bubbles at once, on one with a long name, a middling one or a group: `ringsheet NAME long 1`.
        // `-GlyoRingText 20` makes the name bigger.
        case "ringsheet": ringSheet(word(), word()); delay = 1.2
        // The page's picture, with the pointer on that bubble.
        case "ringpoint": pointedBubble = Int(number())
        case "ringlive":
            // The one that's open right now, by "Try It".
            let name = word()
            if let panel = NSApp.windows.first(where: { $0.level == .ring && $0.isVisible }) {
                draw(panel, ground: NSColor(srgbRed: 0.55, green: 0.66, blue: 0.72, alpha: 1), to: folder.appendingPathComponent(name + ".png"))
            } else { say("no ring is open") }
        // What VoiceOver would read: `tree NAME` writes every element to NAME.txt and prints the ones without a name.
        case "tree": DevTree.write(window, to: folder.appendingPathComponent(word() + ".txt"), say)
        case "wait": delay = number()
        case "shot": shoot(word()); delay = 0.5
        case "film":
            let name = word()
            for i in 0..<Int(number()) { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.04) { shoot("\(name)-\(i)") } }
            delay = 0
        case "measure":
            measuring = word()
            frames = []
            stage(window?.contentView)?.onFrame = { time, work in frames.append((time, work)) }
        case "measured": report()
        case "print":
            let m = controller.model
            say("memory \(Int(PerformanceSampler.memoryMB())) MB, window \(controller.isOpen ? "open" : "closed")")
            say("target \(m.target) trial \(m.trial?.result ?? "-") feeling \(m.store.trial.curve.map(\.rawValue) ?? "-")")
            say("open \(m.open.map(\.rawValue) ?? "-") page \(m.page) list \(m.openWord.map(\.rawValue) ?? "-") change '\(m.visibleChange?.text ?? "")' note '\(m.note ?? "")' parts \(m.geometry?.parts.map(\.name).joined(separator: ", ") ?? "-") scrolling \(m.store.settings.scrolling.preset.rawValue) \(m.store.settings.scrolling.tuning) device \(m.store.settings.devices) buttons \(m.store.settings.buttons) chords \(m.store.settings.chords)")
        default:
            if let wait = DevLooks.run(command, app, folder: folder, word: word) { delay = wait } else { say("unknown command \(command)") }
        }
        next(after: delay)
    }

    // MARK: Measuring

    private static func stage(_ view: NSView?) -> MouseStageView? {
        guard let view else { return nil }
        if let stage = view as? MouseStageView { return stage }
        for child in view.subviews { if let found = stage(child) { return found } }
        return nil
    }

    private static func report() {
        // Gaps over 0.1 s are the pauses between moves, when nothing is drawn.
        let gaps = zip(frames, frames.dropFirst()).map { $1.time - $0.time }.filter { $0 < 0.1 }.sorted()
        let work = frames.map(\.work).sorted()
        guard gaps.count > 10 else { say("\(measuring): too few frames (\(frames.count)). Is the window visible?"); return }
        func ms(_ v: Double) -> String { String(format: "%.2f", v * 1000) }
        func at(_ list: [Double], _ p: Double) -> Double { list[min(Int(Double(list.count) * p), list.count - 1)] }
        let mean = gaps.reduce(0, +) / Double(gaps.count), late = gaps.count { $0 > 1.0 / 60 + 0.002 }
        say("\(measuring): \(frames.count) frames, \(String(format: "%.0f", 1 / mean)) a second, longest gap \(ms(gaps.last!)) ms, \(late) over 1/60 s; work per frame p50 \(ms(at(work, 0.5))) p99 \(ms(at(work, 0.99))) max \(ms(work.last!)) ms")
    }

    // MARK: Playing to the window

    private static func click(_ types: [NSEvent.EventType], at point: CGPoint) {
        guard let window else { say("no window"); return }
        for type in types {
            if let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: point.x, y: window.frame.height - point.y), modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                              eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) { NSApp.postEvent(event, atStart: false) }
        }
    }

    /// Moves whatever a wheel would scroll at this place. Straight to there: AppKit draws a wheel's own movement out over
    /// frames, and a sleeping display has none.
    private static func wheel(at point: CGPoint, by points: Double) {
        guard let window, let content = window.contentView,
              let view = content.hitTest(content.convert(NSPoint(x: point.x, y: window.frame.height - point.y), from: nil)),
              let area = view.enclosingScrollView, let page = area.documentView else { say("nothing scrolls there"); return }
        let now = area.contentView.bounds.origin, most = max(page.frame.height - area.contentSize.height, 0)
        area.contentView.scroll(to: NSPoint(x: now.x, y: min(max(now.y + points, 0), most)))
        area.reflectScrolledClipView(area.contentView)
        say("scrolled \(now.y) to \(area.contentView.bounds.minY) of \(most)")
    }

    private static func firstWide(in view: NSView) -> NSScrollView? {
        if let area = view as? NSScrollView, let page = area.documentView, page.frame.width > area.contentSize.width + 1 { return area }
        return view.subviews.lazy.compactMap(firstWide).first
    }

    private static func key(_ name: String) {
        let keys: [String: (UInt16, String)] = ["down": (125, "\u{F701}"), "up": (126, "\u{F700}"), "left": (123, "\u{F702}"), "right": (124, "\u{F703}"),
                                                "return": (36, "\r"), "esc": (53, "\u{1B}"), "undo": (6, "z"), "tab": (48, "\t"), "backtab": (48, "\u{19}"), "space": (49, " "),
                                                "cmd-w": (13, "w"), "cmd-,": (43, ","), "cmd-f": (3, "f"), "cmd-m": (46, "m"), "cmd-v": (9, "v"), "cmd-a": (0, "a")]
        guard let (code, text) = keys[name] else { say("no key \(name)"); return }
        let flags: NSEvent.ModifierFlags = name == "undo" || name.hasPrefix("cmd-") ? .command : name == "backtab" ? .shift : []
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window?.windowNumber ?? 0, context: nil, characters: text, charactersIgnoringModifiers: text,
                                            isARepeat: false, keyCode: code) { NSApp.postEvent(event, atStart: false) }
        }
    }

    /// macOS's own capture tool, of Glyo's window only. Works while it's behind other windows, but not while the screen is
    /// locked: then the window draws itself.
    private static func shoot(_ name: String) {
        guard let window, window.windowNumber > 0 else { say("no window for \(name)"); return }
        if isLocked {
            // Nothing moves on a locked screen: put the mouse where it's going.
            stage(window.contentView)?.settle()
            draw(window, to: folder.appendingPathComponent(name + ".png"))
            return
        }
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        tool.arguments = ["-x", "-o", "-l\(window.windowNumber)", folder.appendingPathComponent(name + ".png").path]
        do { try tool.run() } catch { say("no picture for \(name)") }
    }

    /// - Parameter spot: "middle", or a corner of a stand-in screen like "bottomright", to see where the fan and the ring go.
    private static func ringShot(_ name: String, on: Int, fan: Int, spot: String) {
        guard let ring = app?.settings.settings.ring else { return }
        let model = RingModel(config: ring), screen = CGSize(width: 820, height: 620)
        model.roomForFans = true
        model.visible = true
        model.highlighted = on < 0 ? nil : on
        model.pointerAngle = on < 0 ? 0.8 : nil
        let x = spot.contains("left") ? 0 : spot.contains("right") ? screen.width : screen.width / 2, y = spot.contains("bottom") ? 0 : spot.contains("top") ? screen.height : screen.height / 2
        var c = RingGeometry.clampedCenter(x: x, y: y, radius: ring.size.radius + 33.6, margin: 20, minX: 0, minY: 0, maxX: screen.width, maxY: screen.height)
        if fan >= 0, on >= 0 {
            let titles = ["A video about something with a long name…", "New Tab", "New Window", "Reopen Closed Tab", "New Private Window"]
            let items = titles.prefix(max(fan / 10, 1)).map { RingItem(title: $0, icon: .symbol("macwindow"), kind: .run {}) }
            let shift = model.openFan(parent: on, items: items, room: RingGeometry.Room(minX: -c.x, minY: -c.y, maxX: screen.width - c.x, maxY: screen.height - c.y))
            model.fanHighlighted = fan % 10
            c = (c.x + shift.dx, c.y + shift.dy)
            say("ring moved in by \(shift.dx), \(shift.dy)")
        }
        let panel = NSPanel(contentRect: NSRect(x: -9000, y: -9000, width: screen.width, height: screen.height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = NSHostingView(rootView: RingView(model: model).position(x: c.x, y: screen.height - c.y).frame(width: screen.width, height: screen.height))
        panel.contentView?.wantsLayer = true
        panel.isReleasedWhenClosed = false
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            draw(panel, ground: NSColor(srgbRed: 0.55, green: 0.66, blue: 0.72, alpha: 1), to: folder.appendingPathComponent(name + ".png"))
            DevTree.write(panel, to: folder.appendingPathComponent(name + ".txt"), say)
            panel.close()
        }
    }

    /// For `RingPicture`, which has no pointer on a locked screen.
    static let pointing = Pointing()
    @Observable final class Pointing { var bubble: Int? }
    private static var pointedBubble: Int { get { pointing.bubble ?? -1 } set { pointing.bubble = newValue < 0 ? nil : newValue } }

    private static func ringSheet(_ name: String, _ kind: String) {
        let titles = ["long": "Reopen the last closed window of the browser", "middle": "Mission Control", "group": "Window tools and tabs", "word": "Bildschirmaufnahmewerkzeug"]
        let title = titles[kind] ?? kind
        let sheet = VStack(spacing: 0) {
            ForEach(ActionRingConfig.Size.allCases, id: \.self) { size in
                HStack(spacing: 0) {
                    ForEach(4...8, id: \.self) { count in
                        let model = RingModel(size: size, items: (0..<count).map { RingItem(title: $0 == count - 4 ? title : "B", icon: .symbol("star"), kind: kind == "group" && $0 == count - 4 ? .group(title: title, items: []) : .run {}) })
                        let _ = { model.visible = true; model.highlighted = count - 4 }()
                        RingView(model: model).frame(width: 370, height: 370)
                    }
                }
            }
        }
        let panel = NSPanel(contentRect: NSRect(x: -9000, y: -9000, width: 1850, height: 1110), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = NSHostingView(rootView: sheet)
        panel.contentView?.wantsLayer = true
        panel.isReleasedWhenClosed = false
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            draw(panel, ground: NSColor(srgbRed: 0.55, green: 0.66, blue: 0.72, alpha: 1), to: folder.appendingPathComponent(name + ".png"))
            panel.close()
        }
    }

    static var isLocked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true }

    /// A window by its own layers. What macOS draws behind it, like a menu's glass, isn't in it: `ground` stands in.
    static func draw(_ window: NSWindow, ground: NSColor? = nil, to file: URL) {
        guard let layer = window.contentView?.layer, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(layer.bounds.width * 2), height: Int(layer.bounds.height * 2), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        window.contentView?.layoutSubtreeIfNeeded()
        window.contentView?.displayIfNeeded()
        CATransaction.flush()
        if let ground { context.setFillColor(ground.cgColor); context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height)) }
        if layer.contentsAreFlipped() { context.translateBy(x: 0, y: layer.bounds.height * 2); context.scaleBy(x: 2, y: -2) } else { context.scaleBy(x: 2, y: 2) }
        layer.render(in: context)
        guard let image = context.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: file)
    }

    // MARK: Stand-ins

    /// The jobs of the drawings (`.akatsuki/app-3/01-opening.png`).
    private static func drawn(_ old: GlyoSettings) -> GlyoSettings {
        var s = GlyoSettings()
        s.ring = old.ring
        s.scrolling.tuning.speed = 1.25
        s.scrolling.modifiers = ScrollModifiers(precision: .option, turbo: .control, horizontal: .shift)
        s.buttons = [ButtonBinding(button: 2, click: .system(.spotlight)), ButtonBinding(button: 3, click: .actionRing),
                     ButtonBinding(button: 4, click: .system(.missionControl), hold: .system(.showDesktop)),
                     ButtonBinding(button: 24, click: .system(.missionControl), dragLeft: .system(.spaceLeft), dragRight: .system(.spaceRight))]
        return s
    }

    /// Apps and a display with changes of their own, as many as asked for.
    private static func places(_ n: Int) -> [Profile] {
        var precise = GlyoSettings.Scrolling(), fast = precise
        precise.choose(.precise)
        fast.choose(.fast)
        let all = [
            Profile(name: "Figma", match: .app("com.figma.Desktop"), overrides: .init(scrolling: precise, buttons: [ButtonBinding(button: 4, click: .system(.undo), hold: .system(.showDesktop))])),
            Profile(name: "Brave", match: .app("com.brave.Browser"), overrides: .init(buttons: [ButtonBinding(button: 3)])),
            Profile(name: "Slack", match: .app("com.tinyspeck.slackmacgap"), glyoOff: true),
            Profile(name: "Visual Studio Code", match: .app("com.microsoft.VSCode"), overrides: .init(scrolling: fast)),
            Profile(name: "Safari", match: .app("com.apple.Safari")),
            Profile(name: "Finder", match: .app("com.apple.finder"), overrides: .init(thumbWheel: .init(layer: .zoom))),
            Profile(name: "Studio Display", match: .display("dev"), overrides: .init(scrolling: fast)),
        ]
        return Array(all.prefix(n))
    }

    private static func flick() -> LastFlick {
        var f = LastFlick()
        for i in 0..<18 { f.add(at: 1 + Double(i) * 0.016, points: (30 + 60 * Double(i) / 18) * (0.85 + 0.15 * cos(Double(i) * 1.6)), gliding: false) }
        for i in 0..<70 { f.add(at: 1.29 + Double(i) * 0.016, points: 90 * exp(-Double(i) * 0.016 / 0.24), gliding: true) }
        return f
    }

    private static func mice(_ names: String, database: DeviceDatabase) -> [(PointingDevice, LogitechDeviceState?)] {
        names.split(separator: ",").enumerated().compactMap { i, name in
            let sender = UInt64(i + 1)
            @MainActor func template(_ id: String, _ title: String) -> (PointingDevice, LogitechDeviceState?)? {
                guard var entry = database.templates.first(where: { $0.id == id || $0.template == id }) else { say("no template \(id)"); return nil }
                // What setup finds on a mouse with many buttons: five that macOS sees, the rest type keys inside the mouse.
                if id == "mmo" {
                    entry.controls = entry.controls?.map { c in
                        var c = c
                        if c.id.hasPrefix("side"), let n = Int(c.id.dropFirst(4)), n <= 5 { c.cgButton = n + 2 }
                        return c
                    }
                }
                return (DeviceMonitor.demoMouse(id: id, name: title, entry: entry, features: [], sender: sender), nil)
            }
            var state = LogitechDeviceState()
            switch name {
            case "mx", "stuck":
                if name == "stuck" { state.problem = "The mouse didn't accept 1000 DPI (no answer)." }
                state.battery = .init(percent: 50, level: nil, charging: false)
                state.wheel = .init(freeSpinning: false, autoDisengage: 16, autoDisengageDefault: 16)
                state.dpi = .init(current: 1000, defaultValue: 1000, choices: Array(stride(from: 200, through: 8000, by: 50)))
                state.hasBackup = true
                state.controls = [.init(cid: 0xC3, divertable: true, rawXY: true, diverted: true)]
                state.thumbWheelDiverted = true
                state.hiRes = .init(enabled: false, multiplier: 15)
                return (DeviceMonitor.demoMouse(id: "mx", name: "MX Master 3S", entry: database.entries.first { $0.id == "logitech-mx-master-3s" },
                                                features: [.reprogControlsV4, .smartShiftEnhanced, .hiResWheel, .thumbWheel, .adjustableDPI], sender: sender), state)
            case "g304", "low":
                state.battery = .init(percent: name == "low" ? 12 : 75, level: nil, charging: false)
                state.dpi = .init(current: 3400, defaultValue: 1000, choices: Array(stride(from: 200, through: 12000, by: 50)))
                state.reportRate = .init(currentMs: 1, choicesMs: [1, 2, 4, 8])
                return (DeviceMonitor.demoMouse(id: "g304", name: "G304", entry: database.entries.first { $0.id == "logitech-g304" },
                                                features: [.adjustableDPI, .reportRate], sender: sender), state)
            // One you taught Glyo: one of its buttons types a key.
            case "taught":
                guard var entry = database.templates.first(where: { $0.id == "gaming" }) ?? database.templates.first else { return nil }
                entry.id = "user-acme-travel-mouse-1234-abcd"
                (entry.name, entry.brand, entry.source) = ("Travel Mouse", "Unknown", "Learned with Glyo setup on 2027-01-01")
                entry.controls?.append(.init(id: "extra1", kind: .button, cgButton: 27, keyCode: 0x24, label: "Extra button 1"))
                return (DeviceMonitor.demoMouse(id: "taught", name: entry.name, entry: entry, features: [], sender: sender), nil)
            case "mmo": return template("mmo", "Games mouse")
            case "new": return (DeviceMonitor.demoMouse(id: "new", name: "USB Optical Mouse", entry: nil, features: [], sender: sender), nil)
            case "none": return nil
            default: return template(String(name), name.prefix(1).uppercased() + name.dropFirst() + " mouse")
            }
        }
    }
}
#endif
