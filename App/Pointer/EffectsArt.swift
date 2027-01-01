import CoreGraphics
import Foundation
import PointerEffects

/// Draws the light around the pointer: one colour, near the pointer and far from it, with a thin white edge so that
/// it can be seen on everything. The numbers are the agreed drawing's (`.akatsuki/app-pointer/src/light.js`).
/// Every context has y going down.
enum EffectsArt {
    static let near = (255.0, 188.0, 48.0), far = (226.0, 112.0, 0.0)

    /// Between the near colour (0) and the far one (1).
    static func light(_ t: Double, _ opacity: Double) -> CGColor {
        let t = min(1, max(0, t))
        return CGColor(srgbRed: (near.0 + (far.0 - near.0) * t) / 255, green: (near.1 + (far.1 - near.1) * t) / 255, blue: (near.2 + (far.2 - near.2) * t) / 255, alpha: opacity)
    }
    static func white(_ opacity: Double) -> CGColor { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: opacity) }

    /// A picture to put on a layer, `size` in points.
    static func image(_ size: CGSize, scale: Double, draw: (CGContext) -> Void) -> CGImage? {
        let w = Int((size.width * scale).rounded(.up)), h = Int((size.height * scale).rounded(.up))
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: scale, y: -scale)
        draw(c)
        return c.makeImage()
    }

    private static func gradient(_ stops: [(Double, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) })!
    }
    private static func radial(_ c: CGContext, _ at: CGPoint, from r0: Double, to r1: Double, outside: Bool = false, _ stops: [(Double, CGColor)]) {
        c.drawRadialGradient(gradient(stops), startCenter: at, startRadius: r0, endCenter: at, endRadius: r1, options: outside ? .drawsAfterEndLocation : [])
    }
    private static func circle(_ at: CGPoint, _ r: Double) -> CGRect { CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r) }
    private static func ring(_ c: CGContext, _ at: CGPoint, _ r: Double, _ width: Double, _ color: CGColor) {
        c.setStrokeColor(color)
        c.setLineWidth(width)
        c.strokeEllipse(in: circle(at, r))
    }

    // MARK: Glow

    static let glowRadius = 27.0, glowOpacity = 0.62

    /// Falls off like real light, and really ends.
    static func glow(_ c: CGContext, _ at: CGPoint, radius: Double, opacity: Double) {
        func bell(_ t: Double) -> Double { (exp(-3 * t * t) - exp(-3)) / (1 - exp(-3)) }
        radial(c, at, from: 0, to: radius, (0...14).map { i in
            let t = Double(i) / 14
            return (t, light(0.35 + t * 1.2, opacity * bell(t)))
        })
    }

    // MARK: Clicks

    /// The mark under a pressed button.
    static func drop(_ c: CGContext, _ at: CGPoint, radius: Double, opacity a: Double) {
        c.saveGState()
        c.addEllipse(in: circle(at, radius))
        c.clip()
        radial(c, at, from: 0, to: radius, [(0, light(0, 0.2 * a)), (0.7, light(0.6, 0.34 * a)), (1, light(1, 0.5 * a))])
        c.restoreGState()
        ring(c, at, radius, 3.8, white(0.7 * a))
        ring(c, at, radius, 2, light(1, a))
    }

    /// Bright at its front, soft behind. Without `edge` only the soft part.
    static func wave(_ c: CGContext, _ at: CGPoint, radius: Double, band: Double, opacity a: Double, edge: Bool = true) {
        let inner = max(0, radius - band)
        radial(c, at, from: inner, to: radius + 1, (0...10).map { i in
            let t = Double(i) / 10
            return (t, light(1 - t * 0.35, a * 0.55 * t * t * t))
        })
        guard edge else { return }
        ring(c, at, radius, waveEdge.white, white(0.55 * a))
        ring(c, at, radius, waveEdge.light, light(1, a))
    }
    static let waveEdge = (white: 3.4, light: 1.8)

    // MARK: The wheel

    static let pill = CGSize(width: 19, height: 46)

    /// A white window on the wheel, its middle at (0, 0), and the ribs running past in it, narrower and fainter
    /// where it curves away.
    /// Without a turn, only the window: the ribs are then drawn apart.
    static func wheel(_ c: CGContext, turn: Double?, isSideways: Bool, deviceScale: Double) {
        c.saveGState()
        if isSideways { c.rotate(by: -.pi / 2) }
        let box = CGRect(x: -pill.width / 2, y: -pill.height / 2, width: pill.width, height: pill.height)
        let shape = CGPath(roundedRect: box, cornerWidth: pill.width / 2, cornerHeight: pill.width / 2, transform: nil)
        c.saveGState()
        // A shadow doesn't turn with the drawing, and y goes up for it.
        c.setShadow(offset: CGSize(width: 0, height: -2 * deviceScale), blur: 7 * deviceScale, color: CGColor(gray: 0, alpha: 0.35))
        c.setFillColor(white(1))
        c.addPath(shape)
        c.fillPath()
        c.restoreGState()
        c.setStrokeColor(CGColor(gray: 0, alpha: 0.16))
        c.setLineWidth(1)
        c.addPath(shape)
        c.strokePath()
        c.setLineCap(.round)
        for rib in turn.map(ribs) ?? [] {
            guard let rib else { continue }
            c.setLineWidth(rib.thick)
            c.setStrokeColor(light(0.8, rib.opacity))
            c.move(to: CGPoint(x: -rib.half, y: rib.at))
            c.addLine(to: CGPoint(x: rib.half, y: rib.at))
            c.strokePath()
        }
        c.restoreGState()
    }

    static let ribCount = 9
    /// Where each rib is, from the middle down. Nil: round the back.
    static func ribs(turn: Double) -> [(at: Double, half: Double, thick: Double, opacity: Double)?] {
        let part = turn - turn.rounded(.down)
        return (-4...4).map { i in
            let angle = (Double(i) + part) / 7 * .pi
            guard abs(angle) <= 1.4 else { return nil }
            let k = cos(angle)
            return (sin(angle) * 20, 2.2 + 3 * k, 2.8 * (0.35 + 0.65 * k), 0.25 + 0.75 * k)
        }
    }

    // MARK: Spotlight

    static let dark = 0.8, spotlightEdge = 0.2
    static func darkness(_ opacity: Double) -> CGColor { CGColor(srgbRed: 6 / 255, green: 7 / 255, blue: 12 / 255, alpha: opacity) }

    /// A pool of light in the dark. The dark alone can't show anything on a dark page, so a little light falls inside.
    static func spotlight(_ c: CGContext, _ at: CGPoint, radius: Double) {
        let edge = radius * spotlightEdge
        radial(c, at, from: radius - edge, to: radius + edge, outside: true, (0...12).map { i in
            let t = Double(i) / 12
            return (t, darkness(dark * t * t * (3 - 2 * t)))
        })
        radial(c, at, from: 0, to: radius + edge, [(0, 0.1), (0.55, 0.11), (0.82, 0.16), (0.9, 0.11), (1, 0)].map { ($0.0, white($0.1)) })
    }

    // MARK: Lines

    static let lineGap = 20.0, lineFade = 46.0
    static let lineStrokes = [(width: 3.0, color: white(0.5)), (width: 1.25, color: light(1, 0.95))]

    /// Two fine lines from edge to edge, open around the tip.
    static func lines(_ c: CGContext, in size: CGSize, _ at: CGPoint, gap: Double = lineGap, fade: Double = lineFade) {
        for (dx, dy, length) in [(-1.0, 0.0, at.x), (1, 0, size.width - at.x), (0, -1, at.y), (0, 1, size.height - at.y)] where length > gap + 1 {
            let from = CGPoint(x: at.x + dx * gap, y: at.y + dy * gap), to = CGPoint(x: at.x + dx * length, y: at.y + dy * length)
            for stroke in lineStrokes {
                c.saveGState()
                c.clip(to: CGRect(x: min(from.x, to.x) - abs(dy) * stroke.width / 2, y: min(from.y, to.y) - abs(dx) * stroke.width / 2,
                                  width: abs(to.x - from.x) + abs(dy) * stroke.width, height: abs(to.y - from.y) + abs(dx) * stroke.width))
                c.drawLinearGradient(gradient([(0, stroke.color.copy(alpha: 0)!), (min(1, fade / (length - gap)), stroke.color), (1, stroke.color)]), start: from, end: to, options: [])
                c.restoreGState()
            }
        }
    }

    // MARK: Thread

    /// The soft light around the thread: how many times its width, and how strong. They lie on each other.
    static let threadSoft = [(4.2, 0.045), (3.6, 0.05), (3, 0.06), (2.5, 0.07), (2, 0.09), (1.6, 0.12)]
    static let threadHead = 0.45, threadCore = 0.26
    /// Along its length, the pointer first: how clear, and how far its colour has gone.
    static let threadFade = [(0.0, 1.0), (0.5, 0.72), (1, 0)]

    /// A ribbon that starts at the pointer and runs out to nothing.
    /// - Parameter head: how wide it is right at the pointer, against its own width.
    static func ribbon(_ points: [CGPoint], width: Double, head: Double) -> CGPath {
        let path = CGMutablePath(), n = points.count - 1
        guard n > 1 else { return path }
        var left: [CGPoint] = [], right: [CGPoint] = []
        left.reserveCapacity(n + 1)
        right.reserveCapacity(n + 1)
        for (i, p) in points.enumerated() {
            let a = points[max(0, i - 1)], b = points[min(n, i + 1)], dx = b.x - a.x, dy = b.y - a.y, d = max(hypot(dx, dy), 0.0001)
            let t = Double(i) / Double(n), m = min(1, t / 0.14)
            let h = width / 2 * pow(1 - t, 1.15) * (head + (1 - head) * m * (2 - m))
            left.append(CGPoint(x: p.x - dy / d * h, y: p.y + dx / d * h))
            right.append(CGPoint(x: p.x + dy / d * h, y: p.y - dx / d * h))
        }
        func run(_ q: [CGPoint], starts: Bool) {
            if starts { path.move(to: q[0]) } else { path.addLine(to: q[0]) }
            for i in 1..<(q.count - 1) { path.addQuadCurve(to: CGPoint(x: (q[i].x + q[i + 1].x) / 2, y: (q[i].y + q[i + 1].y) / 2), control: q[i]) }
            path.addLine(to: q[q.count - 1])
        }
        run(left, starts: true)
        run(right.reversed(), starts: false)
        path.closeSubpath()
        return path
    }

    /// A still one, for its small picture.
    static func thread(_ c: CGContext, _ points: [CGPoint], width: Double) {
        func fill(_ path: CGPath, _ color: (Double, Double) -> CGColor) {
            c.saveGState()
            c.addPath(path)
            c.clip()
            c.drawLinearGradient(gradient(threadFade.map { ($0.0, color($0.0, $0.1)) }), start: points[0], end: points[points.count - 1], options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            c.restoreGState()
        }
        for (times, strength) in threadSoft { fill(ribbon(points, width: width * times, head: 0)) { _, clear in light(1, strength * clear) } }
        fill(ribbon(points, width: width, head: threadHead)) { t, clear in light(0.35 + 0.65 * t, clear) }
        fill(ribbon(points, width: width * threadCore, head: threadHead)) { t, clear in white(0.5 * clear * (1 - t)) }
    }

    // MARK: The line of a drag

    /// From where the button was pressed to the mark. Nothing while they're together.
    static func tether(from: CGPoint, to: CGPoint, radius: Double) -> (line: CGPath, dots: (white: CGPath, light: CGPath), opacity: Double)? {
        let d = hypot(to.x - from.x, to.y - from.y)
        guard d >= radius + 5 else { return nil }
        let path = CGMutablePath()
        path.move(to: from)
        path.addLine(to: CGPoint(x: to.x - (to.x - from.x) / d * radius, y: to.y - (to.y - from.y) / d * radius))
        return (path, (CGPath(ellipseIn: circle(from, 5), transform: nil), CGPath(ellipseIn: circle(from, 3.4), transform: nil)), min(1, (d - radius - 5) / 24))
    }
}
