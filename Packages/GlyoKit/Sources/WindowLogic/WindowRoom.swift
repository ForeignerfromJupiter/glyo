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

    /// Where the window goes, with y counting up as AppKit does. The same as now when its size stays.
    public static func frame(_ window: CGRect, on screen: CGRect, whole: CGSize) -> CGRect {
        let size = size(on: screen.size, whole: whole)
        guard size != window.size else { return window }
        // Its top left corner stays, unless a side would be off the screen.
        let x = max(min(window.minX, screen.maxX - size.width), screen.minX), top = min(max(window.maxY, screen.minY + size.height), screen.maxY)
        return CGRect(x: x, y: top - size.height, width: size.width, height: size.height)
    }
}
