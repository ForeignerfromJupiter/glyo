import SwiftUI

/// The mouse illustrations: product-style line art, seen from above and a little to the front left, so the
/// top shell, the thumb side and the front rim all show. Drawn entirely by Glyo (PRD rule 3: no Logitech
/// artwork). Shapes are authored in a 300 × 400 design space as point lists, smoothed into curves, then
/// tilted slightly for a three-quarter feel.
struct MouseArt: Equatable {
    /// Everything that's drawn, already tilted, in canvas coordinates.
    var silhouette: Path
    var topFace: Path
    /// Decorative surface lines (thumb ledge, rim, crown) that give the shape its volume.
    var contours: [Path]
    /// Where the soft highlight sits on the crown.
    var highlight: CGRect
    var shadow: CGRect
    var hotspots: [MouseHotspot]
    /// Line drawings (traced vector art): every line, drawn as is. Empty for the code-drawn shapes.
    var strokes: [Path] = []
    /// Tonal facets for line drawings: each traced part with its grey (0...1, dark-mode lightness).
    var fills: [(path: Path, tone: Double, metal: Bool, ridges: Path, designed: Bool, cutout: Bool, hidden: Bool)] = []
    /// Designed straight lines (seams), drawn exactly straight.
    var lines: [Path] = []

    var isLineArt: Bool { !strokes.isEmpty || !fills.isEmpty }

    static func == (a: MouseArt, b: MouseArt) -> Bool { a.hotspots == b.hotspots }

    static let canvas = CGSize(width: 300, height: 400)
    static let tilt: CGFloat = -7 * .pi / 180
    static let pivot = CGPoint(x: 150, y: 210)

    static var transform: CGAffineTransform {
        CGAffineTransform(translationX: pivot.x, y: pivot.y).rotated(by: tilt).translatedBy(x: -pivot.x, y: -pivot.y)
    }

    // MARK: Building blocks

    /// A smooth closed (or open) curve through points (Catmull-Rom, converted to Bézier segments).
    static func smooth(_ points: [CGPoint], closed: Bool = true) -> Path {
        var path = Path()
        guard points.count > 2 else { return path }
        let n = points.count
        func p(_ i: Int) -> CGPoint {
            closed ? points[(i % n + n) % n] : points[min(max(i, 0), n - 1)]
        }
        path.move(to: points[0])
        for i in 0..<(closed ? n : n - 1) {
            let p0 = p(i - 1), p1 = p(i), p2 = p(i + 1), p3 = p(i + 2)
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        if closed { path.closeSubpath() }
        return path
    }

    static func pts(_ values: [(CGFloat, CGFloat)]) -> [CGPoint] { values.map { CGPoint(x: $0.0, y: $0.1) } }

    /// A rounded part, turned to follow the body's surface, then tilted with the whole drawing.
    static func part(center: CGPoint, size: CGSize, angle: CGFloat = 0, oval: Bool = false) -> Path {
        let rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        let base = oval ? Path(ellipseIn: rect) : Path(roundedRect: rect, cornerRadius: min(size.width, size.height) / 2.3)
        let place = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle * .pi / 180)
        return base.applying(place).applying(transform)
    }

    /// The two main button panels, cut exactly out of the (untilted) top shell: split down the middle with a
    /// small gap, and ending in a gentle arc that's lowest in the middle.
    static func panels(top: Path, cx: CGFloat, leftCut: CGFloat, rightCut: CGFloat, dip: CGFloat) -> (left: Path, right: Path) {
        let gap: CGFloat = 1.5
        var left = Path()
        left.move(to: CGPoint(x: -20, y: -20))
        left.addLine(to: CGPoint(x: cx - gap, y: -20))
        left.addLine(to: CGPoint(x: cx - gap, y: (leftCut + rightCut) / 2 + dip))
        left.addQuadCurve(to: CGPoint(x: -20, y: leftCut - 6), control: CGPoint(x: cx - 60, y: leftCut + dip * 1.1))
        left.closeSubpath()
        var right = Path()
        right.move(to: CGPoint(x: 320, y: -20))
        right.addLine(to: CGPoint(x: cx + gap, y: -20))
        right.addLine(to: CGPoint(x: cx + gap, y: (leftCut + rightCut) / 2 + dip))
        right.addQuadCurve(to: CGPoint(x: 320, y: rightCut - 6), control: CGPoint(x: cx + 60, y: rightCut + dip * 1.1))
        right.closeSubpath()
        return (top.intersection(left).applying(transform), top.intersection(right).applying(transform))
    }

    static func spot(_ id: String, _ label: String, _ button: Int?, _ style: MouseHotspot.Style, _ path: Path) -> MouseHotspot {
        MouseHotspot(id: id, label: label, button: button, style: style, path: path)
    }

