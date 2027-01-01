import SwiftUI
import WindowLogic

/// The mouse behind everything in the window. Gives the drawing what it should show; `MouseStageView` moves it.
struct MouseStage: NSViewRepresentable {
    struct Scene: Equatable {
        /// Which mouse and which look the pictures are for.
        var pictures: String
        /// The open part, or nil for the whole mouse.
        var open: MousePart.Kind?
        /// Beside a page that no part belongs to, or while something keeps Glyo from working: the whole mouse, pale.
        var isAside = false
        /// Parts Glyo works on.
        var filled: Set<MousePart.Kind>
        /// The part Next goes to, while the pointer rests on it.
        var next: MousePart.Kind?
        var pressed: Set<MousePart.Kind>
        /// Side buttons with a job, by number, for the numbers on them.
        var numbered: Set<Int>
        /// The side button that was pressed: only that one is lit.
        var picked: String?
        /// Counts presses on the part that's already open: each sends one ring out of its dot.
        var pulses: Int
        /// On the page for pressing and moving: an arrow for each way, or the one under the pointer strongest.
        var arrows: Arrows?
        var calm: Bool
    }

    enum Arrows: Equatable { case all, only(MoveDirection) }

    let geometry: MouseGeometry
    let theme: WindowTheme
    let scene: Scene
    let select: (MousePart.Kind) -> Void
    /// The part under the pointer.
    let point: (MousePart.Kind?) -> Void

    func makeNSView(context: Context) -> MouseStageView { MouseStageView() }

    func updateNSView(_ view: MouseStageView, context: Context) {
        view.select = select
        view.point = point
        view.show(scene, geometry: geometry, theme: theme)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MouseStageView, context: Context) -> CGSize? { WindowSize.stage }
}

/// Moves one picture of the mouse, with the dot, the line and the light on it. A display link runs only while something
/// moves. A new place takes over halfway, at the speed the drawing has.
final class MouseStageView: NSView {
    var select: (MousePart.Kind) -> Void = { _ in }
    var point: (MousePart.Kind?) -> Void = { _ in }
    /// For measuring: called for every frame with the time it's meant for and the time spent on it.
    var onFrame: ((CFTimeInterval, CFTimeInterval) -> Void)?

    private var scene: MouseStage.Scene?
    private var geometry: MouseGeometry?
    private var theme = WindowTheme(dark: false)

    /// Scale, x, y, and how far in we are (0 the whole mouse, 1 close).
    private var camera = Settling(SIMD4(StageCamera.home.scale, StageCamera.home.x, StageCamera.home.y, 0), duration: 0.4)
    /// The open part's dot, in the drawing's own units, so it runs along the mouse and the camera follows.
    private var lead = Settling(.zero, duration: 0.24)
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0
    /// The part whose name the line comes from.
    private var lineFrom: MousePart.Kind?

