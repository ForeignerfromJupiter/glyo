#if DEBUG
import AppKit
import CoreGraphics
import os

/// Developer-only: `-GlideDrive "center click 3 sleep 0.8 ring 1 8 108 click 0"` replays pointer and key input
/// from inside Glide (which has permission to post events), so features like the action ring can be checked end
/// to end. The events are untagged, so Glide's own tap treats them like real input. Debug builds only.
///
/// Commands: `center` (middle of the main screen), `move X Y` (top-left coordinates), `click B` (0 left, 1 right,
/// 2+ other), `key CODE FLAGS`, `ring SLOT COUNT RADIUS` (move to that bubble around the last origin), `home`,
/// `sleep SECONDS`, `mark TEXT` (logs a line).
enum DevDriver {
    private static let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glide", category: "drive")

    static func run(_ script: String) {
        let words = script.split(separator: " ").map(String.init)
        let screen = NSScreen.main?.frame ?? .zero
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        // Cocoa (bottom-left) to CoreGraphics (top-left).
        let mid = CGPoint(x: screen.midX, y: primaryHeight - screen.midY)
        Thread.detachNewThread {
            let src = CGEventSource(stateID: .hidSystemState)
            var pos = CGEvent(source: nil)?.location ?? .zero
            var origin = pos
            func post(_ e: CGEvent?) { e?.post(tap: .cghidEventTap) }
            func moveTo(_ p: CGPoint, steps: Int = 14) {
                let start = pos
                for i in 1...steps {
                    let t = Double(i) / Double(steps)
                    let q = CGPoint(x: start.x + (p.x - start.x) * t, y: start.y + (p.y - start.y) * t)
                    post(CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: q, mouseButton: .left))
                    usleep(12_000)
                }
                pos = p
            }
            var a = words
            while !a.isEmpty {
                let c = a.removeFirst()
                switch c {
                case "center": moveTo(mid); origin = pos
                case "move":
                    let x = Double(a.removeFirst()) ?? 0, y = Double(a.removeFirst()) ?? 0
                    moveTo(CGPoint(x: x, y: y)); origin = pos
                case "click":
                    let b = Int(a.removeFirst()) ?? 0
                    let types: [CGEventType] = b == 0 ? [.leftMouseDown, .leftMouseUp]
                        : b == 1 ? [.rightMouseDown, .rightMouseUp] : [.otherMouseDown, .otherMouseUp]
                    for t in types {
                        let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: pos,
                                        mouseButton: CGMouseButton(rawValue: UInt32(b)) ?? .center)
                        e?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(b))
                        post(e)
                        usleep(70_000)
                    }
                case "key":
                    let code = UInt16(a.removeFirst()) ?? 0, flags = UInt64(a.removeFirst()) ?? 0
                    for down in [true, false] {
                        let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
                        e?.flags = CGEventFlags(rawValue: flags)
                        post(e)
                        usleep(30_000)
                    }
                case "ring":
                    let slot = Double(a.removeFirst()) ?? 0, count = Double(a.removeFirst()) ?? 8, r = Double(a.removeFirst()) ?? 108
                    let angle = 2 * Double.pi * slot / count
                    moveTo(CGPoint(x: origin.x + r * sin(angle), y: origin.y - r * cos(angle)), steps: 16)
                case "home": moveTo(origin)
                case "sleep": usleep(UInt32((Double(a.removeFirst()) ?? 0) * 1_000_000))
                case "mark": log.notice("mark \(a.isEmpty ? "" : a.removeFirst(), privacy: .public)")
                default: log.error("unknown drive command \(c, privacy: .public)")
                }
            }
            log.notice("drive finished")
        }
    }
}
#endif
