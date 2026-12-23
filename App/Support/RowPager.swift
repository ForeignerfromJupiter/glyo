import AppKit
import ApplicationServices
import GestureEmulation
import os

/// Pages a video site's rows with the horizontal wheel (Nov 14, Ashik's ask). Netflix, Hotstar and YouTube rows
/// ignore a sideways scroll and move only with their ‹ › arrow buttons, so Glyo finds the arrows of the row under
/// the pointer (over Accessibility) and presses one per turn of the wheel.
///
/// Nothing here knows a site by name: a row is the smallest thing around the pointer with a "previous"/"next"
/// button (by its label, or its page id and class names, which Chromium shares with Accessibility). Where there's
/// no such row, the wheel scrolls sideways as usual. Runs on its own queue, so the main thread never waits on
/// the browser.
final class RowPager: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Glyo.RowPager", qos: .userInteractive)
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "media")

    // Touched only on `queue`.
    private var lastPress = Date.distantPast
    private var lastDirection = 0
    private var nothingHere: (point: CGPoint, at: Date)?
    private var prepared: Set<pid_t> = []
    /// Browsers whose rows ignored an Accessibility press (Netflix's): Glyo clicks their arrows instead.
    private var needsRealClick: Set<pid_t> = []

    /// Chromium browsers build their page's Accessibility tree only once asked; this asks (once per browser).
    func prepare(_ pid: pid_t) {
        queue.async { [self] in
            guard prepared.insert(pid).inserted else { return }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.2)
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
    }

    /// One wheel tick: +1 toward the row's start ("previous"), -1 toward its end ("next"), like seeking.
    func step(_ direction: Int) {
        let point = CGEvent(source: nil)?.location ?? .zero   // top-left origin, as Accessibility uses
        queue.async { [self] in handle(direction, at: point) }
    }

    private func handle(_ direction: Int, at point: CGPoint) {
        let now = Date()
        // Just looked here and found no row: scroll sideways without looking again.
        if let n = nothingHere, now.timeIntervalSince(n.at) < 0.6, abs(n.point.x - point.x) + abs(n.point.y - point.y) < 30 {
            scrollSideways(direction, at: point)
            return
        }
        // One page per turn: rows slide for about half a second. Turning back is allowed sooner.
        let gap = direction == lastDirection ? 0.5 : 0.15
        guard now.timeIntervalSince(lastPress) >= gap else { return }
        guard let row = Self.row(at: point) else {
            nothingHere = (point, now)
            log.notice("Row paging: no row arrows under the pointer, scrolling sideways")
            scrollSideways(direction, at: point)
            return
        }
        guard let button = direction > 0 ? row.previous : row.next else {
            log.notice("Row paging: row found, but no \(direction > 0 ? "previous" : "next", privacy: .public) arrow (at its end?)")
            return
        }
        lastPress = now
        lastDirection = direction
        let name = direction > 0 ? "previous" : "next"
        var pid: pid_t = 0
        AXUIElementGetPid(button, &pid)
        if needsRealClick.contains(pid) {
            click(button)
            log.notice("Row paging: clicked \(name, privacy: .public)")
            return
        }
        let before = Self.frame(row.anchor)
        let result = AXUIElementPerformAction(button, kAXPressAction as CFString)
        log.notice("Row paging: pressed \(name, privacy: .public) (\(result.rawValue))")
        // Did the row move? Some sites (Netflix) take the press without doing anything. Then a real click on the
        // arrow does it, and this browser gets clicks from now on.
        queue.asyncAfter(deadline: .now() + 0.6) { [self] in
            guard let before, let after = Self.frame(row.anchor), abs(after.minX - before.minX) < 2 else { return }
            needsRealClick.insert(pid)
            click(button)
            log.notice("Row paging: the press didn't move the row, clicked \(name, privacy: .public) instead")
        }
    }

    /// A real click on the arrow, then the pointer goes straight back where it was (one frame away at most).
    private func click(_ button: AXUIElement) {
        guard let frame = Self.frame(button), frame.width > 0, frame.height > 0 else { return }
        let target = CGPoint(x: frame.midX, y: frame.midY)
        // Only if the browser is still what's there: after switching apps, the click would land in another one.
        var here: AXUIElement?
        var owner: pid_t = 0, browser: pid_t = 0
        AXUIElementGetPid(button, &browser)
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(target.x), Float(target.y), &here) == .success,
              let here, AXUIElementGetPid(here, &owner) == .success, owner == browser else {
            log.notice("Row paging: something else covers the arrow, no click")
            return
        }
        let home = CGEvent(source: nil)?.location ?? target
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: target, mouseButton: .left) else { continue }
            event.setIntegerValueField(.eventSourceUserData, value: ScrollGestureEvents.glyoEventSourceUserData)
            event.post(tap: .cghidEventTap)
        }
        CGWarpMouseCursorPosition(home)
        CGAssociateMouseAndMouseCursorPosition(1)
        if let moved = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: home, mouseButton: .left) {
            moved.setIntegerValueField(.eventSourceUserData, value: ScrollGestureEvents.glyoEventSourceUserData)
            moved.post(tap: .cghidEventTap)
        }
    }

    /// A plain sideways scroll, for places without row arrows. Tagged as Glyo's own, so the tap lets it through.
    private func scrollSideways(_ direction: Int, at point: CGPoint) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                  wheel1: 0, wheel2: Int32(direction * 30), wheel3: 0) else { return }
        event.location = point
        event.setIntegerValueField(.eventSourceUserData, value: ScrollGestureEvents.glyoEventSourceUserData)
        event.post(tap: .cghidEventTap)
    }

    // MARK: Finding the row

    struct Row {
        var previous: AXUIElement?
        var next: AXUIElement?
        /// What the pointer is over (a title card); it slides when the row pages.
        var anchor: AXUIElement
    }

    enum Arrow: Equatable { case previous, next }

    /// Words that mark a row's arrow, in its label, page id or class names (lowercased).
    static func arrow(_ text: String) -> Arrow? {
        let t = text.lowercased()
        let previous = ["previous", "prev", "arrow-left", "left-arrow", "chevron-left", "chevronleft", "scroll-left",
                        "scroll left", "caret-left", "leftcaret", "slide left"]
        let next = ["next", "arrow-right", "right-arrow", "chevron-right", "chevronright", "scroll-right", "scroll right",
                    "caret-right", "rightcaret", "more titles", "slide right"]
        if previous.contains(where: t.contains) { return .previous }
        if next.contains(where: t.contains) { return .next }
        return nil
    }

    /// An unlabeled button (Hotstar's) that is tall and narrow and sits at the row's left or right edge.
    static func edgeArrow(_ button: CGRect, row: CGRect) -> Arrow? {
        guard button.height >= row.height * 0.4, button.width <= 140 else { return nil }
        if button.midX < row.midX - row.width * 0.3 { return .previous }
        if button.midX > row.midX + row.width * 0.3 { return .next }
        return nil
    }

    /// Walks up from the element under the pointer to the first container (shorter than a page) that holds a
    /// previous or next button.
    private static func row(at point: CGPoint) -> Row? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.15)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success, var node = hit else {
            return nil
        }
        for _ in 0..<14 {
            guard let frame = frame(node) else { return nil }
            if frame.height > 900 { return nil }   // reached the whole page: no row here
            if frame.height >= 60, var row = arrows(in: node, row: frame) {
                row.anchor = hit ?? node
                return row
            }
            guard let parent: AXUIElement = value(node, kAXParentAttribute) else { return nil }
            node = parent
        }
        return nil
    }

    private static let attributes: [String] = [kAXRoleAttribute, kAXDescriptionAttribute, kAXTitleAttribute, "AXDOMIdentifier",
                                               "AXDOMClassList", kAXChildrenAttribute, kAXPositionAttribute, kAXSizeAttribute]

    /// The arrow buttons inside `root`, a few levels down, whose middle sits within the row's height.
    private static func arrows(in root: AXUIElement, row: CGRect) -> Row? {
        var found = Row(anchor: root)
        var level: [AXUIElement] = [root]
        var visited = 0
        for _ in 0..<5 {
            var nextLevel: [AXUIElement] = []
            for node in level {
                visited += 1
                if visited > 250 { break }
                var values: CFArray?
                guard AXUIElementCopyMultipleAttributeValues(node, attributes as CFArray, [], &values) == .success,
                      let list = values as? [Any], list.count == 8 else { continue }
                if let children = list[5] as? [AXUIElement] { nextLevel += children }
                guard (list[0] as? String) == (kAXButtonRole as String) else { continue }
                var text = [list[1], list[2], list[3]].compactMap { $0 as? String }
                text += (list[4] as? [String]) ?? []
                let frame = point(list[6]).flatMap { p in size(list[7]).map { CGRect(origin: p, size: $0) } }
                if let frame {
                    guard frame.midY >= row.minY - 40, frame.midY <= row.maxY + 40 else { continue }
                }
                let label = [list[1], list[2]].compactMap { $0 as? String }.joined()
                guard let kind = arrow(text.joined(separator: " ")) ?? (label.isEmpty ? frame.flatMap { edgeArrow($0, row: row) } : nil)
                else { continue }
                if kind == .previous, found.previous == nil { found.previous = node }
                if kind == .next, found.next == nil { found.next = node }
            }
            if found.previous != nil || found.next != nil { return found }
            level = nextLevel
            if level.isEmpty { break }
        }
        return nil
    }

    private static func value<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success else { return nil }
        return raw as? T
    }

    private static func frame(_ element: AXUIElement) -> CGRect? {
        guard let p = point(valueRaw(element, kAXPositionAttribute)), let s = size(valueRaw(element, kAXSizeAttribute)) else { return nil }
        return CGRect(origin: p, size: s)
    }

    private static func valueRaw(_ element: AXUIElement, _ attribute: String) -> Any? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success else { return nil }
        return raw
    }

    private static func point(_ any: Any?) -> CGPoint? {
        guard let any, CFGetTypeID(any as CFTypeRef) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(any as! AXValue, .cgPoint, &p) ? p : nil
    }

    private static func size(_ any: Any?) -> CGSize? {
        guard let any, CFGetTypeID(any as CFTypeRef) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(any as! AXValue, .cgSize, &s) ? s : nil
    }
}
