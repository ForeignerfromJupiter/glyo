import AppKit
import PointerEffects

/// One display's share of the light around the pointer: layers in a window nobody can click. macOS moves and blends
/// them on the graphics chip, so a frame here is only a few numbers.
@MainActor
final class EffectsCanvas {
    /// On AppKit's plane, where y goes up.
    private let screenFrame: CGRect
    /// This display on the Mac's plane, y going down.
    let frame: CGRect
    let scale: Double
    let root = CALayer()

    private lazy var thread = ThreadLayers(in: layer(above: .thread), scale: scale)
    private lazy var spotlight = layer(above: .spotlight)
    /// The eight lines, fixed on a layer of no size: only that one moves with the pointer.
    private lazy var lines: CALayer = makeLines()
    private lazy var glow = picture(.glow, CGSize(width: 54, height: 54)) { EffectsArt.glow($0, CGPoint(x: 27, y: 27), radius: EffectsArt.glowRadius, opacity: EffectsArt.glowOpacity) }
    private lazy var drag = DragLayers(in: layer(above: .drag))
    private lazy var mark = picture(.mark, CGSize(width: 36, height: 36)) { EffectsArt.drop($0, CGPoint(x: 18, y: 18), radius: 15, opacity: 1) }
    private lazy var wheel = layer(above: .wheel)
    private lazy var waves = layer(above: .waves)
    /// Which way its window stands. Nil: not drawn yet.
    private var wheelDrawn: Bool?
    /// On it. Only these move, so nothing is drawn again while it turns.
    private lazy var ribs = (0..<EffectsArt.ribCount).map { _ in
        let rib = CALayer()
        rib.backgroundColor = EffectsArt.light(0.8, 1)
        wheel.addSublayer(rib)
        return rib
    }
    private var hole: Hole?
    /// The pool of light and the dark around it, on a layer of no size that moves with the pointer.
    private struct Hole {
        let box = CALayer(), light = CALayer(), dark = (0..<4).map { _ in CALayer() }
        /// For a display that the pool of light isn't on.
        let flat = CALayer()
        var side = 0.0
    }
    private var leaving = 0
    /// What was shown, so that nothing is touched that isn't used.
    private var shown = PointerScene()

    /// From the bottom up.
    private enum Level: Double { case spotlight, lines, glow, thread, waves, drag, mark, wheel }

