#if DEBUG
import AppKit
import GlyoModel

/// Developer-only: `-GlyoDemoRing "wait 1 open to 6 1.0 0.5 wait 1 pick"` plays the real action ring for a screen
/// recording. It moves the pointer without posting any events, so it needs no permission and no mouse. Glyo starts
/// in safe mode, without its alert, so nothing is ever written to the mouse or shared with the installed Glyo.
///
/// Steps: `wait SECONDS`, `open` (over the pointer), `to SLOT RADIUS SECONDS` (glide to that bubble; radius 1 is the
/// bubble itself, 0 the middle), `pick` (let go), `quit`. `-GlyoDemoApps` lists the app paths in the ring, split by `:`.
/// For the settings window (with `-GlyoOpenSettings <Page>`): `window X Y` puts its top-left corner there, then
/// `at X Y SECONDS` glides to a point in it, `click` presses it, and `drag DX DY SECONDS` drags from there.
@MainActor
enum DevDemo {
    static var script: String? { UserDefaults.standard.string(forKey: "GlyoDemoRing") }

    static func runIfAsked(_ ring: RingController) {
        guard let script else { return }
        let apps = (UserDefaults.standard.string(forKey: "GlyoDemoApps") ?? "").split(separator: ":").map(String.init)
        let config = ActionRingConfig.default.seedingApps(apps)
        let steps = script.split(separator: " ").map(String.init)
        Task { @MainActor in
            var a = steps
            var origin = NSEvent.mouseLocation
            func number() -> Double { a.isEmpty ? 0 : Double(a.removeFirst()) ?? 0 }
            while !a.isEmpty {
                switch a.removeFirst() {
                case "wait": try? await Task.sleep(for: .seconds(number()))
                case "open":
                    origin = NSEvent.mouseLocation
                    ring.open(config, at: origin, revealNow: true)
                case "to":
                    let angle = 2 * Double.pi * number() / Double(config.slots.count)
                    let r = number() * config.size.radius, seconds = number()
                    await glide(to: NSPoint(x: origin.x + r * sin(angle), y: origin.y + r * cos(angle)), seconds: seconds)
                case "pick": ring.pickForDemo()
                case "quit": NSApp.terminate(nil)
                case "window":
                    let top = NSScreen.screens.first?.frame.maxY ?? 0
                    let x = number(), y = number()
                    settings?.setFrameTopLeftPoint(NSPoint(x: x, y: top - y))
                    NSApp.activate(ignoringOtherApps: true)
                    settings?.makeKeyAndOrderFront(nil)
                case "at":
                    let f = settings?.frame ?? .zero, x = number(), y = number()
                    await glide(to: NSPoint(x: f.minX + x, y: f.maxY - y), seconds: number())
                case "click":
                    mouse(.leftMouseDown)
                    try? await Task.sleep(for: .milliseconds(90))
                    mouse(.leftMouseUp)
                case "drag":
                    let from = NSEvent.mouseLocation, dx = number(), dy = number(), seconds = number()
                    mouse(.leftMouseDown)
                    await glide(to: NSPoint(x: from.x + dx, y: from.y - dy), seconds: seconds) { mouse(.leftMouseDragged) }
                    mouse(.leftMouseUp)
                default: break
                }
            }
        }
    }

    private static var settings: NSWindow? {
        NSApp.windows.filter { $0.isVisible && !($0 is NSPanel) }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// Hands Glyo's own window a mouse event through its own queue. Nothing is posted to the system.
    private static func mouse(_ type: NSEvent.EventType) {
        guard let window = settings else { return }
        let p = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) {
            NSApp.postEvent(e, atStart: false)
        }
    }

    private static func glide(to end: NSPoint, seconds: Double, each: () -> Void = {}) async {
        let start = NSEvent.mouseLocation, top = NSScreen.screens.first?.frame.maxY ?? 0
        let began = CACurrentMediaTime()
        while true {
            let t = min(1, (CACurrentMediaTime() - began) / max(seconds, 0.01)), e = t * t * (3 - 2 * t)
            CGWarpMouseCursorPosition(CGPoint(x: start.x + (end.x - start.x) * e, y: top - (start.y + (end.y - start.y) * e)))
            each()
            if t >= 1 { return }
            try? await Task.sleep(for: .milliseconds(8))
        }
    }
}
#endif