    // MARK: Shapes

    @MainActor static func make(_ shape: MouseLayout.Shape) -> MouseArt {
        if let art = VectorArt.load(shape.rawValue) { return art }
        return shape == .productivity ? productivity() : symmetric(shape)
    }

    /// A right-handed ergonomic mouse: tall back, deep thumb side, a thumb wheel and a ledge for the thumb.
    private static func productivity() -> MouseArt {
        let t = transform
        let top0 = smooth(pts([
            (150, 30), (182, 35), (210, 56), (228, 96), (236, 150), (240, 210), (237, 266), (224, 312), (200, 346),
            (168, 362), (136, 360), (114, 344), (104, 312), (100, 266), (99, 214), (102, 160), (108, 112), (120, 66),
        ]))
        let top = top0.applying(t)
        let outline = smooth(pts([
            (150, 26), (184, 31), (213, 53), (233, 95), (242, 150), (246, 212), (242, 270), (228, 320), (203, 358),
            (168, 380), (130, 385), (96, 377), (66, 356), (40, 326), (24, 296), (26, 270), (44, 250),
            (62, 234), (70, 200), (76, 158), (86, 110), (102, 64), (124, 36),
        ])).applying(t)
        let ledge = smooth(pts([(46, 250), (68, 252), (88, 258), (101, 266)]), closed: false).applying(t)
        let rim = smooth(pts([(36, 318), (60, 344), (92, 362), (128, 372), (168, 368)]), closed: false).applying(t)
        let sideCrease = smooth(pts([(97, 112), (90, 140), (86, 175), (86, 205), (90, 238)]), closed: false).applying(t)

        let (leftPanel, rightPanel) = panels(top: top0, cx: 150, leftCut: 168, rightCut: 166, dip: 14)

        let spots = [
            spot("left", "Left button", 0, .shellRegion, leftPanel),
            spot("right", "Right button", 1, .shellRegion, rightPanel),
            spot("middle", "Wheel (click and scroll)", 2, .wheel, part(center: CGPoint(x: 150, y: 94), size: CGSize(width: 18, height: 58))),
            spot("smartshift", "SmartShift button", 25, .button, part(center: CGPoint(x: 150, y: 146), size: CGSize(width: 13, height: 17))),
            spot("thumbwheel", "Thumb wheel", 26, .thumbWheel, part(center: CGPoint(x: 87, y: 168), size: CGSize(width: 12, height: 44), angle: -6)),
            spot("forward", "Forward button", 4, .button, part(center: CGPoint(x: 81, y: 213), size: CGSize(width: 26, height: 9), angle: -16)),
            spot("back", "Back button", 3, .button, part(center: CGPoint(x: 83, y: 229), size: CGSize(width: 26, height: 9), angle: -16)),
            spot("gesture", "Gesture button", 24, .pad, part(center: CGPoint(x: 62, y: 284), size: CGSize(width: 40, height: 20), angle: 32, oval: true)),
        ]
        let wellPath = part(center: CGPoint(x: 150, y: 94), size: CGSize(width: 28, height: 72))
        return MouseArt(silhouette: outline, topFace: top,
                        contours: [ledge, rim, sideCrease, wellPath],
                        highlight: CGRect(x: 168, y: 170, width: 52, height: 120).applying(t),
                        shadow: CGRect(x: 30, y: 350, width: 230, height: 46).applying(t),
                        hotspots: spots)
    }