    init(screen: NSScreen, top: CGFloat) {
        screenFrame = screen.frame
        frame = CGRect(x: screen.frame.minX, y: top - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
        scale = screen.backingScaleFactor
        root.masksToBounds = true
        root.frame = CGRect(origin: .zero, size: frame.size)
    }

    private lazy var window: NSPanel = {
        let window = LightPanel(contentRect: screenFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.animationBehavior = .none
        window.isExcludedFromWindowsMenu = true
        // Over menus, the Dock and full-screen apps, on every Space. It isn't in the window list or Mission Control.
        window.level = .light
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.setAccessibilityElement(false)
        let view = NSView(frame: CGRect(origin: .zero, size: screenFrame.size))
        view.layer = root
        view.wantsLayer = true
        window.contentView = view
        return window
    }()

    private(set) var isOpen = false

    func open() {
        guard !isOpen else { return }
        isOpen = true
        #if DEBUG
        if EffectsController.staysOffScreen { return }
        #endif
        window.orderFrontRegardless()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        #if DEBUG
        if EffectsController.staysOffScreen { return }
        #endif
        window.orderOut(nil)
    }

    /// Something of it is on, or still on its way out.
    var isInUse: Bool { !shown.isEmpty || leaving > 0 }

    // MARK: One frame

    func show(_ whole: PointerScene) {
        let scene = whole.on(frame)
        guard scene != shown else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tip = place(scene.tip)

        if scene.spotlight != nil || shown.spotlight != nil { show(scene.spotlight, at: tip) }

        if scene.lines != nil || shown.lines != nil { showLines(scene.lines, at: tip) }

        if scene.glows || shown.glows {
            glow.isHidden = !scene.glows
            glow.position = CGPoint(x: tip.x + 5, y: tip.y - 9)
        }
        if scene.thread != nil || shown.thread != nil {
            thread.show(scene.thread.map { .init(points: $0.points.map(place), width: $0.width, opacity: $0.opacity) })
        }
        if scene.mark != nil || shown.mark != nil {
            mark.isHidden = scene.mark == nil
            if let m = scene.mark {
                mark.position = tip
                mark.opacity = Float(m.opacity)
                mark.transform = CATransform3DMakeScale(m.radius / 15, m.radius / 15, 1)
            }
            drag.show(scene.mark.flatMap { EffectsArt.tether(from: place($0.from), to: tip, radius: $0.radius) }, opacity: scene.mark?.opacity ?? 0)
        }
        if scene.wheel != nil || shown.wheel != nil { show(scene.wheel) }
        shown = scene
    }

    /// Leaves by itself: macOS plays it, no frame of Glyo's is needed.
    func send(_ wave: PointerWave, isCalm: Bool) {
        let at = place(wave.middle), steps = (0...24).map { Double($0) / 24 }
        func keys(_ path: String, _ values: [Any]) -> CAKeyframeAnimation {
            let a = CAKeyframeAnimation(keyPath: path)
            a.values = values
            a.duration = PointerWave.seconds
            a.beginTime = CACurrentMediaTime() + wave.delay
            a.fillMode = .both
            a.isRemovedOnCompletion = false
            return a
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let box = CALayer()
        box.position = at
        box.opacity = 0
        waves.addSublayer(box)
        if isCalm {
            let still = CALayer()
            still.contents = mark.contents
            still.bounds = mark.bounds
            box.addSublayer(still)
            box.add(keys("opacity", steps.map { 1 - $0 }), forKey: nil)
        } else {
            let radii = steps.map(PointerWave.radius), to = PointerWave.to, side = 2 * (to + 1)
            let light = CALayer()
            light.contents = EffectsArt.image(CGSize(width: side, height: side), scale: scale) {
                EffectsArt.wave($0, CGPoint(x: side / 2, y: side / 2), radius: to, band: PointerWave.band, opacity: 1, edge: false)
            }
            light.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            box.addSublayer(light)
            light.add(keys("transform.scale", radii.map { $0 / to }), forKey: nil)
            for (width, color) in [(EffectsArt.waveEdge.white, EffectsArt.white(0.55)), (EffectsArt.waveEdge.light, EffectsArt.light(1, 1))] {
                let ring = CAShapeLayer()
                ring.contentsScale = scale
                ring.fillColor = nil
                ring.strokeColor = color
                ring.lineWidth = width
                box.addSublayer(ring)
                ring.add(keys("path", radii.map { CGPath(ellipseIn: CGRect(x: -$0, y: -$0, width: 2 * $0, height: 2 * $0), transform: nil) }), forKey: nil)
            }
            box.add(keys("opacity", steps.map(PointerWave.opacity)), forKey: nil)
        }
        CATransaction.commit()
        leaving += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + wave.delay + PointerWave.seconds) { [weak self] in
            box.removeFromSuperlayer()
            self?.leaving -= 1
        }
    }

    // MARK: Parts

    /// Onto this display's layers, where y goes up: a flipped layer would turn its pictures upside down too.
    private func place(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - frame.minX, y: frame.maxY - p.y) }

    private func layer(above level: Level) -> CALayer {
        let l = CALayer()
        l.zPosition = level.rawValue
        l.contentsScale = scale
        root.addSublayer(l)
        return l
    }

    private func picture(_ level: Level, _ size: CGSize, draw: (CGContext) -> Void) -> CALayer {
        let l = layer(above: level)
        l.bounds = CGRect(origin: .zero, size: size)
        l.contents = EffectsArt.image(size, scale: scale, draw: draw)
        l.isHidden = true
        return l
    }

    private func show(_ wheel: PointerScene.Wheel?) {
        self.wheel.isHidden = wheel == nil
        guard let wheel else { return }
        if wheelDrawn != wheel.isSideways {
            let size = CGSize(width: 70, height: 70)
            self.wheel.bounds = CGRect(origin: .zero, size: size)
            self.wheel.contents = EffectsArt.image(size, scale: scale) { [scale] c in
                c.translateBy(x: 35, y: 35)
                EffectsArt.wheel(c, turn: nil, isSideways: wheel.isSideways, deviceScale: scale)
            }
            wheelDrawn = wheel.isSideways
        }
        for (layer, rib) in zip(ribs, EffectsArt.ribs(turn: wheel.turn)) {
            layer.isHidden = rib == nil
            guard let rib else { continue }
            let long = 2 * rib.half + rib.thick
            layer.bounds = CGRect(x: 0, y: 0, width: wheel.isSideways ? rib.thick : long, height: wheel.isSideways ? long : rib.thick)
            layer.cornerRadius = rib.thick / 2
            layer.opacity = Float(rib.opacity)
            layer.position = wheel.isSideways ? CGPoint(x: 35 + rib.at, y: 35) : CGPoint(x: 35, y: 35 - rib.at)
        }
        self.wheel.position = place(wheel.middle)
        self.wheel.opacity = Float(wheel.opacity)
    }

    /// On whole pixels, so that fine lines stay fine, and nothing shows between the pool of light and the dark around it.
    private func whole(_ v: Double) -> Double { (v * scale).rounded() / scale }

    private func makeLines() -> CALayer {
        let holder = layer(above: .lines), gap = EffectsArt.lineGap, far = max(frame.width, frame.height)
        for i in 0..<8 {
            let stroke = EffectsArt.lineStrokes[i / 4], arm = i % 4, l = CAGradientLayer(), w = stroke.width
            l.colors = [stroke.color.copy(alpha: 0)!, stroke.color]
            l.locations = [0, NSNumber(value: EffectsArt.lineFade / far)]
            // From the tip outwards: left, right, down, up. They run on past the display.
            (l.startPoint, l.endPoint) = [(CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 0.5)), (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)),
                                          (CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0)), (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1))][arm]
            l.frame = [CGRect(x: -gap - far, y: -w / 2, width: far, height: w), CGRect(x: gap, y: -w / 2, width: far, height: w),
                       CGRect(x: -w / 2, y: -gap - far, width: w, height: far), CGRect(x: -w / 2, y: gap, width: w, height: far)][arm]
            holder.addSublayer(l)
        }
        return holder
    }

    private func showLines(_ clear: Double?, at tip: CGPoint) {
        lines.isHidden = clear == nil
        guard let clear else { return }
        lines.opacity = Float(clear)
        lines.position = CGPoint(x: whole(tip.x), y: whole(tip.y))
    }

    /// The pool of light is one picture that grows and shrinks; flat dark fills the rest.
    private func show(_ light: PointerScene.Spotlight?, at tip: CGPoint) {
        spotlight.isHidden = light == nil
        guard let light else {
            hole = nil
            spotlight.sublayers = nil
            return
        }
        var hole = hole ?? makeHole()
        spotlight.opacity = Float(light.opacity)
        hole.flat.isHidden = light.radius > 0
        hole.box.isHidden = light.radius == 0
        if light.radius > 0 {
            let half = whole(light.radius * PointerScene.Spotlight.softness)
            if hole.side != 2 * half {
                hole.side = 2 * half
                let pool = CGRect(x: -half, y: -half, width: 2 * half, height: 2 * half), far = max(frame.width, frame.height).rounded(.up) + 2 * half
                hole.light.frame = pool
                for (layer, piece) in zip(hole.dark, CGRect(x: -far, y: -far, width: 2 * far, height: 2 * far).around(pool)) { layer.frame = piece }
            }
            hole.box.position = CGPoint(x: whole(tip.x), y: whole(tip.y))
        }
        self.hole = hole
    }

    private func makeHole() -> Hole {
        let hole = Hole(), size = CGSize(width: 480, height: 480)
        // Soft everywhere, so one size does for all.
        hole.light.contents = EffectsArt.image(size, scale: 1) { EffectsArt.spotlight($0, CGPoint(x: 240, y: 240), radius: 240 / PointerScene.Spotlight.softness) }
        hole.light.minificationFilter = .trilinear
        for dark in hole.dark + [hole.flat] { dark.backgroundColor = EffectsArt.darkness(EffectsArt.dark) }
        hole.flat.frame = CGRect(origin: .zero, size: frame.size)
        for part in [hole.light] + hole.dark { hole.box.addSublayer(part) }
        spotlight.addSublayer(hole.box)
        spotlight.addSublayer(hole.flat)
        return hole
    }
}

