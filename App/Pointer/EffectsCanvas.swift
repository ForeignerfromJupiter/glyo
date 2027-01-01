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
    private lazy var lines: [CAGradientLayer] = makeLines()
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
    private var hole: (layer: CALayer, radius: Double, dark: [CALayer])?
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
        window.level = .screenSaver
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

    func show(_ scene: PointerScene) {
        guard scene != shown else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tip = place(scene.tip), isHere = frame.contains(scene.tip)

        if scene.spotlight != nil || shown.spotlight != nil { show(scene.spotlight, at: tip) }

        let clear = isHere ? scene.lines : nil
        if clear != nil || shown.lines != nil { showLines(clear, at: tip) }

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
        shown.lines = clear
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

    private func makeLines() -> [CAGradientLayer] {
        let holder = layer(above: .lines)
        return (0..<8).map { i in
            let stroke = EffectsArt.lineStrokes[i / 4], arm = i % 4, l = CAGradientLayer()
            l.colors = [stroke.color.copy(alpha: 0)!, stroke.color]
            // From the tip outwards: left, right, down, up.
            (l.startPoint, l.endPoint) = [(CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 0.5)), (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)),
                                          (CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0)), (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1))][arm]
            holder.addSublayer(l)
            return l
        }
    }

    private func showLines(_ clear: Double?, at tip: CGPoint) {
        lines[0].superlayer?.isHidden = clear == nil
        guard let clear else { return }
        lines[0].superlayer?.opacity = Float(clear)
        // On whole pixels, so that they stay fine.
        let x = (tip.x * scale).rounded() / scale, y = (tip.y * scale).rounded() / scale, gap = EffectsArt.lineGap
        for (i, l) in lines.enumerated() {
            let w = EffectsArt.lineStrokes[i / 4].width
            let length = [x, frame.width - x, y, frame.height - y][i % 4] - gap
            l.isHidden = length <= 1
            guard length > 1 else { continue }
            l.frame = [CGRect(x: 0, y: y - w / 2, width: length, height: w), CGRect(x: x + gap, y: y - w / 2, width: length, height: w),
                       CGRect(x: x - w / 2, y: 0, width: w, height: length), CGRect(x: x - w / 2, y: y + gap, width: w, height: length)][i % 4]
            l.locations = [0, NSNumber(value: min(1, EffectsArt.lineFade / length))]
        }
    }

    /// The pool of light is one picture that grows and shrinks; flat dark fills the rest.
    private func show(_ light: PointerScene.Spotlight?, at tip: CGPoint) {
        spotlight.isHidden = light == nil
        guard let light else {
            hole?.layer.contents = nil
            hole = nil
            spotlight.sublayers = nil
            return
        }
        if hole == nil {
            let size = CGSize(width: 480, height: 480), l = CALayer()
            // Soft everywhere, so one size does for all.
            l.contents = EffectsArt.image(size, scale: 1) { EffectsArt.spotlight($0, CGPoint(x: 240, y: 240), radius: 200) }
            l.minificationFilter = .trilinear
            spotlight.addSublayer(l)
            let dark = (0..<4).map { _ in
                let d = CALayer()
                d.backgroundColor = EffectsArt.darkness(EffectsArt.dark)
                spotlight.addSublayer(d)
                return d
            }
            hole = (l, 200, dark)
        }
        guard let hole else { return }
        spotlight.opacity = Float(light.opacity)
        // Whole pixels: no fine line between the picture and the dark around it.
        func whole(_ v: Double) -> Double { (v * scale).rounded() / scale }
        let side = whole(light.radius * 1.2) * 2
        let box = CGRect(x: whole(tip.x - side / 2), y: whole(tip.y - side / 2), width: side, height: side)
        hole.layer.frame = box
        let pieces = CGRect(origin: .zero, size: frame.size).around(box)
        for (i, d) in hole.dark.enumerated() {
            d.isHidden = i >= pieces.count
            if i < pieces.count { d.frame = pieces[i] }
        }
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

/// Nothing in it can be clicked or typed into, so it never takes the keyboard from anyone.
private final class LightPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