    /// Symmetric mice. Each is described by half-widths along its length; the thumb side and the back rim
    /// are the same outline pushed out, more toward the back, which is what reads as depth.
    private static func symmetric(_ shape: MouseLayout.Shape) -> MouseArt {
        let t = transform
        let cx: CGFloat = 150
        let profile: [(CGFloat, CGFloat)]
        var sideDepth: (CGFloat, CGFloat) = (5, 0.055)   // thickness at the front, growth per unit toward the back
        switch shape {
        case .gaming:
            profile = [(32, 0), (46, 30), (80, 50), (130, 55), (190, 58), (250, 64), (300, 62), (338, 50), (362, 30), (370, 0)]
        case .basic:
            profile = [(48, 0), (62, 30), (95, 50), (150, 58), (220, 60), (285, 56), (330, 42), (352, 22), (358, 0)]
        case .mmo:
            profile = [(30, 0), (46, 34), (80, 56), (130, 64), (200, 70), (265, 72), (320, 62), (352, 40), (366, 0)]
            sideDepth = (10, 0.11)
        default:
            profile = [(30, 0), (44, 32), (76, 54), (128, 62), (195, 66), (262, 66), (316, 58), (350, 38), (366, 0)]
        }
        func thickness(_ y: CGFloat) -> CGFloat { sideDepth.0 + sideDepth.1 * (y - 30) }

        // Top face: down the right side, back up the left.
        var topPoints: [CGPoint] = profile.map { CGPoint(x: cx + $0.1, y: $0.0) }
        topPoints += profile.reversed().dropFirst().dropLast().map { CGPoint(x: cx - $0.1, y: $0.0) }
        // The right side and nose coincide with the top face; the left side and back push out.
        var outlinePoints: [CGPoint] = profile.map { CGPoint(x: cx + $0.1 + 0.6, y: $0.0 + max(0, $0.0 - 290) * 0.12) }
        outlinePoints += profile.reversed().dropFirst().dropLast().map { p in
            CGPoint(x: cx - p.1 - thickness(p.0), y: p.0 + 2 + max(0, p.0 - 260) * 0.15)
        }
        let top0 = smooth(topPoints)
        let top = top0.applying(t)
        let outline = smooth(outlinePoints).applying(t)

        func half(at y: CGFloat) -> CGFloat {
            for i in 1..<profile.count where profile[i].0 >= y {
                let a = profile[i - 1], b = profile[i]
                let f = (y - a.0) / max(b.0 - a.0, 1)
                return a.1 + (b.1 - a.1) * f
            }
            return 0
        }
        let cut: CGFloat = shape == .gaming ? 165 : 160
        let (leftPanel, rightPanel) = panels(top: top0, cx: cx, leftCut: cut, rightCut: cut, dip: 12)

        let rimPoints = stride(from: CGFloat(200), through: profile.last!.0 - 6, by: 24).map { y in
            CGPoint(x: cx - half(at: y) - thickness(y) * 0.45, y: y + 4 + max(0, y - 260) * 0.08)
        } + [CGPoint(x: cx - 10, y: profile.last!.0 + 6), CGPoint(x: cx + 30, y: profile.last!.0 + 2)]
        let rim = smooth(rimPoints, closed: false).applying(t)

        var spots = [
            spot("left", "Left button", 0, .shellRegion, leftPanel),
            spot("right", "Right button", 1, .shellRegion, rightPanel),
            spot("middle", "Wheel (click and scroll)", 2, .wheel, part(center: CGPoint(x: cx, y: 88), size: CGSize(width: 16, height: 50))),
        ]
        // Side buttons sit on the thumb side, between the top edge and the outline, following its slope.
        func side(_ y: CGFloat, length: CGFloat = 30) -> (CGPoint, CGFloat) {
            (CGPoint(x: cx - half(at: y) - thickness(y) * 0.5, y: y), thickness(y) * 0.7)
        }
        switch shape {
        case .gaming, .everyday, .ambidextrous:
            let (f, fw) = side(166), (b, bw) = side(202)
            spots += [
                spot("forward", "Forward button", 4, .button, part(center: f, size: CGSize(width: max(fw, 7), height: 30), angle: 4)),
                spot("back", "Back button", 3, .button, part(center: b, size: CGSize(width: max(bw, 7), height: 30), angle: 4)),
            ]
            if shape == .gaming {
                spots.append(spot("dpi", "DPI button", nil, .button, part(center: CGPoint(x: cx, y: 132), size: CGSize(width: 12, height: 15))))
            }
            if shape == .ambidextrous {
                spots += [
                    spot("forward2", "Forward button (right side)", nil, .button,
                         part(center: CGPoint(x: cx + half(at: 166) - 1, y: 166), size: CGSize(width: 6, height: 30), angle: -4)),
                    spot("back2", "Back button (right side)", nil, .button,
                         part(center: CGPoint(x: cx + half(at: 202) - 1, y: 202), size: CGSize(width: 6, height: 30), angle: -4)),
                ]
            }
        case .mmo:
            for row in 0..<4 {
                for col in 0..<3 {
                    let y = CGFloat(158 + row * 21)
                    let x = cx - half(at: y) - thickness(y) + 6 + CGFloat(col) * (thickness(y) - 4) / 2.6
                    spots.append(spot("side\(row * 3 + col + 1)", "Side button \(row * 3 + col + 1)", nil, .button,
                                      part(center: CGPoint(x: x + 4, y: y), size: CGSize(width: 9, height: 15), angle: 6)))
                }
            }
        case .basic, .productivity, .travel, .vertical, .trackball:
            break
        }
        let well = part(center: CGPoint(x: cx, y: 88), size: CGSize(width: 26, height: 62))
        return MouseArt(silhouette: outline, topFace: top, contours: [rim, well],
                        highlight: CGRect(x: cx + 12, y: 170, width: 40, height: 110).applying(t),
                        shadow: CGRect(x: cx - 105, y: profile.last!.0 - 34, width: 210, height: 44).applying(t),
                        hotspots: spots)
    }
}