/// The rope: its soft light, its body and a bright core. Each is a run of colour seen through a ribbon.
@MainActor
private final class ThreadLayers {
    private struct Band {
        let color = CAGradientLayer()
        let ribbons: [CAShapeLayer]
        let times: [Double]
        let head: Double
    }
    private let box: CALayer
    private var bands: [Band] = []

    init(in box: CALayer, scale: Double) {
        self.box = box
        func band(_ ribbons: [(times: Double, opacity: Double)], head: Double, _ color: (Double, Double) -> CGColor) {
            let holder = CALayer()
            let shapes = ribbons.map { r in
                let s = CAShapeLayer()
                s.contentsScale = scale
                s.fillColor = CGColor(gray: 0, alpha: r.opacity)
                holder.addSublayer(s)
                return s
            }
            let b = Band(ribbons: shapes, times: ribbons.map(\.times), head: head)
            b.color.colors = EffectsArt.threadFade.map { color($0.0, $0.1) }
            b.color.locations = EffectsArt.threadFade.map { NSNumber(value: $0.0) }
            b.color.mask = shapes.count == 1 ? shapes[0] : holder
            box.addSublayer(b.color)
            bands.append(b)
        }
        band(EffectsArt.threadSoft.map { ($0.0, $0.1) }, head: 0) { _, clear in EffectsArt.light(1, clear) }
        band([(1, 1)], head: EffectsArt.threadHead) { t, clear in EffectsArt.light(0.35 + 0.65 * t, clear) }
        band([(EffectsArt.threadCore, 1)], head: EffectsArt.threadHead) { t, clear in EffectsArt.white(0.5 * clear * (1 - t)) }
    }

