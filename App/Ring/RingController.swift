import ActionEngine
import AppKit
import GlyoModel
import SwiftUI

/// Shows the action ring at the pointer (M6) and turns pointer movement into a choice.
///
/// - **Hold** a button set to Action ring: the ring opens. Move toward a bubble and let go to run it.
/// - **Flick**: hold, flick in a direction and let go straight away. The action runs and the ring never
///   appears; it only shows once you pause, so muscle memory is instant.
/// - **Click** a button set to Action ring: the ring stays open; click a bubble.
/// - Rest on a group ("More", Windows...) or an app, or keep moving on past it, and a half circle of more
///   bubbles fans out beyond it: the group's actions, or the app's windows and "New window". Keep moving
///   outward to choose one; move back toward the middle to fold it away. Letting go on an app opens it.
/// - Release or click in the middle, or press Esc, to cancel.
///
/// The panel never activates, so the app you're in keeps focus and receives the chosen action.
@MainActor
final class RingController {
    private var panel: NSPanel?
    private var model: RingModel?
    private var center: NSPoint = .zero
    /// The screen area the ring opened on, so fans can turn to stay on it.
    private var visibleFrame: NSRect = .zero
    /// Where the pointer was when the ring opened (before any clamping to the screen).
    private var origin: NSPoint = .zero
    private var tracker: Timer?
    private var monitors: [Any] = []
    private var openedAt = Date.distantPast
    private var shown = false
    private var lastHighlight: Int?
    private var highlightSince = Date.distantPast

    /// Runs the chosen action.
    var perform: ((GlyoAction) -> Void)?
    /// Fills smart groups (what's under the pointer, windows, clipboard...).
    var smart: SmartRing?
    /// Told when the ring opens and closes, so wheel ticks go to the ring while it's open.
    var onOpenChange: ((Bool) -> Void)?
    /// Set when the wheel moved the highlight: the pointer only takes over again once it moves.
    private var scrollPin: NSPoint?
    /// The wheel turned a dial this time, so letting go of the button just closes the ring.
    private var dialed = false
    /// Where the pointer was when a group opened (or Back was used). A new page puts a different bubble under
    /// the pointer, so nothing is highlighted, and nothing is chosen, until the pointer moves away from here.
    private var pagePin: NSPoint?

    var isOpen: Bool { panel != nil }

    /// How long the pointer has to rest before the ring appears (a faster move is a flick).
    private static let revealDelay = 0.14
    /// Pointer travel that counts as a flick before the ring has appeared.
    private static let flickDistance = 46.0
    /// Resting on a group or an app this long fans it out.
    private static let fanDwell = 0.3
    /// Moving this far past the ring (beyond a group or app) fans it out straight away.
    private static let fanPush = 16.0

    func open(_ config: ActionRingConfig, at point: NSPoint = NSEvent.mouseLocation, revealNow: Bool = false) {
        open(size: config.size, items: config.slots.map { $0.map(RingItem.from) }, at: point, revealNow: revealNow)
        // With text selected or a link under the pointer, open straight on those actions (Back returns).
        if config.contextFirst, let smart, let model {
            let items = smart.contextItems(smart.readContext())
            if !items.isEmpty { model.push(title: SmartGroup.underPointer.title, items: items) }
        }
    }

