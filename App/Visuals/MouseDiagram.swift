import SwiftUI

/// A top-down drawing of a mouse with clickable hotspots for each control (PRD F9, setup templates).
///
/// Drawn entirely by Glide in code (PRD rule 3: no Logitech artwork). The outline comes from the device
/// file's `template`, and only controls the mouse actually has get a hotspot.
///
/// - `selected` glows in the accent color: "this is what you're editing".
/// - `pressed` fills in: "you're pressing this right now" (live, from the event tap).
/// - `wheelPulse` shows a short arrow next to the wheel while it's turning.
struct MouseDiagram: View {
    let layout: MouseLayout
    var selected: String?
    var pressed: Set<String> = []
    var wheelPulse: LiveInput.WheelDirection?
    var onSelect: ((MouseHotspot) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / MouseLayout.canvas.width, proxy.size.height / MouseLayout.canvas.height)
            let offset = CGPoint(x: (proxy.size.width - MouseLayout.canvas.width * scale) / 2,
                                 y: (proxy.size.height - MouseLayout.canvas.height * scale) / 2)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    context.translateBy(x: offset.x, y: offset.y)
                    context.scaleBy(x: scale, y: scale)
                    draw(in: &context)
                }
                ForEach(layout.hotspots) { spot in
                    let frame = spot.hitRect
                    Button {
                        onSelect?(spot)
                    } label: {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(width: frame.width * scale, height: frame.height * scale)
                    .offset(x: offset.x + frame.minX * scale, y: offset.y + frame.minY * scale)
                    .help(spot.label)
                    .accessibilityLabel(spot.label)
                    .accessibilityValue(accessibilityValue(for: spot))
                    .accessibilityAddTraits(selected == spot.id ? .isSelected : [])
                    .disabled(onSelect == nil)
                }
            }
        }
        .aspectRatio(MouseLayout.canvas.width / MouseLayout.canvas.height, contentMode: .fit)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: pressed)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selected)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mouse diagram")
    }

    private func accessibilityValue(for spot: MouseHotspot) -> String {
        var parts: [String] = []
        if selected == spot.id { parts.append("selected") }
        if pressed.contains(spot.id) { parts.append("pressed") }
        return parts.joined(separator: ", ")
    }

    // MARK: Drawing

    private var shellFill: Color { colorScheme == .dark ? Color(white: 0.20) : Color(white: 0.96) }
    private var shellStroke: Color { colorScheme == .dark ? Color(white: 0.45) : Color(white: 0.62) }
    private var partFill: Color { colorScheme == .dark ? Color(white: 0.30) : Color(white: 0.86) }

    private func draw(in context: inout GraphicsContext) {
        let shell = layout.shell

        // Soft shadow, then the body.
        var shadowed = context
        shadowed.addFilter(.shadow(color: .black.opacity(colorScheme == .dark ? 0.5 : 0.18), radius: 10, y: 6))
        shadowed.fill(shell, with: .color(shellFill))

        // Left and right button areas light up by clipping the body to their region.
        for spot in layout.hotspots where spot.style == .shellRegion {
            if let fill = highlight(for: spot) {
                var clipped = context
                clipped.clip(to: Path(spot.rect))
                clipped.fill(shell, with: .color(fill))
            }
        }

        context.stroke(shell, with: .color(shellStroke), lineWidth: 1.5)
        context.stroke(layout.seams, with: .color(shellStroke.opacity(0.8)), lineWidth: 1)

        for spot in layout.hotspots where spot.style != .shellRegion {
            let path = spot.path
            context.fill(path, with: .color(highlight(for: spot) ?? partFill))
            context.stroke(path, with: .color(selected == spot.id ? Color.accentColor : shellStroke), lineWidth: selected == spot.id ? 2.5 : 1)
            if spot.style == .wheel || spot.style == .thumbWheel {
                context.stroke(ribs(for: spot), with: .color(shellStroke.opacity(0.55)), lineWidth: 0.8)
            }
        }

        // Selected shell regions get an accent outline on top.
        for spot in layout.hotspots where spot.style == .shellRegion && selected == spot.id {
            var clipped = context
            clipped.clip(to: Path(spot.rect))
            clipped.stroke(shell, with: .color(.accentColor), lineWidth: 3)
        }

        if let wheelPulse, let wheel = layout.hotspots.first(where: { $0.style == .wheel }) {
            drawArrow(wheelPulse, near: wheel.rect, in: &context)
        }
    }

    private func highlight(for spot: MouseHotspot) -> Color? {
        if pressed.contains(spot.id) { return Color.accentColor.opacity(0.85) }
        if selected == spot.id { return Color.accentColor.opacity(0.22) }
        return nil
    }

    /// Ridges on wheels: across for the main wheel, along for the thumb wheel.
    private func ribs(for spot: MouseHotspot) -> Path {
        var path = Path()
        let r = spot.rect.insetBy(dx: 3, dy: 3)
        if spot.style == .wheel {
            var y = r.minY + 4
            while y < r.maxY - 2 { path.move(to: CGPoint(x: r.minX, y: y)); path.addLine(to: CGPoint(x: r.maxX, y: y)); y += 6 }
        } else {
            var y = r.minY + 3
            while y < r.maxY - 1 { path.move(to: CGPoint(x: r.minX, y: y)); path.addLine(to: CGPoint(x: r.maxX, y: y)); y += 4 }
        }
        return path
    }

    private func drawArrow(_ direction: LiveInput.WheelDirection, near rect: CGRect, in context: inout GraphicsContext) {
        var path = Path()
        let size: CGFloat = 9
        let c: CGPoint
        switch direction {
        // Up and down sit beside the wheel, so they never cover the button behind it.
        case .up:
            c = CGPoint(x: rect.maxX + 16, y: rect.minY + 8)
            path.move(to: CGPoint(x: c.x - size, y: c.y + size / 2)); path.addLine(to: c); path.addLine(to: CGPoint(x: c.x + size, y: c.y + size / 2))
        case .down:
            c = CGPoint(x: rect.maxX + 16, y: rect.maxY - 8)
            path.move(to: CGPoint(x: c.x - size, y: c.y - size / 2)); path.addLine(to: c); path.addLine(to: CGPoint(x: c.x + size, y: c.y - size / 2))
        case .left:
            c = CGPoint(x: rect.minX - 12, y: rect.midY)
            path.move(to: CGPoint(x: c.x + size / 2, y: c.y - size)); path.addLine(to: c); path.addLine(to: CGPoint(x: c.x + size / 2, y: c.y + size))
        case .right:
            c = CGPoint(x: rect.maxX + 12, y: rect.midY)
            path.move(to: CGPoint(x: c.x - size / 2, y: c.y - size)); path.addLine(to: c); path.addLine(to: CGPoint(x: c.x - size / 2, y: c.y + size))
        }
        context.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }
}

