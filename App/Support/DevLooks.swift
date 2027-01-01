#if DEBUG
import AppKit
import GlyoModel
import Metal
import QuartzCore

/// The pointer's looks in a window script, always with a pretend hand: the real pointer is never moved.
/// `look fold large thread,clicks wide` (or `none`), `hand X Y`, `sweep X Y SECONDS` (there and back in a wide curve),
/// `hold`, `letgo`, `letgo2` (right button), `steps N`, `sidesteps N` (the wheel), `light NAME X Y W H` (a picture of the light only),
/// `cost NAME` … `costed` (processor time and frames between them).
@MainActor
enum DevLooks {
    private static var cost: (name: String, cpu: Double, cycles: Double, wall: Double, frames: Int, drawing: Double)?
    private static var timer: Timer?, clock: DispatchSourceTimer?
    /// Moves the pretend hand, before each frame.
    private static var hand: (() -> Void)?

    /// Nil: not a command of this.
    static func run(_ command: String, _ app: AppDelegate, folder: URL, word: () -> String) -> Double? {
        let effects = app.looks.effects
        func number() -> Double { Double(word()) ?? 0 }
        let now = ProcessInfo.processInfo.systemUptime, at = effects.pretend ?? CGPoint(x: 600, y: 400)
        // A display that sleeps has no frames. Pictures need some anyway.
        if clock == nil, CGDisplayIsAsleep(CGMainDisplayID()) != 0 {
            // Not a run loop's timer: setting that again each time costs more than a frame does.
            let source = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
            source.schedule(deadline: .now(), repeating: 1 / 120, leeway: .nanoseconds(0))
            source.setEventHandler { MainActor.assumeIsolated { hand?(); if effects.link?.isPaused == false { effects.draw() } } }
            source.resume()
            clock = source
        }
        switch command {
        case "look":
            let arrow = word(), size = word(), on = word(), spot = word()
            app.settings.settings.pointerLook = PointerLook(arrow: PointerArrow(rawValue: arrow), size: PointerSize(rawValue: size) ?? .usual,
                                                            effects: Set(on.split(separator: ",").compactMap { PointerEffect(rawValue: String($0)) }), spotlight: SpotlightSize(rawValue: spot) ?? .medium)
        case "hand":
            effects.pretend = CGPoint(x: number(), y: number())
            effects.press(at: .zero, time: -1)
            _ = effects.letGo(at: CGPoint(x: -1000, y: -1000), time: -1, isSecondary: false)
        case "sweep":
            let to = CGPoint(x: number(), y: number()), seconds = number(), start = now
            timer?.invalidate()
            hand = {
                    let u = min(1, (ProcessInfo.processInfo.systemUptime - start) / seconds), turns = max(1, (seconds / 1.2).rounded())
                    let way = (1 - cos(u * turns * .pi)) / 2
                    effects.pretend = CGPoint(x: at.x + (to.x - at.x) * way, y: at.y + (to.y - at.y) * way + 90 * sin(way * .pi * 2))
                    // Like a real hand: nobody listens to moves while frames are drawn.
                    if effects.hearsMoves { effects.nudge() }
                    if u >= 1 { hand = nil; timer?.invalidate() }
            }
            // With the display awake, the hand needs a clock of its own.
            if clock == nil {
                timer = Timer(timeInterval: 1 / 120, repeats: true) { _ in MainActor.assumeIsolated { hand?() } }
                RunLoop.main.add(timer!, forMode: .common)
            }
            return 0
        case "offscreen": EffectsController.staysOffScreen = true
        case "hold":
            effects.holdsPretended = true
            effects.press(at: at, time: now)
        case "letgo", "letgo2":
            effects.holdsPretended = false
            effects.letGo(at: at, time: now, isSecondary: command == "letgo2")
        // Let go, but a menu kept it to itself.
        case "lost": effects.holdsPretended = false
        case "displays":
            EffectsController.hasNoScreens = word() == "none"
            effects.screensChanged()
        case "steps": effects.turn(up: number(), right: 0, time: now)
        case "sidesteps": effects.turn(up: 0, right: number(), time: now)
        case "light":
            let name = word(), r = CGRect(x: number(), y: number(), width: number(), height: number())
            guard let image = effects.picture(of: r) else { print("no picture of the light"); return 0.05 }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
        case "cost":
            cost = (word(), cpu(), cycles(), now, effects.framesDrawn, effects.drawingTime)
            // The stand-in for the display's clock costs 1% by itself.
            if cost?.name.hasSuffix("idle") == true { clock?.cancel(); clock = nil }
        case "costed":
            guard let c = cost else { return 0 }
            let wall = now - c.wall
            print(String(format: "%@: %.2f%% cpu (%.2f%% in frames) at %.1f GHz, %.0f frames a second, %.0f MB", c.name, (cpu() - c.cpu) / wall * 100, (effects.drawingTime - c.drawing) / wall * 100, (cycles() - c.cycles) / (cpu() - c.cpu) / 1e9, Double(effects.framesDrawn - c.frames) / wall, PerformanceSampler.memoryMB()))
        case "overlays":
            for w in NSApp.windows.filter({ $0.level == .light || $0.level == .ring }) {
                let at = CGPoint(x: w.frame.midX, y: w.frame.midY), hit = NSWindow.windowNumber(at: at, belowWindowWithWindowNumber: 0)
                print("\(w.level == .ring ? "ring" : "overlay") level \(w.level.rawValue) \(w.frame) visible \(w.isVisible) key \(w.canBecomeKey) \(w.isKeyWindow) main \(w.canBecomeMain) clicks go to \(hit == w.windowNumber ? "IT" : "what is under it") all Spaces \(w.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary]))")
            }
            print("windows \(NSApp.windows.count { $0.level == .light && $0.isVisible }) shown, app active \(NSApp.isActive), sees moves \(effects.hearsMoves)")
        case "worn": print("pointers worn \(app.runtime.pointersWorn), trouble \(app.runtime.pointerTrouble.map { "\($0)" } ?? "none")")
        default: return nil
        }
        fflush(stdout)
        return 0.02
    }

    /// A Mac at rest runs slowly, and then the same work is more percent. So: how fast was it?
    private static func cycles() -> Double {
        var u = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &u) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
        return Double(u.ri_cycles)
    }

    private static func cpu() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1_000_000
    }
}

extension EffectsController {
    func nudge() { moved() }

    /// The light as macOS draws it, in points from the main display's top left. With `offscreen` first, no window opens for it.
    func picture(of r: CGRect) -> CGImage? {
        guard let canvas = canvases.first(where: { $0.frame.contains(CGPoint(x: r.midX, y: r.midY)) }), let device = MTLCreateSystemDefaultDevice() else { return nil }
        let k = canvas.scale, w = Int(r.width * k), h = Int(r.height * k)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: d), let queue = device.makeCommandQueue() else { return nil }
        let box = CALayer(), root = canvas.root, was = root.position
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        box.frame = CGRect(x: 0, y: 0, width: w, height: h)
        root.anchorPoint = .zero
        root.transform = CATransform3DMakeScale(k, k, 1)
        root.position = CGPoint(x: (canvas.frame.minX - r.minX) * k, y: CGFloat(h) - (canvas.frame.maxY - r.minY) * k)
        box.addSublayer(root)
        CATransaction.commit()
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, kCARendererMetalCommandQueue: queue])
        renderer.layer = box
        renderer.bounds = box.frame
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        queue.makeCommandBuffer().map { $0.commit(); $0.waitUntilCompleted() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.removeFromSuperlayer()
        root.transform = CATransform3DIdentity
        root.position = was
        CATransaction.commit()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }
}
#endif
