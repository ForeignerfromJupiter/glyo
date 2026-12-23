
// Films the same real wheel clicks twice, side by side: raw, as macOS sends them, and through Glyo's scroll engine.
// scrollstage <folder with page.html and wheel.json> <out.mov>. Records only its own windows and posts no events.
import AppKit
import GestureEmulation
import GlyoModel
import ScreenCaptureKit
import ScrollEngine
import WebKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1]), out = URL(fileURLWithPath: CommandLine.arguments[2])
let wheel = try! JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("wheel.json"))) as! [[Double]]

final class Key: NSWindow { override var canBecomeKey: Bool { true } }

@MainActor final class Stage: NSObject, NSApplicationDelegate, SCRecordingOutputDelegate {
    var windows: [NSWindow] = [], raw: WKWebView!, glyo: WKWebView!
    var engine = ScrollEngine(parameters: .natural), link: CADisplayLink?, began = 0.0, next = 0, residual = 0.0
    var stream: SCStream?, output: SCRecordingOutput?
    let screen = NSScreen.screens.max { $0.frame.width < $1.frame.width }!

    func web(_ x: CGFloat) -> WKWebView {
        let f = screen.frame, w = WKWebView(frame: .zero)
        let win = Key(contentRect: NSRect(x: f.minX + x, y: f.midY - 350, width: 1100, height: 700), styleMask: .borderless, backing: .buffered, defer: false)
        w.loadFileURL(folder.appendingPathComponent("page.html"), allowingReadAccessTo: folder)
        win.contentView = w; win.orderFrontRegardless(); windows.append(win)
        return w
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        let back = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        back.backgroundColor = .black; back.orderFrontRegardless(); windows.append(back)
        raw = web(120); glyo = web(1300)
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            try await Task.sleep(for: .seconds(1.5))
            for w in [raw!, glyo!] { _ = try await w.evaluateJavaScript("scrollTo(0,5200);1") }
            do { try await record() } catch { print("recording failed:", error); exit(1) }
            try await Task.sleep(for: .seconds(1))
            began = CACurrentMediaTime()
            link = glyo.displayLink(target: self, selector: #selector(step)); link!.add(to: .main, forMode: .common)
            try await Task.sleep(for: .seconds(15))
            for (name, w) in [("raw", raw!), ("glyo", glyo!)] { print(name, "ends at", try await w.evaluateJavaScript("Math.round(scrollY)") as? Int ?? -1) }
            try await stream?.stopCapture(); try await Task.sleep(for: .seconds(1)); print("done"); exit(0)
        }
    }

    func send(_ e: CGEvent, to w: WKWebView) {
        let win = w.window!, f = win.frame, top = NSScreen.screens[0].frame.maxY
        e.location = CGPoint(x: f.midX, y: top - f.midY)
        for field in [91, 92] { e.setIntegerValueField(CGEventField(rawValue: UInt32(field))!, value: Int64(win.windowNumber)) }
        if let ns = NSEvent(cgEvent: e) { w.scrollWheel(with: ns) }
    }

    @objc func step(_ l: CADisplayLink) {
        let now = CACurrentMediaTime() - began
        while next < wheel.count, wheel[next][0] <= now {
            let t = wheel[next]; next += 1
            // The wheel was turned the other way round: the same clicks, moving down first.
            let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(-t[1]), wheel2: 0, wheel3: 0)!
            e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
            e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -t[2])
            e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(-t[3]))
            send(e, to: raw)
            engine.tick(axis: .vertical, lines: t[1] > 0 ? -1 : 1, at: began + t[0])
        }
        let o = engine.frame(at: l.targetTimestamp)
        for case let frame? in [o.first, o.second] {
            residual += frame.deltaY; let px = residual.rounded(.towardZero); residual -= px
            if let e = ScrollGestureEvents.scrollWheel(deltaX: 0, deltaY: frame.deltaY, pointX: 0, pointY: Int32(px), scrollPhase: frame.scrollPhase, momentumPhase: frame.momentumPhase, location: .zero, flags: []) { send(e, to: glyo) }
        }
    }

    func record() async throws {
        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! CGDirectDisplayID
        let filter = SCContentFilter(display: c.displays.first { $0.displayID == id }!, including: c.applications.filter { $0.processID == getpid() }, exceptingWindows: [])
        let g = SCStreamConfiguration(); g.width = Int(screen.frame.width * 2); g.height = Int(screen.frame.height * 2)
        g.minimumFrameInterval = CMTime(value: 1, timescale: 60); g.showsCursor = false; g.queueDepth = 8
        let s = SCStream(filter: filter, configuration: g, delegate: nil), r = SCRecordingOutputConfiguration()
        r.outputURL = out; r.videoCodecType = .h264; r.outputFileType = .mov
        output = SCRecordingOutput(configuration: r, delegate: self); try s.addRecordingOutput(output!); try await s.startCapture(); stream = s
    }
}
MainActor.assumeIsolated {
    let app = NSApplication.shared, stage = Stage()
    app.delegate = stage; app.setActivationPolicy(.regular)
    withExtendedLifetime(stage) { app.run() }
}