    /// Moved by the camera: what's under the mouse, the mouse, the light on its parts.
    private let mouse = CALayer(), ground = CALayer(), body = CALayer()
    private var glows: [MousePictures.Light: CALayer] = [:]
    /// Beside the mouse, and over it.
    private let homeLines = CAShapeLayer(), homeLinesSoft = CAShapeLayer(), homeLinesOn = CAShapeLayer(), homeLinesSoftOn = CAShapeLayer()
    private var dots: [MousePart.Kind: CALayer] = [:]
    private var numbers: [(center: CGPoint, layer: CATextLayer)] = []
    private let rightFade = CAGradientLayer(), rightCover = CALayer(), sheetEdge = CALayer(), topFade = CAGradientLayer()
    private let line = CAShapeLayer(), lineOn = CAShapeLayer(), dot = CALayer(), halo = CALayer(), overDot = CALayer()
    /// The shape of the part you point at.
    private let over = CAShapeLayer()
    /// The outline of the mouse, in the drawing's units.
    private var silhouette: CGPath?
    private var pointed: MousePart.Kind?
    private let arrows = CALayer()
    private var arrow: [MoveDirection: CAShapeLayer] = [:]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        guard let root = layer else { return }
        root.masksToBounds = true
        mouse.anchorPoint = .zero
        body.minificationFilter = .trilinear
        for l in [ground, body] { mouse.addSublayer(l) }
        rightFade.startPoint = CGPoint(x: 0, y: 0.5)
        rightFade.endPoint = CGPoint(x: 1, y: 0.5)
        rightFade.locations = [0.72, 0.97]
        topFade.startPoint = CGPoint(x: 0.5, y: 0)
        topFade.endPoint = CGPoint(x: 0.5, y: 1)
        topFade.locations = [0.075, 0.17]
        for shape in lines { shape.fillColor = nil; shape.lineWidth = 1 }
        for shape in [line, lineOn] { shape.lineWidth = 1.25 }
        // The hollow dot with its edge covers the one that's there, and the ring goes round it.
        halo.bounds = CGRect(x: 0, y: 0, width: 23, height: 23)
        halo.cornerRadius = 11.5
        halo.borderWidth = 4
        overDot.frame = CGRect(x: 4, y: 4, width: 15, height: 15)
        overDot.cornerRadius = 7.5
        overDot.borderWidth = 2
        halo.addSublayer(overDot)
        for l in [halo, over] { l.opacity = 0 }
        mouse.addSublayer(over)
        for l in [mouse, homeLinesSoft, homeLinesSoftOn, homeLines, homeLinesOn, halo, rightFade, rightCover, sheetEdge, topFade, line, lineOn, arrows, dot] as [CALayer] { root.addSublayer(l) }
        for d in MoveDirection.allCases {
            let l = CAShapeLayer(), path = CGMutablePath()
            // Points up; turned into its own direction below.
            path.addLines(between: [CGPoint(x: 0, y: -24), CGPoint(x: 0, y: -92)])
            path.addLines(between: [CGPoint(x: -9, y: -80), CGPoint(x: 0, y: -92), CGPoint(x: 9, y: -80)])
            l.path = path
            l.fillColor = nil
            l.lineWidth = 3.5
            l.lineCap = .round
            l.lineJoin = .round
            l.setAffineTransform(CGAffineTransform(rotationAngle: d == .up ? 0 : d == .right ? .pi / 2 : d == .down ? .pi : -.pi / 2))
            arrows.addSublayer(l)
            arrow[d] = l
        }
        arrows.opacity = 0
    }

    required init?(coder: NSCoder) { nil }

    private var homes: [CAShapeLayer] { [homeLines, homeLinesSoft, homeLinesOn, homeLinesSoftOn] }
    private var lines: [CAShapeLayer] { homes + [line, lineOn] }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { WindowSize.stage }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: What to show

    func show(_ next: MouseStage.Scene, geometry: MouseGeometry, theme: WindowTheme) {
        let old = scene
        guard next != old || theme != self.theme || self.geometry?.id != geometry.id else { return }
        scene = next
        self.geometry = geometry
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        if old?.pictures != next.pictures || theme != self.theme {
            self.theme = theme
            rebuild(fading: old != nil, calm: next.calm)
        }
        if old?.filled != next.filled || old?.pictures != next.pictures { styleDots() }
        if old?.numbered != next.numbered || old?.pictures != next.pictures { styleNumbers() }
        if old?.open != next.open || old?.isAside != next.isAside || old?.pictures != next.pictures { move(from: old, to: next) }
        if let old, next.pulses != old.pulses, next.open != nil { pulse(calm: next.calm) }
        if old?.arrows != next.arrows { point(from: old?.arrows, to: next.arrows, calm: next.calm) }
        light(old: old, calm: next.calm)
    }

    /// They grow out of the dot once. Resting on a direction makes the others faint.
    private func point(from old: MouseStage.Arrows?, to next: MouseStage.Arrows?, calm: Bool) {
        fade(arrows, to: next == nil ? 0 : 1, in: 0.12, after: 0, calm: calm)
        guard let next else { return }
        for (d, l) in arrow { fade(l, to: next == .all || next == .only(d) ? 1 : 0.25, in: 0.12, after: 0, calm: calm) }
        guard old == nil, !calm else { return }
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.2
        grow.toValue = 1
        grow.duration = 0.22
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.8, 0.3, 1)
        arrows.add(grow, forKey: "grow")
    }

    /// Another mouse, or the other look: new pictures.
    private func rebuild(fading: Bool, calm: Bool) {
        guard let geometry, let root = layer else { return }
        if fading {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.2
            root.add(fade, forKey: "mouse")
        }
        let pictures = MousePictures.make(geometry, theme: theme)
        let scale = window?.backingScaleFactor ?? 2
        root.backgroundColor = theme.page.cg
        mouse.bounds = CGRect(origin: .zero, size: MousePictures.size)
        for (l, picture) in [(ground, pictures.ground), (body, pictures.mouse)] {
            l.contents = picture?.image
            l.frame = scaled(picture?.frame ?? .zero)
        }
        for (_, l) in glows { l.removeFromSuperlayer() }
        for (_, l) in dots { l.removeFromSuperlayer() }
        for n in numbers { n.layer.removeFromSuperlayer() }
        glows = pictures.glows.mapValues { glow in
            let l = CALayer()
            l.contents = glow.image
            l.frame = scaled(glow.frame)
            l.opacity = 0
            mouse.insertSublayer(l, below: over)
            return l
        }
        silhouette = geometry.layout.art.silhouette.cgPath
        dots = [:]
        for part in geometry.parts where geometry.dots[part.kind] != nil {
            let l = CALayer(), own = CALayer(), quiet = CALayer()
            quiet.backgroundColor = theme.dotHollow.cg
            quiet.borderColor = theme.dotHollowEdge.cg
            quiet.borderWidth = 1.5
            l.addSublayer(own)
            l.addSublayer(quiet)
            root.insertSublayer(l, below: halo)
            dots[part.kind] = l
        }
        // Every side button has its number on it, once you're close.
        numbers = (geometry.part(.sideButtons)?.spots ?? []).compactMap { spot in
            guard let rect = geometry.layout.hotspots.first(where: { $0.id == spot })?.rect else { return nil }
            let l = CATextLayer()
            l.string = String(spot.dropFirst(4))
            l.font = NSFont.systemFont(ofSize: 13, weight: .bold)
            l.fontSize = 13
            l.alignmentMode = .center
            l.contentsScale = scale
            l.bounds = CGRect(x: 0, y: 0, width: 26, height: 26)
            l.cornerRadius = 13
            l.borderWidth = 1.5
            // The text sits in the middle of its circle.
            l.bounds.origin.y = -5
            root.insertSublayer(l, below: halo)
            return (CGPoint(x: rect.midX, y: rect.midY), l)
        }
        let stage = WindowSize.stage, column = WindowSize.column, crisp = theme.hasCrispSheet, sheet = crisp ? WindowSize.sheet : column - 0.5
        rightFade.frame = CGRect(x: 0, y: 0, width: column, height: stage.height)
        for l in [rightFade, topFade] { l.isHidden = crisp }
        rightCover.frame = CGRect(x: sheet, y: 0, width: stage.width - sheet, height: stage.height)
        sheetEdge.frame = CGRect(x: sheet - 1, y: 0, width: 1, height: stage.height)
        sheetEdge.backgroundColor = theme.sheetEdge?.cg
        sheetEdge.isHidden = theme.sheetEdge == nil
        topFade.frame = CGRect(x: 0, y: 0, width: column, height: stage.height)
        let page = theme.page, clear = page.opacity(0)
        rightFade.colors = [clear.cg, page.cg]
        rightCover.backgroundColor = theme.sheet.cg
        topFade.colors = [page.cg, clear.cg]
        homeLines.strokeColor = theme.line.cg
        homeLinesSoft.strokeColor = theme.lineSoft.cg
        homeLinesOn.strokeColor = theme.lineOnMouse.cg
        homeLinesSoftOn.strokeColor = theme.lineSoftOnMouse.cg
        line.strokeColor = theme.line.cg
        lineOn.strokeColor = theme.lineOnMouse.cg
        dot.backgroundColor = theme.dot.cg
        dot.borderColor = theme.dotEdge.cg
        halo.borderColor = theme.dotOverRing.cg
        overDot.backgroundColor = theme.dotHollow.cg
        overDot.borderColor = theme.dotOverEdge.cg
        over.fillColor = theme.partOver.cg
        over.strokeColor = theme.partOverEdge.cg
        for l in arrow.values { l.strokeColor = theme.arrow.cg; l.contentsScale = scale }
        for l in dots.values { l.contentsScale = scale }
        for shape in lines + [over] { shape.contentsScale = scale }
    }

    private func scaled(_ r: CGRect) -> CGRect { r.applying(CGAffineTransform(scaleX: StageCamera.closest, y: StageCamera.closest)) }

    private func styleDots() {
        guard let geometry, let scene else { return }
        let paths = homes.map { _ in CGMutablePath() }
        for label in geometry.labels {
            guard let (points, l) = homeLine(label.kind).flatMap({ p in dots[label.kind]?.sublayers?.first.map { (p, $0) } }) else { continue }
            let filled = scene.filled.contains(label.kind)
            let cut = Stage.cut(points) { isOnMouse($0, .home) }
            paths[filled ? 0 : 1].addLines(between: cut.outside)
            paths[filled ? 2 : 3].addLines(between: cut.inside)
            l.backgroundColor = filled ? theme.dot.cg : theme.dotHollow.cg
            l.borderColor = filled ? theme.dotEdge.cg : theme.dotHollowEdge.cg
            l.borderWidth = 1.5
        }
        for (l, path) in zip(homes, paths) { l.path = path }
    }

    private func isOnMouse(_ p: CGPoint, _ at: StageCamera) -> Bool {
        silhouette?.contains(CGPoint(x: (p.x - at.x) / at.scale, y: (p.y - at.y) / at.scale)) ?? false
    }

    private func styleNumbers() {
        guard let scene else { return }
        for n in numbers {
            let on = scene.numbered.contains(Int(n.layer.string as? String ?? "") ?? 0)
            n.layer.backgroundColor = on ? theme.dot.cg : theme.dotHollow.cg
            n.layer.borderColor = on ? theme.dotEdge.cg : theme.dotHollowEdge.cg
            n.layer.foregroundColor = on ? theme.onAction.cg : theme.onDotHollow.cg
        }
    }

    /// From a name beside the whole mouse, over a bend, to its dot.
    private func homeLine(_ kind: MousePart.Kind) -> [CGPoint]? {
        guard let geometry, let label = geometry.labels.first(where: { $0.kind == kind }), let dot = geometry.dots[kind] else { return nil }
        let q = StageCamera.home.point(dot), start = label.isLeft ? HomeColumns.left + 8 : HomeColumns.right - 8
        return [CGPoint(x: start, y: label.y), CGPoint(x: label.isLeft ? min(start + 30, q.x - 8) : max(start - 30, q.x + 8), y: label.y), q]
    }

    // MARK: Moving

    private func move(from old: MouseStage.Scene?, to next: MouseStage.Scene) {
        guard let geometry else { return }
        let sameMouse = old?.pictures.split(separator: "|").first == next.pictures.split(separator: "|").first
        let home = next.open == nil && !next.isAside, wasHome = old.map { $0.open == nil && !$0.isAside } ?? true
        let spot = next.open.map(geometry.camera(for:)) ?? (next.isAside ? .aside(body: geometry.body) : .home)
        let target = SIMD4(spot.scale, spot.x, spot.y, home ? 0 : 1)
        let dotTarget = next.open.flatMap { geometry.dots[$0] }.map { SIMD4(Double($0.x), Double($0.y), 0, 0) }
        // Going back, the line returns to the name of the part you leave.
        if next.isAside { lineFrom = nil } else if let part = next.open ?? old?.open { lineFrom = sameMouse ? part : next.open }

        // The dot starts where it's opened, then runs from part to part.
        if let dotTarget {
            if old?.open == nil || !sameMouse || next.calm { lead.jump(to: dotTarget) } else { lead.target = dotTarget }
        }
        if old == nil || !sameMouse || next.calm {
            camera.jump(to: target)
            if old != nil, sameMouse, let root = layer {
                // Calm: simply there, with a soft change of picture.
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.18
                root.add(fade, forKey: "calm")
            }
        } else {
            camera.duration = home ? 0.32 : wasHome ? 0.40 : 0.36
            camera.target = target
        }
        if (old?.isAside ?? false) != next.isAside { fade(mouse, to: next.isAside ? 0.45 : 1, in: 0.18, after: 0, calm: next.calm) }
        for l in homes { fade(l, to: home ? 1 : 0, in: home ? 0.18 : 0.09, after: home ? 0.1 : 0, calm: next.calm) }
        place(seconds: 0)
        if !(camera.isResting && lead.isResting) { start() }
    }

    private func light(old: MouseStage.Scene?, calm: Bool) {
        guard let scene else { return }
        for (light, l) in glows {
            let kind = light.kind
            guard light.spot == (kind == .sideButtons && scene.open == kind ? scene.picked : nil) else {
                if l.opacity != 0 { fade(l, to: 0, in: 0.12, after: 0, calm: calm) }
                continue
            }
            let strength: Float = scene.pressed.contains(kind) ? 1.6 : scene.open == kind ? 1 : 0
            let now = min(strength, 1)
            if l.opacity != now { fade(l, to: now, in: 0.12, after: 0, calm: calm) }
        }
        // Where you point, or where Next goes: its shape gets an edge and its dot a ring.
        let next = scene.next == scene.open ? nil : scene.next, spot = next.flatMap { geometry?.dots[$0] }
        if let geometry, let next, spot != nil, old?.next != next || over.path == nil {
            let shape = CGMutablePath(), spots = geometry.part(next)?.spots ?? []
            for h in geometry.layout.hotspots where spots.contains(h.id) { shape.addPath(h.path.cgPath) }
            var k = CGAffineTransform(scaleX: StageCamera.closest, y: StageCamera.closest)
            over.path = shape.copy(using: &k)
        }
        for l in [halo, over] { fade(l, to: spot == nil ? 0 : 1, in: 0.12, after: 0, calm: calm) }
        place(seconds: 0)
    }

    private func fade(_ l: CALayer, to opacity: Float, in seconds: Double, after delay: Double, calm: Bool) {
        let from = l.presentation()?.opacity ?? l.opacity
        l.opacity = opacity
        guard window != nil, from != opacity else { return }
        let change = CABasicAnimation(keyPath: "opacity")
        change.fromValue = from
        change.toValue = opacity
        change.duration = seconds
        change.beginTime = delay > 0 ? CACurrentMediaTime() + delay : 0
        change.fillMode = .backwards
        change.timingFunction = CAMediaTimingFunction(name: .easeOut)
        l.add(change, forKey: "fade")
    }

    /// The open part was pressed on the real mouse: one ring out of its dot.
    private func pulse(calm: Bool) {
        guard let root = layer, let open = scene?.open, geometry?.dots[open] != nil else { return }
        let ring = CALayer()
        ring.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        ring.cornerRadius = 8
        ring.borderWidth = 2
        ring.borderColor = theme.glow.cg
        ring.position = dot.position
        ring.opacity = 0
        root.insertSublayer(ring, below: dot)
        let grow = CABasicAnimation(keyPath: "transform.scale"), fade = CABasicAnimation(keyPath: "opacity"), both = CAAnimationGroup()
        grow.fromValue = calm ? 2 : 1
        grow.toValue = calm ? 2 : 2.6
        fade.fromValue = 0.9
        fade.toValue = 0
        both.animations = [grow, fade]
        both.duration = 0.42
        both.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin()
        CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
        ring.add(both, forKey: "ring")
        CATransaction.commit()
    }

    private func start() {
        guard window != nil else { settle(); return }
        if link == nil {
            let link = displayLink(target: self, selector: #selector(frame(_:)))
            // The fastest the display can do.
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        if link?.isPaused != false || lastTime == 0 { lastTime = 0 }
        link?.isPaused = false
    }

    /// Everything at its place, now.
    func settle() {
        camera.jump(to: camera.target)
        lead.jump(to: lead.target)
        place(seconds: 0)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            link?.invalidate()
            link = nil
            settle()
        }
    }

    @objc private func frame(_ link: CADisplayLink) {
        let began = CACurrentMediaTime()
        let time = link.targetTimestamp
        let seconds = lastTime == 0 ? link.duration : min(max(time - lastTime, 0), 0.05)
        lastTime = time
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place(seconds: seconds)
        CATransaction.commit()
        if camera.isResting && lead.isResting { link.isPaused = true; lastTime = 0 }
        onFrame?(time, CACurrentMediaTime() - began)
    }

    /// Everything that depends on where the camera is.
    private func place(seconds: Double) {
        guard let geometry, let scene else { return }
        camera.advance(by: seconds)
        lead.advance(by: seconds)
        let v = camera.value, at = StageCamera(scale: v.x, x: v.y, y: v.z), near = min(max(v.w, 0), 1)
        let k = at.scale / StageCamera.closest
        mouse.transform = CATransform3DMakeAffineTransform(CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: at.x, ty: at.y))
        for l in [rightFade, rightCover, sheetEdge, topFade] as [CALayer] { l.opacity = Float(near) }

        // On the way back the dot and the line come along until the whole mouse stands still.
        let shown = scene.open ?? (camera.isResting ? nil : lineFrom), numbered = shown == .sideButtons
        for (kind, l) in dots {
            guard let spot = geometry.dots[kind] else { continue }
            let size = 13.0
            l.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            // Close up only the open part has colour: the others are just places to go.
            for (face, opacity) in zip(l.sublayers ?? [], [1 - near, near]) {
                face.frame = l.bounds
                face.cornerRadius = size / 2
                face.opacity = Float(opacity)
            }
            l.position = at.point(spot)
            // The open part has the bigger dot, and side buttons have numbers instead.
            l.isHidden = scene.isAside || shown == kind || (numbered && kind == .sideButtons)
        }
        for n in numbers {
            n.layer.position = at.point(n.center)
            n.layer.opacity = numbered ? Float(near) : 0
        }
        if let next = scene.next, let spot = geometry.dots[next] {
            halo.position = at.point(spot)
            over.lineWidth = 1.75 / k
        }

        // Out of the open part's dot, or out of the number of one side button.
        let picked = numbered ? numbers.first { "side\($0.layer.string as? String ?? "")" == scene.picked }?.layer.position : nil
        arrows.position = picked ?? at.point(CGPoint(x: lead.value.x, y: lead.value.y))

        let drawn = shown.map { geometry.dots[$0] != nil } ?? false
        dot.isHidden = !drawn || numbered
        for l in [line, lineOn] { l.isHidden = !drawn || numbered }
        // On the way back it hands over to the line of the whole mouse, so there are never two.
        for l in [line, lineOn] { l.opacity = scene.open == nil ? Float(min(near * 2.5, 1)) : 1 }
        guard drawn else { return }
        let q = at.point(CGPoint(x: lead.value.x, y: lead.value.y)), size = 13 + 4 * near
        dot.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        dot.cornerRadius = size / 2
        dot.borderWidth = 1.5
        dot.position = q
        // One end on the dot, the other goes from the part's name to the title of its settings.
        let title = CGPoint(x: WindowSize.column - 14, y: 96), bend = CGPoint(x: 404, y: 96)
        let from = lineFrom.flatMap(homeLine) ?? [title, bend, q]
        func between(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * near, y: a.y + (b.y - a.y) * near) }
        // Under the sheet there's no mouse to be on.
        let edge = theme.hasCrispSheet && near > 0.5 ? WindowSize.sheet : .infinity
        let cut = Stage.cut([between(from[0], title), between(from[1], bend), q]) { $0.x < edge && isOnMouse($0, at) }
        for (l, points) in [(line, cut.outside), (lineOn, cut.inside)] {
            let path = CGMutablePath()
            path.addLines(between: points)
            l.path = path
        }
    }

    // MARK: Clicking a part

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard let kind = part(at: convert(event.locationInWindow, from: nil)) else { return }
        select(kind)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { rest(on: part(at: convert(event.locationInWindow, from: nil))) }
    override func mouseExited(with event: NSEvent) { rest(on: nil) }

    private func rest(on part: MousePart.Kind?) {
        guard part != pointed else { return }
        pointed = part
        point(part)
    }

    private func part(at point: CGPoint) -> MousePart.Kind? {
        guard let geometry, let scene else { return nil }
        // Close up, the drawing ends where the settings begin.
        if scene.open != nil, point.x > (theme.hasCrispSheet ? WindowSize.sheet : WindowSize.column * 0.9) { return nil }
        let v = camera.value
        return geometry.part(at: CGPoint(x: (point.x - v.y) / v.x, y: (point.y - v.z) / v.x))
    }
}

/// Where the names stand beside the whole mouse.
enum HomeColumns { static let left = 304.0, right = 736.0 }