/// One control drawn on the diagram.
struct MouseHotspot: Identifiable, Equatable {
    enum Style { case shellRegion, button, wheel, thumbWheel, pad }

    /// The device file's control ID ("left", "back", "gesture", ...).
    let id: String
    let label: String
    /// The CGMouseButton (or virtual) number, if this control is a button Glide can see.
    let button: Int?
    let style: Style
    let rect: CGRect

    var path: Path {
        switch style {
        case .pad: Path(ellipseIn: rect)
        case .shellRegion: Path(rect)
        default: Path(roundedRect: rect, cornerRadius: min(rect.width, rect.height) / 2.4)
        }
    }

    /// Small parts get a bigger target, so they're easy to click.
    var hitRect: CGRect {
        style == .shellRegion ? rect : rect.insetBy(dx: min(0, rect.width - 26) / 2, dy: min(0, rect.height - 26) / 2)
    }
}

/// The outline and control positions for one mouse template, in a 220 × 300 drawing space.
struct MouseLayout: Equatable {
    enum Shape: String { case productivity, everyday, gaming, basic }

    static let canvas = CGSize(width: 220, height: 300)

    let shape: Shape
    let hotspots: [MouseHotspot]

    static func == (a: MouseLayout, b: MouseLayout) -> Bool { a.shape == b.shape && a.hotspots == b.hotspots }

    /// - Parameters:
    ///   - template: the device file's template ("productivity", "gaming", ...). Unknown mice get "everyday".
    ///   - controls: control IDs the mouse has. Nil means "unknown, show the template's usual set".
    static func make(template: String?, controls: Set<String>?) -> MouseLayout {
        let shape = Shape(rawValue: template ?? "") ?? (controls?.contains("gesture") == true ? .productivity : .everyday)
        let all = candidates(for: shape)
        let visible = controls.map { ids in all.filter { ids.contains($0.id) || $0.id == "left" || $0.id == "right" } } ?? all
        return MouseLayout(shape: shape, hotspots: visible)
    }

