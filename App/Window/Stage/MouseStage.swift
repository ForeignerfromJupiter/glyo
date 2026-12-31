import SwiftUI
import WindowLogic

/// The mouse behind everything in the window. Gives the drawing what it should show; `MouseStageView` moves it.
struct MouseStage: NSViewRepresentable {
    struct Scene: Equatable {
        /// Which mouse and which look the pictures are for.
        var pictures: String
        /// The open part, or nil for the whole mouse.
        var open: MousePart.Kind?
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

    func makeNSView(context: Context) -> MouseStageView { MouseStageView() }

    func updateNSView(_ view: MouseStageView, context: Context) {
        view.select = select
        view.show(scene, geometry: geometry, theme: theme)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MouseStageView, context: Context) -> CGSize? { WindowSize.stage }
}

/// Moves one picture of the mouse, with the dot, the line and the light on it. A display link runs only while something
/// moves. A new place takes over halfway, at the speed the drawing has.
final class MouseStageView: NSView {
    var select: (MousePart.Kind) -> Void = { _ in }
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

    private let mouse = CALayer()
    private var glows: [MousePictures.Light: CALayer] = [:]
    private let homeLines = CAShapeLayer(), homeLinesSoft = CAShapeLayer()
    private var dots: [MousePart.Kind: CALayer] = [:]
    private var numbers: [(center: CGPoint, layer: CATextLayer)] = []
    private let rightFade = CAGradientLayer(), rightCover = CALayer(), topFade = CAGradientLayer()
    private let line = CAShapeLayer(), dot = CALayer(), halo = CALayer()
    private let arrows = CALayer()
    private var arrow: [MoveDirection: CAShapeLayer] = [:]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        guard let root = layer else { return }
        root.masksToBounds = true
        mouse.anchorPoint = .zero
        mouse.minificationFilter = .trilinear
        rightFade.startPoint = CGPoint(x: 0, y: 0.5)
        rightFade.endPoint = CGPoint(x: 1, y: 0.5)
        rightFade.locations = [0.72, 0.97]
        topFade.startPoint = CGPoint(x: 0.5, y: 0)
        topFade.endPoint = CGPoint(x: 0.5, y: 1)
        topFade.locations = [0.075, 0.17]
        for shape in [homeLines, homeLinesSoft, line] { shape.fillColor = nil; shape.lineWidth = 1 }
        line.lineWidth = 1.25
        halo.borderWidth = 4
        halo.opacity = 0
        for l in [mouse, homeLinesSoft, homeLines, rightFade, rightCover, topFade, halo, line, arrows, dot] as [CALayer] { root.addSublayer(l) }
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
        if old?.open != next.open || old?.pictures != next.pictures { move(from: old, to: next) }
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
        mouse.contents = pictures.mouse
        mouse.contentsScale = 2
        for (_, l) in glows { l.removeFromSuperlayer() }
        for (_, l) in dots { l.removeFromSuperlayer() }
        for n in numbers { n.layer.removeFromSuperlayer() }
        glows = pictures.glows.mapValues { glow in
            let l = CALayer(), k = StageCamera.closest
            l.contents = glow.image
            l.frame = CGRect(x: glow.frame.minX * k, y: glow.frame.minY * k, width: glow.frame.width * k, height: glow.frame.height * k)
            l.opacity = 0
            mouse.addSublayer(l)
            return l
        }
        dots = [:]
        for part in geometry.parts where geometry.dots[part.kind] != nil {
            let l = CALayer(), own = CALayer(), quiet = CALayer()
            quiet.backgroundColor = theme.dotQuiet.cg
            quiet.borderColor = theme.dotHollowEdge.cg
            quiet.borderWidth = 1.5
            l.addSublayer(own)
            l.addSublayer(quiet)
            root.insertSublayer(l, below: rightFade)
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
            root.insertSublayer(l, below: rightFade)
            return (CGPoint(x: rect.midX, y: rect.midY), l)
        }
        let stage = WindowSize.stage, column = WindowSize.column
        rightFade.frame = CGRect(x: 0, y: 0, width: column, height: stage.height)
        rightCover.frame = CGRect(x: column - 0.5, y: 0, width: stage.width - column + 0.5, height: stage.height)
        topFade.frame = CGRect(x: 0, y: 0, width: column, height: stage.height)
        let page = theme.page, clear = page.opacity(0)
        rightFade.colors = [clear.cg, page.cg]
        rightCover.backgroundColor = page.cg
        topFade.colors = [page.cg, clear.cg]
        homeLines.strokeColor = theme.line.cg
        homeLinesSoft.strokeColor = theme.lineSoft.cg
        line.strokeColor = theme.line.cg
        dot.backgroundColor = theme.dot.cg
        dot.borderColor = theme.dotEdge.cg
        halo.borderColor = theme.glow.opacity(0.35).cg
        for l in arrow.values { l.strokeColor = theme.arrow.cg; l.contentsScale = scale }
        for l in dots.values { l.contentsScale = scale }
        for shape in [homeLines, homeLinesSoft, line] { shape.contentsScale = scale }
    }

