#if DEBUG
import AppKit
import GlyoModel

/// Developer-only: `-GlyoDemoRing "wait 1 open to 6 1.0 0.5 wait 1 pick"` plays the real action ring for a screen
/// recording. It moves the pointer without posting any events, so it needs no permission and no mouse. Glyo starts
/// paused and shows no windows in this mode, so it never touches the mouse or the installed Glyo.
///
/// Steps: `wait SECONDS`, `open` (over the pointer), `to SLOT RADIUS SECONDS` (glide to that bubble; radius 1 is the
/// bubble itself, 0 the middle), `pick` (let go), `quit`. `-GlyoDemoApps` lists the app paths in the ring, split by `:`.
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
                default: break
                }
            }
        }
    }

    private static func glide(to end: NSPoint, seconds: Double) async {
        let start = NSEvent.mouseLocation, top = NSScreen.screens.first?.frame.maxY ?? 0
        let began = CACurrentMediaTime()
        while true {
            let t = min(1, (CACurrentMediaTime() - began) / max(seconds, 0.01)), e = t * t * (3 - 2 * t)
            CGWarpMouseCursorPosition(CGPoint(x: start.x + (end.x - start.x) * e, y: top - (start.y + (end.y - start.y) * e)))
            if t >= 1 { return }
            try? await Task.sleep(for: .milliseconds(8))
        }
    }
}
#endif
