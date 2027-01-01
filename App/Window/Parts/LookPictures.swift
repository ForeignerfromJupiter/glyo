import GestureEmulation
import GlyoModel
import SwiftUI

/// The small drawings of arrows and of the light around them, in the window. They're the same drawings as on the pointer.
@MainActor
enum LookPictures {
    /// Pixels to a point.
    private static let detail = 3.0
    private static var kept: [String: CGImage] = [:]

    /// The window is closed.
    static func forget() { kept = [:] }

    private static func keep(_ key: String, _ make: () -> CGImage?) -> CGImage? {
        if let image = kept[key] { return image }
        let image = make()
        kept[key] = image
        return image
    }

    /// One pointer with its shadow or its light, in a box of `box(kind)` times `scale`. Nil: the Mac's own arrow.
    static func pointer(_ arrow: PointerArrow?, _ kind: PointerKind = .arrow, scale: Double, glows: Bool = false) -> CGImage? {
        keep("\(arrow?.rawValue ?? "mac") \(kind.rawValue) \(scale) \(glows)") {
            let size = room(kind, glows: glows, scale: scale)
            return EffectsArt.image(size, scale: detail) { c in
                guard let arrow else { return macsOwn(c, tip: CGPoint(x: kind.tip.x * scale, y: kind.tip.y * scale), scale: scale) }
                guard let drawing = PointerArtist.drawing(kind, arrow), let whole = PointerArtist.dressed(drawing, kind, glows: glows) else { return }
                c.interpolationQuality = .high
                // The drawing has y going down already.
                c.translateBy(x: 0, y: size.height)
                c.scaleBy(x: 1, y: -1)
                c.draw(whole, in: CGRect(origin: .zero, size: size))
            }
        }
    }

    static func room(_ kind: PointerKind, glows: Bool, scale: Double) -> CGSize {
        let more = glows ? 2 * PointerArtist.glowRoom : 0
        return CGSize(width: (kind.box.width + more) * scale, height: (kind.box.height + more) * scale)
    }

    /// Only a drawing for this window. Glyo never puts it on the pointer: the real one is macOS's.
    private static func macsOwn(_ c: CGContext, tip: CGPoint, scale: Double) {
        let p = CGMutablePath()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: 0, y: 15.9))
        p.addLine(to: CGPoint(x: 3.62, y: 12.5))
        p.addLine(to: CGPoint(x: 5.72, y: 17.45))
        p.addCurve(to: CGPoint(x: 6.75, y: 17.88), control1: CGPoint(x: 5.9, y: 17.88), control2: CGPoint(x: 6.35, y: 18.05))
        p.addLine(to: CGPoint(x: 7.7, y: 17.48))
        p.addCurve(to: CGPoint(x: 8.1, y: 16.45), control1: CGPoint(x: 8.1, y: 17.3), control2: CGPoint(x: 8.28, y: 16.86))
        p.addLine(to: CGPoint(x: 5.98, y: 11.5))
        p.addLine(to: CGPoint(x: 11.05, y: 11.5))
        p.closeSubpath()
        c.translateBy(x: tip.x, y: tip.y)
        c.scaleBy(x: scale, y: scale)
        c.setLineJoin(.round)
        c.saveGState()
        // A shadow is in pixels, and y goes up for it.
        c.setShadow(offset: CGSize(width: 0, height: -0.9 * scale * detail), blur: 1.9 * scale * detail, color: CGColor(gray: 0, alpha: 0.34))
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.setStrokeColor(CGColor(gray: 1, alpha: 1))
        c.setLineWidth(2.5)
        c.addPath(p)
        c.drawPath(using: .fillStroke)
        c.endTransparencyLayer()
        c.restoreGState()
        c.setFillColor(CGColor(gray: 0, alpha: 1))
        c.setStrokeColor(CGColor(gray: 0, alpha: 1))
        c.setLineWidth(0.3)
        c.addPath(p)
        c.drawPath(using: .fillStroke)
    }

    static let tile = CGSize(width: 60, height: 56)

    /// The dark of Spotlight goes to the edges of its tile, whatever its width.
    private static let past = 20.0
    static func size(_ effect: PointerEffect) -> CGSize { effect == .spotlight ? CGSize(width: tile.width + 2 * past, height: 62) : tile }

    /// What an effect does, in a tile. Nil: nothing is around the pointer.
    static func effect(_ effect: PointerEffect, glowsInPicture: Bool) -> CGImage? {
        // With one of Glyo's arrows, the light is part of the arrow.
        if effect == .glow, glowsInPicture { return nil }
        return keep("effect \(effect.rawValue)") {
            EffectsArt.image(size(effect), scale: detail) { c in
                switch effect {
                case .thread:
                    EffectsArt.thread(c, (0...30).map { i in
                        let t = Double(i) / 30
                        return CGPoint(x: 38 - t * 33, y: 18 + sin(t * 3.5) * 22 * (1 - t * 0.2) + t * 6)
                    }, width: 5)
                case .clicks:
                    EffectsArt.wave(c, CGPoint(x: 25, y: 22), radius: 19, band: 10, opacity: 0.7)
                    EffectsArt.drop(c, CGPoint(x: 25, y: 22), radius: 8.5, opacity: 1)
                case .scroll:
                    c.translateBy(x: 17, y: 27)
                    EffectsArt.wheel(c, turn: 0.35, isSideways: false, deviceScale: detail)
                case .glow: EffectsArt.glow(c, CGPoint(x: 28, y: 26), radius: 22, opacity: 0.62)
                case .spotlight: EffectsArt.spotlight(c, CGPoint(x: 30 + past, y: 27), radius: 17)
                case .lines: EffectsArt.lines(c, in: tile, CGPoint(x: 24.5, y: 21.5), gap: 6, fade: 5)
                }
            }
        }
    }

    /// Where the tip stands in the tile of an effect.
    static func tip(_ effect: PointerEffect?) -> CGPoint {
        switch effect {
        case nil, .glow: CGPoint(x: 24, y: 18)
        case .thread: CGPoint(x: 38, y: 18)
        case .clicks: CGPoint(x: 25, y: 22)
        case .scroll: CGPoint(x: 34, y: 18)
        case .spotlight: CGPoint(x: 27, y: 21)
        case .lines: CGPoint(x: 24.5, y: 21.5)
        }
    }
}

/// An arrow with its tip at a point of whatever it stands in.
struct PointerDrawing: View {
    let arrow: PointerArrow?
    var kind = PointerKind.arrow
    var scale = 1.0
    var glows = false
    /// Nil: only the picture, in its own box.
    var tip: CGPoint?

    var body: some View {
        if let image = LookPictures.pointer(arrow, kind, scale: scale, glows: glows) {
            let size = LookPictures.room(kind, glows: glows, scale: scale), room = glows ? PointerArtist.glowRoom : 0
            let picture = Image(decorative: image, scale: 1).resizable().frame(width: size.width, height: size.height)
            if let tip {
                picture.offset(x: tip.x - (kind.tip.x + room) * scale, y: tip.y - (kind.tip.y + room) * scale)
            } else {
                picture
            }
        }
    }
}