    private func styleDots() {
        guard let geometry, let scene else { return }
        let on = CGMutablePath(), off = CGMutablePath()
        for label in geometry.labels {
            guard let (points, l) = homeLine(label.kind).flatMap({ p in dots[label.kind]?.sublayers?.first.map { (p, $0) } }) else { continue }
            let filled = scene.filled.contains(label.kind)
            (filled ? on : off).addLines(between: points)
            l.backgroundColor = filled ? theme.dot.cg : theme.dotHollow.cg
            l.borderColor = filled ? theme.dotEdge.cg : theme.dotHollowEdge.cg
            l.borderWidth = filled ? 2 : 1.5
        }
        homeLines.path = on
        homeLinesSoft.path = off
    }

    private func styleNumbers() {
        guard let scene else { return }
        for n in numbers {
            let on = scene.numbered.contains(Int(n.layer.string as? String ?? "") ?? 0)
            n.layer.backgroundColor = on ? theme.dot.cg : theme.dotHollow.cg
            n.layer.borderColor = on ? theme.dotEdge.cg : theme.dotHollowEdge.cg
            n.layer.foregroundColor = on ? theme.onAction.cg : theme.text.cg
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
        let spot = next.open.map(geometry.camera(for:)) ?? .home
        let target = SIMD4(spot.scale, spot.x, spot.y, next.open == nil ? 0 : 1)
        let dotTarget = next.open.flatMap { geometry.dots[$0] }.map { SIMD4(Double($0.x), Double($0.y), 0, 0) }
        // Going back, the line returns to the name of the part you leave.
        if let part = next.open ?? old?.open { lineFrom = sameMouse ? part : next.open }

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
            camera.duration = next.open == nil ? 0.32 : old?.open == nil ? 0.40 : 0.36
            camera.target = target
        }
        let home = next.open == nil
        for l in [homeLines, homeLinesSoft] { fade(l, to: home ? 1 : 0, in: home ? 0.18 : 0.09, after: home ? 0.1 : 0, calm: next.calm) }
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
            let strength: Float = scene.pressed.contains(kind) ? 1.6 : scene.open == kind ? 1 : scene.next == kind ? 0.42 : 0
            let now = min(strength, 1)
            if l.opacity != now { fade(l, to: now, in: 0.12, after: 0, calm: calm) }
        }
        let next = scene.next.flatMap { geometry?.dots[$0] }
        fade(halo, to: next == nil || scene.open == nil ? 0 : 1, in: 0.12, after: 0, calm: calm)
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

    private func settle() {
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
        for l in [rightFade, rightCover, topFade] as [CALayer] { l.opacity = Float(near) }

        // On the way back the dot and the line come along until the whole mouse stands still.
        let shown = scene.open ?? (camera.isResting ? nil : lineFrom), numbered = shown == .sideButtons
        for (kind, l) in dots {
            guard let spot = geometry.dots[kind] else { continue }
            let size = 12 + 3 * near
            l.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            // Close up only the open part has colour: the others are just places to go.
            for (face, opacity) in zip(l.sublayers ?? [], [1 - near, near]) {
                face.frame = l.bounds
                face.cornerRadius = size / 2
                face.opacity = Float(opacity)
            }
            l.position = at.point(spot)
            // The open part has the bigger dot, and side buttons have numbers instead.
            l.isHidden = shown == kind || (numbered && kind == .sideButtons)
        }
        for n in numbers {
            n.layer.position = at.point(n.center)
            n.layer.opacity = numbered ? Float(near) : 0
        }
        if let next = scene.next, let spot = geometry.dots[next] {
            halo.bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
            halo.cornerRadius = 11
            halo.position = at.point(spot)
        }

        // Out of the open part's dot, or out of the number of one side button.
        let picked = numbered ? numbers.first { "side\($0.layer.string as? String ?? "")" == scene.picked }?.layer.position : nil
        arrows.position = picked ?? at.point(CGPoint(x: lead.value.x, y: lead.value.y))

        let drawn = shown.map { geometry.dots[$0] != nil } ?? false
        dot.isHidden = !drawn || numbered
        line.isHidden = !drawn || numbered
        // On the way back it hands over to the line of the whole mouse, so there are never two.
        line.opacity = scene.open == nil ? Float(min(near * 2.5, 1)) : 1
        guard drawn else { return }
        let q = at.point(CGPoint(x: lead.value.x, y: lead.value.y)), size = 12 + 4 * near
        dot.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        dot.cornerRadius = size / 2
        dot.borderWidth = 2 + 0.5 * near
        dot.position = q
        // One end on the dot, the other goes from the part's name to the title of its settings.
        let title = CGPoint(x: WindowSize.column - 14, y: 96), bend = CGPoint(x: 404, y: 96)
        let from = lineFrom.flatMap(homeLine) ?? [title, bend, q]
        func between(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * near, y: a.y + (b.y - a.y) * near) }
        let path = CGMutablePath()
        path.addLines(between: [q, between(from[1], bend), between(from[0], title)])
        line.path = path
    }

    // MARK: Clicking a part

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard let kind = part(at: convert(event.locationInWindow, from: nil)) else { return }
        select(kind)
    }

    private func part(at point: CGPoint) -> MousePart.Kind? {
        guard let geometry, let scene else { return nil }
        // Close up, the drawing ends where the settings begin.
        if scene.open != nil, point.x > WindowSize.column * 0.9 { return nil }
        let v = camera.value
        return geometry.part(at: CGPoint(x: (point.x - v.y) / v.x, y: (point.y - v.z) / v.x))
    }
}

/// Where the names stand beside the whole mouse.
enum HomeColumns { static let left = 304.0, right = 736.0 }