    func open(size: ActionRingConfig.Size, items: [RingItem?], at point: NSPoint = NSEvent.mouseLocation, revealNow: Bool = false) {
        close(animated: false)
        origin = point
        // Look under the pointer now, before the ring covers it.
        smart?.capture(at: point)
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        visibleFrame = visible
        // The ring itself stays on screen; the panel is bigger, with room for fans (they turn to stay on screen).
        let ring = RingView.diameter(for: size)
        let c = RingGeometry.clampedCenter(x: point.x, y: point.y, radius: Double(ring / 2) - 52, margin: 20,
                                           minX: visible.minX, minY: visible.minY, maxX: visible.maxX, maxY: visible.maxY)
        center = NSPoint(x: c.x, y: c.y)
        let d = RingView.panelDiameter(for: size)

        let model = RingModel(size: size, items: items)
        model.roomForFans = true
        let view = RingView(model: model, onSlot: { [weak self] i in self?.choose(i) }, onCenter: { [weak self] in self?.centerTapped() })
        let host = NSHostingView(rootView: view)
        let panel = NSPanel(contentRect: NSRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        self.panel = panel
        self.model = model
        openedAt = Date()
        shown = false
        lastHighlight = nil
        scrollPin = nil
        pagePin = nil
        dialed = false
        onOpenChange?(true)
        if revealNow { reveal() }

        // Follow the pointer at display rate while open.
        tracker = Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.track() }
        }
        installMonitors()
    }

    /// The held button that opened the ring was released.
    func holdReleased() {
        guard isOpen else { return }
        if dialed { close(); return }
        // Just switched pages and haven't moved: stay open, so the next move and click (or Esc) decide.
        if pagePin != nil { return }
        if !shown {
            // A flick: run what it pointed at without ever showing the ring.
            if let h = model?.highlighted { choose(h) } else { close(animated: false) }
            return
        }
        // Letting go on a group fans it out (or keeps its fan) and stays open: choose with a click now.
        release()
    }

    private func reveal() {
        guard !shown, let model else { return }
        shown = true
        model.visible = true
    }

    #if DEBUG
    /// `DevDemo` lets go of the button.
    func pickForDemo() { release() }
    #endif

    private func release() {
        // A click right after a page change was aimed at the old page (usually the group just opened).
        if pagePin != nil { return }
        if let j = model?.fanHighlighted, let item = model?.fan?.items[safe: j] {
            run(item)
        } else if let h = model?.highlighted {
            choose(h)
        } else {
            centerTapped()
        }
    }

    /// The middle: fold a fan away, Back out of a page, otherwise cancel.
    private func centerTapped() {
        if model?.fan != nil {
            closeFan()
        } else if model?.inGroup == true {
            model?.back()
            pinPage()
        } else {
            close()
        }
    }

    private func track() {
        guard let model else { return }
        let p = NSEvent.mouseLocation
        let dx = p.x - center.x, dy = p.y - center.y
        let distance = (dx * dx + dy * dy).squareRoot()
        let age = Date().timeIntervalSince(openedAt)

        // Reveal once the pointer rests; a fast move first is a flick, which keeps the ring hidden.
        if !shown {
            if distance >= Self.flickDistance, age < 0.45 {
                // Flicking: stay hidden, but keep aiming.
            } else if age >= Self.revealDelay {
                reveal()
            }
        }

        model.pointerAngle = distance < 22 ? nil : { let a = atan2(dx, dy); return a < 0 ? a + 2 * .pi : a }()
        // After a page change, nothing is highlighted until the pointer moves on.
        if let pin = pagePin {
            if hypot(p.x - pin.x, p.y - pin.y) < 16 { return }
            pagePin = nil
        }
        // After the wheel moved the highlight, the pointer takes over again only once it moves.
        if let pin = scrollPin {
            if hypot(p.x - pin.x, p.y - pin.y) < 12 { return }
            scrollPin = nil
        }
        let ringRadius = model.size.radius
        // An open fan: past the ring, the pointer chooses among the fan's bubbles.
        if let fan = model.fan {
            let p = RingGeometry.offset(slot: fan.parent, count: model.items.count, radius: ringRadius)
            if distance >= ringRadius + 12, let j = fan.geometry.item(dx: dx - p.dx, dy: dy - p.dy) {
                if model.fanHighlighted != j { model.fanHighlighted = j }
                if model.highlighted != fan.parent { model.highlighted = fan.parent }
                return
            }
            if model.fanHighlighted != nil { model.fanHighlighted = nil }
        }
        let slot = RingGeometry.slot(dx: dx, dy: dy, count: model.items.count, deadZone: 34)
        let highlight = slot.flatMap { model.items[$0] == nil ? nil : $0 }
        // Moving to another bubble, or back toward the middle, folds the fan away.
        if let fan = model.fan, highlight != fan.parent || distance < ringRadius - 40 { closeFan() }
        if highlight != model.highlighted { model.highlighted = highlight }
        if highlight != lastHighlight {
            lastHighlight = highlight
            highlightSince = Date()
        } else if let h = highlight, shown, model.fan == nil, model.items[h]?.opensFan == true,
                  Date().timeIntervalSince(highlightSince) >= Self.fanDwell || distance >= ringRadius + Self.fanPush {
            // Rest on a group or an app, or keep moving past it, to fan it out (even while the button is held).
            openFan(h)
        }
    }

    private func choose(_ index: Int) {
        guard let model, let item = model.items[safe: index] ?? nil else { close(); return }
        if item.isGroup {
            // A group runs nothing itself: it fans out (and stays open while its fan is showing).
            if model.fan?.parent != index {
                if !shown { reveal() }
                openFan(index)
            }
            return
        }
        // An app opens (or comes forward) when chosen, fan or not.
        run(item)
    }

    /// Runs a ring or fan bubble and closes the ring.
    private func run(_ item: RingItem) {
        switch item.kind {
        case .group, .smart:
            return
        case let .action(action):
            close()
            // Actions that work on what's under the pointer (Look Up, clicks, a screenshot area) run where the
            // ring was opened, not on the bubble the pointer moved to.
            if action.usesPointer { warpPointer(to: origin) }
            // Let the panel go first (and the pointer land), so the action reaches the app underneath.
            DispatchQueue.main.asyncAfter(deadline: .now() + (action.usesPointer ? 0.06 : 0)) { [weak self] in self?.perform?(action) }
        case let .run(work):
            close()
            DispatchQueue.main.async { work() }
        }
    }

    /// Moves the pointer back (Cocoa coordinates in, CoreGraphics' top-left coordinates out).
    private func warpPointer(to point: NSPoint) {
        guard let primary = NSScreen.screens.first else { return }
        CGWarpMouseCursorPosition(CGPoint(x: point.x, y: primary.frame.maxY - point.y))
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// One wheel tick while the ring is open: turn the highlighted bubble's dial, or move the highlight.
    func scrolled(_ direction: Int) {
        guard isOpen, let model else { return }
        reveal()
        // With a fan open, the wheel works inside it.
        if let fan = model.fan {
            if let j = model.fanHighlighted, let step = Self.dial(for: fan.items[j], up: direction > 0) {
                dialed = true
                perform?(step)
                return
            }
            let n = fan.items.count
            guard n > 0 else { return }
            model.fanHighlighted = model.fanHighlighted.map { ($0 + (direction > 0 ? n - 1 : 1)) % n } ?? (direction > 0 ? n - 1 : 0)
            scrollPin = NSEvent.mouseLocation
            return
        }
        if let h = model.highlighted, let item = model.items[safe: h] ?? nil, let step = Self.dial(for: item, up: direction > 0) {
            dialed = true
            perform?(step)
            return
        }
        pagePin = nil
        // Move the highlight around the ring: up goes back (anticlockwise), down goes on (clockwise).
        let count = model.items.count
        guard count > 0 else { return }
        var i = model.highlighted ?? (direction > 0 ? 0 : count - 1)
        for _ in 0..<count {
            i = (i + (direction > 0 ? count - 1 : 1)) % count
            if model.items[i] != nil { break }
        }
        model.highlighted = i
        lastHighlight = i
        highlightSince = Date()
        scrollPin = NSEvent.mouseLocation
    }

    /// What one wheel step does on a bubble that works like a dial (volume, brightness, tracks, undo, Spaces).
    static func dial(for item: RingItem, up: Bool) -> GlyoAction? {
        guard case let .action(action) = item.kind else { return nil }
        switch action {
        case .media(.volumeUp), .media(.volumeDown), .media(.mute): return .media(up ? .volumeUp : .volumeDown)
        case .media(.brightnessUp), .media(.brightnessDown): return .media(up ? .brightnessUp : .brightnessDown)
        case .media(.next), .media(.previous), .media(.playPause): return .media(up ? .previous : .next)
        case .system(.spaceLeft), .system(.spaceRight): return .system(up ? .spaceLeft : .spaceRight)
        case .system(.undo), .system(.redo): return .system(up ? .undo : .redo)
        case .mouse(.back), .mouse(.forward): return .mouse(up ? .back : .forward)
        case let .keyboardShortcut(s) where s.keyCode == 0x06 && s.modifiers & (1 << 20) != 0:
            // ⌘Z or ⌘⇧Z: scrub through undo history.
            return .keyboardShortcut(KeyShortcut(keyCode: 0x06, modifiers: up ? (1 << 20) : (1 << 20 | 1 << 17), keyLabel: "Z"))
        default: return nil
        }
    }

    /// Fans out a group's actions, or an app's windows and "New window", beyond its bubble. The fan opens
    /// straight outward, and turns (15° at a time) if that would run off the screen.
    private func openFan(_ index: Int) {
        guard let model, let item = model.items[safe: index] ?? nil else { return }
        let items: [RingItem] = switch item.kind {
        case let .group(_, items): items.compactMap { $0 }
        case let .smart(group): (smart?.items(for: group, at: origin) ?? []).compactMap { $0 }
        default: item.appPath.flatMap { smart?.appFanItems(path: $0) } ?? []
        }
        guard !items.isEmpty else { return }
        let count = model.items.count
        let p = RingGeometry.offset(slot: index, count: count, radius: model.size.radius)
        let outward = 2 * Double.pi * Double(index) / Double(max(count, 1))
        let room = visibleFrame.insetBy(dx: 30, dy: 30)
        var geometry = RingGeometry.Fan(count: items.count, direction: outward)
        for turn in [0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6] {
            var trial = geometry
            trial.direction = outward + Double(turn) * .pi / 12
            let fits = items.indices.allSatisfy { j in
                let o = trial.offset(of: j)
                return room.contains(NSPoint(x: center.x + p.dx + o.dx, y: center.y + p.dy + o.dy))
            }
            if fits { geometry = trial; break }
        }
        model.openFan(parent: index, items: items, geometry: geometry)
        model.highlighted = index
    }

    private func closeFan() {
        guard model?.fan != nil else { return }
        model?.closeFan()
        // Resting on the same bubble again starts a fresh wait before it fans out again.
        lastHighlight = nil
    }

    /// A new page is showing: clear the highlight and wait for the pointer to move.
    private func pinPage() {
        model?.highlighted = nil
        lastHighlight = nil
        pagePin = NSEvent.mouseLocation
    }

    private func installMonitors() {
        // Esc cancels (Back inside a group).
        if let keys = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            if event.keyCode == 53 { MainActor.assumeIsolated { self?.centerTapped() } }
        }) { monitors.append(keys) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            if event.keyCode == 53 { MainActor.assumeIsolated { self?.centerTapped() }; return nil }
            return event
        }) { monitors.append(local) }
        // A click anywhere chooses what's highlighted (or the middle: Back or cancel).
        if let clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.release() }
        }) { monitors.append(clicks) }
        // Clicks on the ring itself (our own window): same, whatever the panel's first-click behaviour.
        if let ownClicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            MainActor.assumeIsolated { self.release() }
            return nil
        }) { monitors.append(ownClicks) }
    }

    func close(animated: Bool = true) {
        tracker?.invalidate()
        tracker = nil
        if panel != nil { onOpenChange?(false) }
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors.removeAll()
        guard let panel else { return }
        self.panel = nil
        model?.visible = false
        model = nil
        if animated && shown {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { panel.orderOut(nil) }
        } else {
            panel.orderOut(nil)
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
