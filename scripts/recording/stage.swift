
import AppKit
import ScreenCaptureKit
import WebKit
// Usage: stage <page.html, or - for an empty stage> <out.mov> <seconds> <other bundle ids, comma separated>
let args = CommandLine.arguments
final class Rec: NSObject, SCRecordingOutputDelegate, SCStreamDelegate, NSApplicationDelegate {
    var windows: [NSWindow] = []; var stream: SCStream?; var output: SCRecordingOutput?
    let screen = NSScreen.screens[1]
    func applicationDidFinishLaunching(_ n: Notification) {
        let f = screen.frame
        let back = NSWindow(contentRect: f, styleMask: .borderless, backing: .buffered, defer: false)
        let v = NSView(frame: NSRect(origin: .zero, size: f.size)); v.wantsLayer = true
        v.layer!.backgroundColor = NSColor(srgbRed: 0.545, green: 0.518, blue: 0.93, alpha: 1).cgColor
        back.contentView = v; back.orderFrontRegardless()
        windows = [back]
        if args[1] == "-" {
            // Empty stage, for Glyo's settings window: let Glyo come to the front.
            NSApp.activate(ignoringOtherApps: true)
            for id in args[4].split(separator: ",") { NSApp.yieldActivation(toApplicationWithBundleIdentifier: String(id)) }
            record(); return
        }
        let w: CGFloat = 900, h: CGFloat = 640
        final class Key: NSWindow { override var canBecomeKey: Bool { true } }
        let win = Key(contentRect: NSRect(x: 2843 - w/2, y: 445 - h/2, width: w, height: h), styleMask: .borderless, backing: .buffered, defer: false)
        win.isOpaque = false; win.backgroundColor = .clear; win.hasShadow = true
        let web = WKWebView(frame: .zero); let url = URL(fileURLWithPath: args[1]); web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        web.wantsLayer = true; web.layer!.cornerRadius = 14; web.layer!.masksToBounds = true; win.contentView = web; win.makeKeyAndOrderFront(nil); windows = [back, win]
        NSApp.activate(ignoringOtherApps: true)
        CGWarpMouseCursorPosition(CGPoint(x: 2843, y: 537 + 92))
        record()
    }
    func record() {
        Task { @MainActor in
            try await Task.sleep(for: .seconds(1.2))
            do { try await start() } catch { print("record error", error); exit(1) }
            print("recording"); fflush(stdout)
            try await Task.sleep(for: .seconds(Double(args[3])!))
            try await stream?.stopCapture(); try await Task.sleep(for: .seconds(1)); print("done"); exit(0)
        }
    }
    @MainActor func start() async throws {
        let ids = Set(args[4].split(separator: ",").map(String.init))
        func allowed() async throws -> (SCDisplay, [SCRunningApplication]) {
            let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            return (c.displays.first { $0.displayID == (NSScreen.screens[1].deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! CGDirectDisplayID) }!, c.applications.filter { ids.contains($0.bundleIdentifier) || $0.processID == getpid() })
        }
        let (display, apps) = try await allowed()
        let filter = SCContentFilter(display: display, including: apps, exceptingWindows: [])
        let c = SCStreamConfiguration(); c.width = Int(screen.frame.width * 2); c.height = Int(screen.frame.height * 2)
        c.minimumFrameInterval = CMTime(value: 1, timescale: 60); c.showsCursor = true; c.capturesAudio = false; c.queueDepth = 8
        let s = SCStream(filter: filter, configuration: c, delegate: self)
        let r = SCRecordingOutputConfiguration(); r.outputURL = URL(fileURLWithPath: args[2]); r.videoCodecType = .h264; r.outputFileType = .mov
        output = SCRecordingOutput(configuration: r, delegate: self); try s.addRecordingOutput(output!)
        try await s.startCapture(); stream = s
        Task { @MainActor in
            var seen: [String: SCRunningApplication] = [:]; for a in apps { seen[a.bundleIdentifier] = a }
            while true {
                try await Task.sleep(for: .milliseconds(30))
                guard let (d, now) = try? await allowed() else { print("list failed, trying again"); continue }
                let before = seen.count; for a in now where seen[a.bundleIdentifier] == nil { seen[a.bundleIdentifier] = a }
                if seen.count != before { print("now recording:", now.map { $0.applicationName }); do { try await s.updateContentFilter(SCContentFilter(display: d, including: Array(seen.values), exceptingWindows: [])) } catch { print("filter", error) } }
            }
        }
    }
    func recordingOutput(_ o: SCRecordingOutput, didFailWithError e: Error) { print("failed", e) }
}
let app = NSApplication.shared; let d = Rec(); app.delegate = d; app.setActivationPolicy(.regular); app.run()