    func show(_ thread: PointerScene.Thread?) {
        box.isHidden = thread == nil
        guard let thread, let first = thread.points.first, let last = thread.points.last else { return }
        box.opacity = Float(thread.opacity)
        let xs = thread.points.map(\.x), ys = thread.points.map(\.y), room = thread.width * 2.2
        let r = CGRect(x: xs.min()! - room, y: ys.min()! - room, width: xs.max()! - xs.min()! + 2 * room, height: ys.max()! - ys.min()! + 2 * room)
        let points = thread.points.map { CGPoint(x: $0.x - r.minX, y: $0.y - r.minY) }
        func unit(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - r.minX) / r.width, y: (p.y - r.minY) / r.height) }
        for band in bands {
            band.color.frame = r
            band.color.startPoint = unit(first)
            band.color.endPoint = unit(last)
            for (shape, times) in zip(band.ribbons, band.times) {
                shape.path = EffectsArt.ribbon(points, width: thread.width * times, head: band.head)
            }
        }
    }
}

/// The line of a drag, back to where the button was pressed.
@MainActor
private final class DragLayers {
    private let box: CALayer
    private let lines: [CAShapeLayer], dots: [CAShapeLayer]

    init(in box: CALayer) {
        self.box = box
        func make(_ color: CGColor, _ width: Double) -> CAShapeLayer {
            let l = CAShapeLayer()
            l.contentsScale = box.contentsScale
            if width > 0 { l.strokeColor = color; l.lineWidth = width; l.fillColor = nil } else { l.fillColor = color }
            box.addSublayer(l)
            return l
        }
        // The white edge lies under both.
        let edge = make(EffectsArt.white(0.7), 4), edgeDot = make(EffectsArt.white(0.7), 0), line = make(EffectsArt.light(1, 1), 1.8), dot = make(EffectsArt.light(1, 1), 0)
        (lines, dots) = ([edge, line], [edgeDot, dot])
    }

    func show(_ tether: (line: CGPath, dots: (white: CGPath, light: CGPath), opacity: Double)?, opacity: Double) {
        box.isHidden = tether == nil
        guard let tether else { return }
        box.opacity = Float(tether.opacity * opacity)
        lines.forEach { $0.path = tether.line }
        dots[0].path = tether.dots.white
        dots[1].path = tether.dots.light
    }
}

extension NSWindow.Level {
    /// The light around the pointer, with the spotlight's dark.
    static let light = screenSaver
    /// The ring is always above the dark, fully bright.
    static let ring = NSWindow.Level(rawValue: light.rawValue + 1)
}

/// Nothing in it can be clicked or typed into, so it never takes the keyboard from anyone.
private final class LightPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
