import AppKit

/// Glyo's mark for the menu bar: the app icon's mouse and arc, drawn as a template image so macOS tints it
/// for light and dark menu bars. With a low battery it's red instead (Dec 31, Ashik's ask). Same shapes as `scripts/make-icon.swift`, scaled to 18 pt.
enum MenuBarMark {
    static func image(dimmed: Bool, lowBattery: Bool = false, description: String) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAlpha(dimmed ? 0.45 : 1)
            let ink = (lowBattery ? NSColor(WindowTheme(dark: NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua).warning) : .black).cgColor
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            let center = CGPoint(x: 9, y: 11.2)
            // Mouse body, with the wheel cut out.
            let h: CGFloat = 10.4
            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.addPath(mousePath(height: h))
            ctx.setFillColor(ink); ctx.fillPath()
            ctx.setBlendMode(.clear)
            ctx.addPath(CGPath(roundedRect: CGRect(x: -0.8, y: -h * 0.36, width: 1.6, height: h * 0.24),
                               cornerWidth: 0.8, cornerHeight: 0.8, transform: nil))
            ctx.fillPath()
            ctx.restoreGState()
            // The arc above it.
            ctx.setLineCap(.round)
            ctx.addArc(center: center, radius: 7.6, startAngle: -.pi * 0.8, endAngle: -.pi * 0.2, clockwise: false)
            ctx.setStrokeColor(ink); ctx.setLineWidth(1.6); ctx.strokePath()
            ctx.endTransparencyLayer()
            return true
        }
        image.isTemplate = !lowBattery
        image.accessibilityDescription = description
        return image
    }

    /// Narrow front, wide palm; centred on the origin (y grows downward).
    private static func mousePath(height h: CGFloat) -> CGPath {
        let w = h * 0.66
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: -h / 2))
        p.addCurve(to: CGPoint(x: w / 2, y: h * 0.04), control1: CGPoint(x: w * 0.4, y: -h / 2), control2: CGPoint(x: w / 2, y: -h * 0.27))
        p.addCurve(to: CGPoint(x: 0, y: h / 2), control1: CGPoint(x: w / 2, y: h * 0.34), control2: CGPoint(x: w * 0.33, y: h / 2))
        p.addCurve(to: CGPoint(x: -w / 2, y: h * 0.04), control1: CGPoint(x: -w * 0.33, y: h / 2), control2: CGPoint(x: -w / 2, y: h * 0.34))
        p.addCurve(to: CGPoint(x: 0, y: -h / 2), control1: CGPoint(x: -w / 2, y: -h * 0.27), control2: CGPoint(x: -w * 0.4, y: -h / 2))
        p.closeSubpath()
        return p
    }
}
