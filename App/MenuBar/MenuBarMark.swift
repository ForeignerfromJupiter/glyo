import AppKit

/// Glyo's mark for the menu bar: the app icon's tilted mouse with its wheel cut out, drawn as a template image so macOS
/// tints it for light and dark menu bars. With a low battery it's red instead (Dec 31, Ashik's ask).
enum MenuBarMark {
    static func image(dimmed: Bool, lowBattery: Bool = false, description: String) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAlpha(dimmed ? 0.45 : 1)
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ctx.setFillColor((lowBattery ? NSColor(WindowTheme(dark: isDark).warning) : .black).cgColor)
            ctx.addPath(mouse)
            ctx.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = !lowBattery
        image.accessibilityDescription = description
        return image
    }

    /// In a box of 18 by 18, y grows downward: a mouse 10.8 wide and 16.2 high, turned 26 degrees to the left.
    private static var mouse: CGPath {
        let p = CGMutablePath()
        // mouse
        p.move(to: CGPoint(x: 5.449, y: 1.72))
        p.addCurve(to: CGPoint(x: 12.334, y: 3.949), control1: CGPoint(x: 8.264, y: 0.347), control2: CGPoint(x: 10.527, y: 1.045))
        p.addCurve(to: CGPoint(x: 15.08, y: 9.64), control1: CGPoint(x: 13.498, y: 5.905), control2: CGPoint(x: 14.517, y: 7.931))
        p.addCurve(to: CGPoint(x: 12.551, y: 16.28), control1: CGPoint(x: 16.134, y: 12.91), control2: CGPoint(x: 15.075, y: 15.049))
        p.addCurve(to: CGPoint(x: 5.761, y: 14.185), control1: CGPoint(x: 10.027, y: 17.511), control2: CGPoint(x: 7.689, y: 17.029))
        p.addCurve(to: CGPoint(x: 2.967, y: 8.518), control1: CGPoint(x: 4.761, y: 12.689), control2: CGPoint(x: 3.791, y: 10.639))
        p.addCurve(to: CGPoint(x: 5.449, y: 1.72), control1: CGPoint(x: 1.791, y: 5.306), control2: CGPoint(x: 2.634, y: 3.093))
        p.closeSubpath()
        // wheel: a hole
        p.move(to: CGPoint(x: 5.926, y: 5.548))
        p.addCurve(to: CGPoint(x: 6.501, y: 3.877), control1: CGPoint(x: 5.623, y: 4.928), control2: CGPoint(x: 5.881, y: 4.18))
        p.addCurve(to: CGPoint(x: 8.173, y: 4.452), control1: CGPoint(x: 7.122, y: 3.574), control2: CGPoint(x: 7.87, y: 3.832))
        p.addLine(to: CGPoint(x: 9.006, y: 6.16))
        p.addCurve(to: CGPoint(x: 8.43, y: 7.832), control1: CGPoint(x: 9.308, y: 6.781), control2: CGPoint(x: 9.051, y: 7.529))
        p.addCurve(to: CGPoint(x: 6.759, y: 7.256), control1: CGPoint(x: 7.81, y: 8.134), control2: CGPoint(x: 7.061, y: 7.877))
        p.closeSubpath()
        return p
    }
}
