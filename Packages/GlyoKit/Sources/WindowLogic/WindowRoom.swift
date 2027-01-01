import Foundation

/// How big the window is on a screen. It has one size, and only gets smaller where that doesn't fit: a 13-inch MacBook with
/// large text has 1024 by about 550 points between the menu bar and the Dock.
public enum WindowRoom {
    /// Below this nothing is left to see. No Mac display is this small.
    public static let least = CGSize(width: 640, height: 400)

    /// - Parameters:
    ///   - screen: what's free between the menu bar and the Dock.
    ///   - whole: the size the window has anywhere else.
    public static func size(on screen: CGSize, whole: CGSize) -> CGSize {
        CGSize(width: min(whole.width, max(screen.width.rounded(.down), least.width)), height: min(whole.height, max(screen.height.rounded(.down), least.height)))
    }

    public struct Screen: Equatable, Sendable {
        public var frame: CGRect
        /// Without the menu bar and the Dock.
        public var visible: CGRect
        public init(frame: CGRect, visible: CGRect) { (self.frame, self.visible) = (frame, visible) }
    }

    /// Where the window goes when it opens, lands on another display, or the displays change.
    /// - Parameters:
    ///   - main: where it goes if the display it was on is gone.
    public static func frame(_ window: CGRect, among screens: [Screen], main: Screen, whole: CGSize) -> CGRect {
        let fitted = screen(of: window, among: screens).map { frame(window, on: $0.visible, whole: whole) }
        if let fitted, screens.contains(where: { canBeMoved(fitted, on: $0.visible) }) { return fitted }
        let size = size(on: main.visible.size, whole: whole)
        return CGRect(x: (main.visible.midX - size.width / 2).rounded(), y: (main.visible.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    /// The display with most of the window on it, as AppKit has it. Nil: it's on none.
    static func screen(of window: CGRect, among screens: [Screen]) -> Screen? {
        func area(_ s: Screen) -> Double { let both = s.frame.intersection(window); return both.isNull ? 0 : both.width * both.height }
        return screens.max { area($0) < area($1) }.flatMap { area($0) > 0 ? $0 : nil }
    }

    /// Enough of its top is there to see it and to drag it.
    private static func canBeMoved(_ window: CGRect, on screen: CGRect) -> Bool {
        let top = screen.intersection(CGRect(x: window.minX, y: window.maxY - 52, width: window.width, height: 52))
        return !top.isNull && top.width >= 80 && top.height >= 20
    }

    /// On one display, with y counting up as AppKit does. The same as now when its size stays.
    public static func frame(_ window: CGRect, on screen: CGRect, whole: CGSize) -> CGRect {
        let size = size(on: screen.size, whole: whole)
        guard size != window.size else { return window }
        // Its top left corner stays, unless a side would be off the screen.
        let x = max(min(window.minX, screen.maxX - size.width), screen.minX), top = min(max(window.maxY, screen.minY + size.height), screen.maxY)
        return CGRect(x: x, y: top - size.height, width: size.width, height: size.height)
    }
}