    private static func candidates(for shape: Shape) -> [MouseHotspot] {
        func spot(_ id: String, _ label: String, _ button: Int?, _ style: MouseHotspot.Style, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> MouseHotspot {
            MouseHotspot(id: id, label: label, button: button, style: style, rect: CGRect(x: x, y: y, width: w, height: h))
        }
        var spots = [
            spot("left", "Left button", 0, .shellRegion, 0, 0, 110, 126),
            spot("right", "Right button", 1, .shellRegion, 110, 0, 110, 126),
            spot("middle", "Wheel (click and scroll)", 2, .wheel, 101, 36, 18, 52),
        ]
        switch shape {
        case .productivity:
            spots += [
                spot("smartshift", "SmartShift button", 25, .button, 103, 98, 14, 16),
                spot("thumbwheel", "Thumb wheel", 26, .thumbWheel, 31, 132, 15, 38),
                spot("forward", "Forward button", 4, .button, 27, 178, 22, 13),
                spot("back", "Back button", 3, .button, 24, 195, 22, 13),
                spot("gesture", "Gesture button", 24, .pad, 22, 222, 32, 20),
            ]
        case .gaming:
            spots += [
                spot("dpi", "DPI button", nil, .button, 103, 98, 14, 16),
                spot("forward", "Forward button", 4, .button, 36, 140, 13, 26),
                spot("back", "Back button", 3, .button, 36, 170, 13, 26),
            ]
        case .everyday:
            spots += [
                spot("forward", "Forward button", 4, .button, 36, 140, 13, 26),
                spot("back", "Back button", 3, .button, 36, 170, 13, 26),
            ]
        case .basic:
            break
        }
        return spots
    }

    var shell: Path {
        var p = Path()
        switch shape {
        case .productivity:
            // Right-handed, with a wide thumb rest flaring out at the lower left.
            p.move(to: CGPoint(x: 110, y: 12))
            p.addCurve(to: CGPoint(x: 178, y: 70), control1: CGPoint(x: 150, y: 10), control2: CGPoint(x: 175, y: 35))
            p.addCurve(to: CGPoint(x: 182, y: 190), control1: CGPoint(x: 184, y: 110), control2: CGPoint(x: 186, y: 150))
            p.addCurve(to: CGPoint(x: 120, y: 292), control1: CGPoint(x: 178, y: 250), control2: CGPoint(x: 160, y: 290))
            p.addCurve(to: CGPoint(x: 52, y: 262), control1: CGPoint(x: 85, y: 294), control2: CGPoint(x: 62, y: 282))
            p.addCurve(to: CGPoint(x: 14, y: 214), control1: CGPoint(x: 44, y: 246), control2: CGPoint(x: 10, y: 236))
            p.addCurve(to: CGPoint(x: 40, y: 150), control1: CGPoint(x: 18, y: 190), control2: CGPoint(x: 34, y: 170))
            p.addCurve(to: CGPoint(x: 46, y: 64), control1: CGPoint(x: 44, y: 120), control2: CGPoint(x: 40, y: 90))
            p.addCurve(to: CGPoint(x: 110, y: 12), control1: CGPoint(x: 52, y: 30), control2: CGPoint(x: 80, y: 12))
        default:
            // Symmetric egg shape.
            p.move(to: CGPoint(x: 110, y: 14))
            p.addCurve(to: CGPoint(x: 172, y: 90), control1: CGPoint(x: 150, y: 14), control2: CGPoint(x: 170, y: 45))
            p.addCurve(to: CGPoint(x: 174, y: 200), control1: CGPoint(x: 176, y: 130), control2: CGPoint(x: 178, y: 165))
            p.addCurve(to: CGPoint(x: 110, y: 292), control1: CGPoint(x: 170, y: 260), control2: CGPoint(x: 145, y: 292))
            p.addCurve(to: CGPoint(x: 46, y: 200), control1: CGPoint(x: 75, y: 292), control2: CGPoint(x: 50, y: 260))
            p.addCurve(to: CGPoint(x: 48, y: 90), control1: CGPoint(x: 42, y: 165), control2: CGPoint(x: 44, y: 130))
            p.addCurve(to: CGPoint(x: 110, y: 14), control1: CGPoint(x: 50, y: 45), control2: CGPoint(x: 70, y: 14))
        }
        p.closeSubpath()
        return p
    }

    /// The split between the two main buttons and the line where they end.
    var seams: Path {
        var p = Path()
        p.move(to: CGPoint(x: 110, y: 14)); p.addLine(to: CGPoint(x: 110, y: 34))
        p.move(to: CGPoint(x: 110, y: 90)); p.addLine(to: CGPoint(x: 110, y: 126))
        let left: CGFloat = shape == .productivity ? 44 : 47
        let right: CGFloat = shape == .productivity ? 183 : 174
        p.move(to: CGPoint(x: left, y: 120))
        p.addQuadCurve(to: CGPoint(x: right, y: 120), control: CGPoint(x: 110, y: 136))
        return p
    }
}
