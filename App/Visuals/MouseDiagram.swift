import SwiftUI

/// A three-quarter line illustration of a mouse with clickable hotspots for each control (PRD F9, setup).
/// The art itself lives in `MouseArt`; this view draws it and its states.
///
/// States, each shown by more than color (PRD accessibility):
/// - `selected`: accent outline, "this is what you're editing".
/// - `pressed`: solid accent fill, "you're pressing it right now".
/// - `prompting` (setup): a slow accent pulse, or a thick static outline with Reduce Motion, "press this".
/// - `confirmed` (setup): green fill with a check mark, "got it".
/// - `skipped` (setup): dashed outline with a cross, "couldn't detect".
struct MouseDiagram: View {
    let layout: MouseLayout
    var selected: String?
    var pressed: Set<String> = []
    var wheelPulse: LiveInput.WheelDirection?
    var prompting: String?
    var confirmed: Set<String> = []
    var skipped: Set<String> = []
    var onSelect: ((MouseHotspot) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let canvas = MouseArt.canvas
            let scale = min(proxy.size.width / canvas.width, proxy.size.height / canvas.height)
            let offset = CGPoint(x: (proxy.size.width - canvas.width * scale) / 2, y: (proxy.size.height - canvas.height * scale) / 2)
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(paused: prompting == nil || reduceMotion)) { context in
                    Canvas { c, _ in
                        c.translateBy(x: offset.x, y: offset.y)
                        c.scaleBy(x: scale, y: scale)
                        draw(in: &c, time: context.date.timeIntervalSinceReferenceDate)
                    }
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
        .aspectRatio(MouseArt.canvas.width / MouseArt.canvas.height, contentMode: .fit)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: pressed)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selected)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mouse diagram")
    }

    private func accessibilityValue(for spot: MouseHotspot) -> String {
        var parts: [String] = []
        if prompting == spot.id { parts.append("press this now") }
        if confirmed.contains(spot.id) { parts.append("detected") }
        if skipped.contains(spot.id) { parts.append("not detected") }
        if selected == spot.id { parts.append("selected") }
        if pressed.contains(spot.id) { parts.append("pressed") }
        return parts.joined(separator: ", ")
    }

    // MARK: Palette: thin light lines on dark, or dark lines on light

    private var dark: Bool { colorScheme == .dark }
    private var line: Color { dark ? Color(white: 0.88) : Color(white: 0.22) }
    private var fineLine: Color { line.opacity(dark ? 0.45 : 0.4) }
    private var topLight: Color { dark ? Color(white: 0.25) : .white }
    private var topShade: Color { dark ? Color(white: 0.17) : Color(white: 0.93) }
    private var sideLight: Color { dark ? Color(white: 0.16) : Color(white: 0.93) }
    private var sideShade: Color { dark ? Color(white: 0.10) : Color(white: 0.84) }
    private var partFill: Color { dark ? Color(white: 0.30) : Color(white: 0.96) }
    private let good = Color.green

    // MARK: Drawing

    private func draw(in c: inout GraphicsContext, time: TimeInterval) {
        let art = layout.art
        if art.isLineArt {
            drawSkeleton(art, in: &c, time: time)
            return
        }

        // Contact shadow.
        var shadow = c
        shadow.addFilter(.blur(radius: 14))
        shadow.fill(Path(ellipseIn: art.shadow), with: .color(.black.opacity(dark ? 0.6 : 0.2)))

        // Body: side and rim first, darker toward the back left.
        let body = art.silhouette.boundingRect
        c.fill(art.silhouette, with: .linearGradient(Gradient(colors: [sideLight, sideShade]),
                                                    startPoint: CGPoint(x: body.maxX, y: body.minY),
                                                    endPoint: CGPoint(x: body.minX, y: body.maxY)))
        // Top shell: lit from the top right.
        let top = art.topFace.boundingRect
        c.fill(art.topFace, with: .linearGradient(Gradient(colors: [topLight, topShade]),
                                                 startPoint: CGPoint(x: top.maxX, y: top.minY),
                                                 endPoint: CGPoint(x: top.minX, y: top.maxY)))
        // A soft highlight on the crown.
        var glow = c
        glow.addFilter(.blur(radius: 18))
        glow.clip(to: art.topFace)
        glow.fill(Path(ellipseIn: art.highlight), with: .color(.white.opacity(dark ? 0.10 : 0.9)))

        // Button panels.
        for spot in layout.hotspots where spot.style == .shellRegion {
            c.fill(spot.path, with: .color(highlight(for: spot, time: time) ?? .white.opacity(dark ? 0.03 : 0.35)))
        }

        // Lines: outline strongest, then the top edge, then surface contours.
        c.stroke(art.silhouette, with: .color(line), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        c.stroke(art.topFace, with: .color(line.opacity(0.85)), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
        for contour in art.contours {
            c.stroke(contour, with: .color(fineLine), style: StrokeStyle(lineWidth: 1, lineCap: .round))
        }
        for spot in layout.hotspots where spot.style == .shellRegion {
            outline(spot.path, for: spot, in: &c, time: time, base: line.opacity(0.7), width: 1)
        }

        for spot in layout.hotspots where spot.style != .shellRegion {
            let path = spot.path
            if spot.style == .wheel || spot.style == .thumbWheel {
                drawWheel(spot, in: &c, time: time)
            } else {
                c.fill(path, with: .color(highlight(for: spot, time: time) ?? partFill))
            }
            outline(path, for: spot, in: &c, time: time, base: line, width: 1.1)
        }

        for spot in layout.hotspots {
            if confirmed.contains(spot.id) { badge(check: true, color: good, near: spot, in: &c) }
            if skipped.contains(spot.id) { badge(check: false, color: .orange, near: spot, in: &c) }
        }
        if let wheelPulse, let wheel = layout.hotspots.first(where: { $0.style == .wheel }) {
            drawArrow(wheelPulse, near: wheel.rect, in: &c)
        }
    }

    /// Traced line drawings, in the flat-shaded product-illustration style: every part a grey facet with a
    /// soft light-to-shadow fall-off, metal wheels, thin dark lines between parts. Color appears only on the
    /// part that's pressed, selected or being asked for.
    private func drawLineArt(_ art: MouseArt, in c: inout GraphicsContext, time: TimeInterval) {
        var shadow = c
        shadow.addFilter(.blur(radius: 16))
        shadow.fill(Path(ellipseIn: art.shadow), with: .color(.black.opacity(dark ? 0.6 : 0.18)))

        // Dark mode uses the tones as they are; light mode lifts them, so the mouse reads as light grey.
        func grey(_ tone: Double) -> Double { dark ? 0.06 + tone * 0.62 : min(0.97, 0.42 + tone * 0.95) }
        c.fill(art.silhouette, with: .color(Color(white: grey(0.4))))
        for facet in art.fills {
            let b = facet.path.boundingRect
            let g = grey(facet.tone)
            if facet.metal {
                // Brushed metal: bright band across the middle, darker toward the ends.
                c.fill(facet.path, with: .linearGradient(
                    Gradient(stops: [.init(color: Color(white: g * 0.62), location: 0), .init(color: Color(white: min(g * 1.35, 0.98)), location: 0.42),
                                     .init(color: Color(white: g * 0.95), location: 0.6), .init(color: Color(white: g * 0.55), location: 1)]),
                    startPoint: CGPoint(x: b.minX, y: b.minY), endPoint: CGPoint(x: b.maxX, y: b.maxY)))
            } else {
                // Light from the top right: each facet a touch brighter there.
                c.fill(facet.path, with: .linearGradient(Gradient(colors: [Color(white: min(g + 0.05, 1)), Color(white: max(g - 0.05, 0))]),
                                                        startPoint: CGPoint(x: b.maxX, y: b.minY), endPoint: CGPoint(x: b.minX, y: b.maxY)))
            }
        }

        drawGlassAndGloss(art, in: &c)

        for spot in layout.hotspots {
            if let fill = highlight(for: spot, time: time) { c.fill(spot.path, with: .color(fill)) }
        }
        let ink = dark ? Color(white: 0.06) : Color(white: 0.22)
        // Part edges come from the facets themselves, so lines and shading always line up exactly.
        for facet in art.fills where !facet.metal {
            c.stroke(facet.path, with: .color(ink), style: StrokeStyle(lineWidth: 0.9, lineJoin: .round))
        }
        for stroke in art.strokes {
            c.stroke(stroke, with: .color(ink.opacity(0.85)), style: StrokeStyle(lineWidth: 0.75, lineCap: .round, lineJoin: .round))
        }
        c.stroke(art.silhouette, with: .color(ink), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        drawRimLight(art, in: &c)
        for spot in layout.hotspots where selected == spot.id || prompting == spot.id || skipped.contains(spot.id) || confirmed.contains(spot.id) {
            outline(spot.path, for: spot, in: &c, time: time, base: .clear, width: 0)
        }
        for spot in layout.hotspots {
            if confirmed.contains(spot.id) { badge(check: true, color: good, near: spot, in: &c) }
            if skipped.contains(spot.id) { badge(check: false, color: .orange, near: spot, in: &c) }
        }
        if let wheelPulse, let wheel = layout.hotspots.first(where: { $0.style == .wheel }) {
            drawArrow(wheelPulse, near: wheel.rect, in: &c)
        }
    }

    // MARK: Skeleton (line art)

    /// The skeleton look: a see-through body drawn only with fine light lines. Edges facing the light are
    /// bright and the far side fades, a faint inner glow gives volume, and contour rings show the shell's
    /// curve. Lines are kept crisp: a thin sharp core with only a whisper of glow. Color appears only on the
    /// part that's pressed, selected or being asked for.
    private func drawSkeleton(_ art: MouseArt, in c: inout GraphicsContext, time: TimeInterval) {
        let b = art.silhouette.boundingRect
        let near = CGPoint(x: b.maxX, y: b.minY), far = CGPoint(x: b.minX, y: b.maxY)
        let ink: Color = dark ? .white : Color(white: 0.12)
        func depth(_ nearOpacity: Double, _ farOpacity: Double) -> GraphicsContext.Shading {
            .linearGradient(Gradient(colors: [ink.opacity(nearOpacity), ink.opacity(farOpacity)]), startPoint: near, endPoint: far)
        }

        // Ground: a wide soft pool, and a tighter, darker contact shadow right under the body.
        var ground = c
        ground.addFilter(.blur(radius: 26))
        ground.fill(Path(ellipseIn: art.shadow.insetBy(dx: -18, dy: -8)), with: .color(dark ? .white.opacity(0.055) : .black.opacity(0.11)))
        var contact = c
        contact.addFilter(.blur(radius: 9))
        contact.fill(Path(ellipseIn: art.shadow.insetBy(dx: b.width * 0.16, dy: 6).offsetBy(dx: 0, dy: -6)),
                     with: .color(dark ? .white.opacity(0.05) : .black.opacity(0.16)))

        // Volume: a solid body (so the ground never shows through), tinted and lit from the top right, falling off
        // toward the far side.
        c.fill(art.silhouette, with: .linearGradient(Gradient(colors: dark ? [Color(white: 0.075), Color(white: 0.025)] : [.white, Color(white: 0.93)]),
                                                     startPoint: near, endPoint: far))
        c.fill(art.silhouette, with: .linearGradient(Gradient(colors: [ink.opacity(dark ? 0.11 : 0.035), ink.opacity(dark ? 0.015 : 0.07)]),
                                                     startPoint: near, endPoint: far))
        var shell = c
        shell.clip(to: art.silhouette)
        // Rim light: the inside of the lit edge glows, the far edge sinks into shadow.
        var rim = shell
        rim.addFilter(.blur(radius: 7))
        rim.stroke(art.silhouette, with: .linearGradient(Gradient(stops: [.init(color: ink.opacity(dark ? 0.30 : 0.0), location: 0),
                                                                          .init(color: ink.opacity(0), location: 0.55)]),
                                                         startPoint: near, endPoint: far), lineWidth: 16)
        var falloff = shell
        falloff.addFilter(.blur(radius: 12))
        falloff.stroke(art.silhouette, with: .linearGradient(Gradient(stops: [.init(color: .black.opacity(0), location: 0.45),
                                                                              .init(color: .black.opacity(dark ? 0.55 : 0.10), location: 1)]),
                                                             startPoint: near, endPoint: far), lineWidth: 30)
        // A soft specular bloom on the crown.
        var bloom = shell
        bloom.addFilter(.blur(radius: 22))
        bloom.fill(Path(ellipseIn: art.highlight), with: .color(dark ? .white.opacity(0.09) : .white.opacity(0.9)))

        // Wireframe: lines that wrap the shell. Rings follow the outline, closing in on the crown and bunching
        // toward the edge (where the surface turns away); meridians sweep from the crown out to the edge with a
        // slight twist. Buttons stay clean, and the mesh is brightest on the lit side.
        let crown = CGPoint(x: b.minX + b.width * 0.58, y: b.minY + b.height * 0.62)
        var mesh = shell
        for spot in layout.hotspots where spot.style != .shellRegion {
            mesh.clip(to: spot.path, options: .inverse)
        }
        let rings = 11
        for k in 1...rings {
            let f = pow(CGFloat(k) / CGFloat(rings + 1), 1.35)
            let s = 1 - f
            let t = CGAffineTransform(translationX: crown.x, y: crown.y).scaledBy(x: s, y: s).translatedBy(x: -crown.x, y: -crown.y)
            mesh.stroke(art.silhouette.applying(t), with: depth(dark ? 0.30 : 0.22, dark ? 0.06 : 0.05), lineWidth: 0.45)
        }
        var edge: [CGPoint] = []
        art.silhouette.forEach { element in
            switch element {
            case .move(let p), .line(let p): edge.append(p)
            case .quadCurve(let p, _): edge.append(p)
            case .curve(let p, _, _): edge.append(p)
            default: break
            }
        }
        if edge.count > 8 {
            // Even spacing along the outline.
            var lengths: [CGFloat] = [0]
            for i in 1..<edge.count { lengths.append(lengths[i - 1] + hypot(edge[i].x - edge[i - 1].x, edge[i].y - edge[i - 1].y)) }
            let total = lengths.last ?? 1
            let meridians = 18
            var meridianPath = Path()
            var j = 0
            for m in 0..<meridians {
                let target = total * CGFloat(m) / CGFloat(meridians)
                while j < lengths.count - 1 && lengths[j + 1] < target { j += 1 }
                let end = edge[j]
                let dx = end.x - crown.x, dy = end.y - crown.y
                var first = true
                for step in 0...16 {
                    let u = CGFloat(step) / 16
                    let twist = 0.22 * (1 - u) * (1 - u)          // a slight swirl near the crown, straightening at the edge
                    let r = 0.42 + 0.58 * u   // start well out from the crown, so lines never meet in a point
                    let px = crown.x + (dx * cos(twist) - dy * sin(twist)) * r
                    let py = crown.y + (dx * sin(twist) + dy * cos(twist)) * r
                    if first { meridianPath.move(to: CGPoint(x: px, y: py)); first = false } else { meridianPath.addLine(to: CGPoint(x: px, y: py)) }
                }
            }
            mesh.stroke(meridianPath, with: depth(dark ? 0.18 : 0.14, dark ? 0.04 : 0.03), lineWidth: 0.4)
        }

        // The top shell (the main buttons) faces the light: it catches a broad sheen the sides don't.
        var top = Path()
        for spot in layout.hotspots where spot.style == .shellRegion { top.addPath(spot.path) }
        if !top.isEmpty {
            let tb = top.boundingRect
            var sheen = shell
            sheen.clip(to: top)
            sheen.fill(top, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(dark ? 0.075 : 0.75), location: 0),
                                                                   .init(color: .white.opacity(dark ? 0.02 : 0.2), location: 0.6),
                                                                   .init(color: .white.opacity(0), location: 1)]),
                                                  startPoint: CGPoint(x: tb.maxX, y: tb.minY), endPoint: CGPoint(x: tb.minX, y: tb.maxY)))
        }
        // Shell thickness: a fine second line just inside the lit edge.
        var innerEdge = shell
        innerEdge.clip(to: art.silhouette.strokedPath(StrokeStyle(lineWidth: 4.4, lineJoin: .round)), options: .inverse)
        innerEdge.stroke(art.silhouette, with: .linearGradient(Gradient(stops: [.init(color: ink.opacity(dark ? 0.42 : 0.30), location: 0),
                                                                                .init(color: ink.opacity(0), location: 0.6)]),
                                                               startPoint: near, endPoint: far), lineWidth: 5.6)

        // Buttons and other parts read as separate pieces: a slightly denser glass with a lit inner edge.
        for spot in layout.hotspots where spot.style != .shellRegion && spot.style != .wheel && spot.style != .thumbWheel {
            let r = spot.path.boundingRect
            c.fill(spot.path, with: .linearGradient(Gradient(colors: dark ? [ink.opacity(0.14), ink.opacity(0.04)] : [.white.opacity(0.9), Color(white: 0.9).opacity(0.5)]),
                                                    startPoint: CGPoint(x: r.maxX, y: r.minY), endPoint: CGPoint(x: r.minX, y: r.maxY)))
            var inner = c
            inner.clip(to: spot.path)
            inner.addFilter(.blur(radius: 2.5))
            inner.stroke(spot.path, with: .linearGradient(Gradient(colors: [ink.opacity(dark ? 0.35 : 0), ink.opacity(0)]),
                                                          startPoint: CGPoint(x: r.maxX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.midY)),
                         lineWidth: 5)
        }

        // Pressed / selected / asked-for parts.
        for spot in layout.hotspots where highlight(for: spot, time: time) != nil {
            let strength = pressed.contains(spot.id) ? 1.0 : (prompting == spot.id ? pulse(time) : 0.75)
            c.fill(spot.path, with: .color(MouseDiagram.active.opacity(0.32 * strength)))
            var glow = c
            glow.addFilter(.blur(radius: 4))
            glow.stroke(spot.path, with: .color(MouseDiagram.active.opacity(0.85 * strength)), lineWidth: 2.5)
        }

        // Edges. Traced edges stop at the designed slots (cut-outs), so nothing crosses an opening;
        // designed shapes and straight seams are drawn exactly as designed.

        var traced = Path(), designed = Path()
        for facet in art.fills {
            if facet.hidden { continue }
            if facet.designed { designed.addPath(facet.path) } else { traced.addPath(facet.path) }
        }
        for stroke in art.strokes { traced.addPath(stroke) }
        var seams = Path()
        for line in art.lines { seams.addPath(line) }
        var outside = c
        for facet in art.fills where facet.cutout {
            // Hide traced lines inside each slot and in a thin margin around it, so only the slot's own edge shows.
            outside.clip(to: facet.path, options: .inverse)
            outside.clip(to: facet.path.strokedPath(StrokeStyle(lineWidth: 3.2)), options: .inverse)
        }
        // Engraved seams: every part line casts a soft shadow away from the light, so it reads as a real gap.
        let away = CGAffineTransform(translationX: -0.9, y: 1.0)
        var groove = outside
        groove.clip(to: art.silhouette)
        groove.addFilter(.blur(radius: 1.4))
        // Light mode shows gaps with a bright lip only: a shadow there leaves pale patches where slots hide lines.
        let grooveInk = Color.black.opacity(dark ? 0.85 : 0)
        groove.stroke(traced.applying(away), with: .color(grooveInk), lineWidth: 2.2)
        // Designed parts (buttons, keys) keep their face clean: their gap shadow falls only on the body around them.
        var grooveAround = groove
        grooveAround.clip(to: designed, options: .inverse)
        grooveAround.stroke(designed.applying(away), with: .color(grooveInk), lineWidth: 2.2)
        groove.stroke(seams.applying(away), with: .color(grooveInk), lineWidth: 2.2)
        if !dark {
            // On light surfaces the lit lip of each gap shows as a thin bright line.
            var lip = outside
            lip.clip(to: art.silhouette)
            let toward = CGAffineTransform(translationX: 0.8, y: -0.8)
            lip.stroke(traced.applying(toward), with: .color(.white.opacity(0.9)), lineWidth: 0.8)
            lip.stroke(designed.applying(toward), with: .color(.white.opacity(0.9)), lineWidth: 0.8)
        }
        // Wheels sit in a recess: a shadow pools around them on the side away from the light.
        for facet in art.fills where facet.metal {
            var recess = c
            recess.clip(to: facet.path, options: .inverse)
            recess.addFilter(.blur(radius: 3))
            recess.fill(facet.path.applying(CGAffineTransform(translationX: -1.6, y: 1.8)), with: .color(.black.opacity(dark ? 0.9 : 0.28)))
        }
        if dark {
            var glow = outside
            glow.addFilter(.blur(radius: 1.3))
            glow.stroke(traced, with: depth(0.32, 0.06), lineWidth: 1.6)
            var designedGlow = c
            designedGlow.addFilter(.blur(radius: 1.3))
            designedGlow.stroke(designed, with: depth(0.32, 0.06), lineWidth: 1.6)
            designedGlow.stroke(art.silhouette, with: depth(0.5, 0.1), lineWidth: 2.4)
        }
        let edgeShading = depth(dark ? 0.95 : 0.9, dark ? 0.35 : 0.4)
        outside.stroke(traced, with: edgeShading, style: StrokeStyle(lineWidth: 0.65, lineJoin: .round))
        c.stroke(designed, with: edgeShading, style: StrokeStyle(lineWidth: 0.65, lineCap: .round, lineJoin: .round))
        // Designed seams and button cuts stay on the body.
        var onBody = c
        onBody.clip(to: art.silhouette.strokedPath(StrokeStyle(lineWidth: 2)).union(art.silhouette))
        onBody.clip(to: art.silhouette)
        onBody.stroke(seams, with: edgeShading, style: StrokeStyle(lineWidth: 0.65, lineCap: .round))
        for facet in art.fills where facet.metal {
            // The wheel is solid and sits above the shell: it hides any line behind it, then gets its own edge.
            c.fill(facet.path, with: .color(dark ? Color(white: 0.06) : Color(white: 0.97)))
            c.stroke(facet.path, with: edgeShading, style: StrokeStyle(lineWidth: 0.75, lineJoin: .round))
            var clipped = c
            clipped.clip(to: facet.path)
            // A cylinder: dark at both edges, a bright band along the middle, then crisp ridges brightest there.
            let r = facet.path.boundingRect
            let (from, to) = MouseDiagram.across(facet.ridges, fallback: r)
            let band = Gradient(stops: [.init(color: ink.opacity(0.0), location: 0), .init(color: ink.opacity(dark ? 0.26 : 0.16), location: 0.42),
                                        .init(color: ink.opacity(dark ? 0.10 : 0.06), location: 0.62), .init(color: ink.opacity(0.0), location: 1)])
            clipped.fill(facet.path, with: .linearGradient(band, startPoint: from, endPoint: to))
            clipped.stroke(facet.ridges, with: .linearGradient(Gradient(stops: [.init(color: ink.opacity(0.25), location: 0),
                                                                                .init(color: ink.opacity(dark ? 0.9 : 0.75), location: 0.45),
                                                                                .init(color: ink.opacity(0.25), location: 1)]),
                                                               startPoint: from, endPoint: to), lineWidth: 0.7)
        }
        c.stroke(art.silhouette, with: depth(1.0, dark ? 0.45 : 0.5), style: StrokeStyle(lineWidth: 1.15, lineJoin: .round))

        for spot in layout.hotspots where prompting == spot.id || skipped.contains(spot.id) || confirmed.contains(spot.id) {
            outline(spot.path, for: spot, in: &c, time: time, base: .clear, width: 0)
        }
        for spot in layout.hotspots {
            if confirmed.contains(spot.id) { badge(check: true, color: good, near: spot, in: &c) }
            if skipped.contains(spot.id) { badge(check: false, color: .orange, near: spot, in: &c) }
        }
        if let wheelPulse, let wheel = layout.hotspots.first(where: { $0.style == .wheel }) {
            drawArrow(wheelPulse, near: wheel.rect, in: &c)
        }
    }

    /// The direction across a wheel (along its ridges), as two points spanning it: from the first ridge line.
    static func across(_ ridges: Path, fallback r: CGRect) -> (CGPoint, CGPoint) {
        var points: [CGPoint] = []
        ridges.forEach { element in
            guard points.count < 2 else { return }
            switch element {
            case .move(let p), .line(let p): points.append(p)
            default: break
            }
        }
        guard points.count == 2 else { return (CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY)) }
        let dx = points[1].x - points[0].x, dy = points[1].y - points[0].y
        let c = CGPoint(x: r.midX, y: r.midY)
        return (CGPoint(x: c.x - dx / 2, y: c.y - dy / 2), CGPoint(x: c.x + dx / 2, y: c.y + dy / 2))
    }

    /// The color for pressed and selected parts (also used by the callouts).
    static var active: Color { .accentColor }

    // MARK: Glass and gloss (line art)

    /// Smoked-glass main buttons, glossy streaks along the shell, a faint sheen and polished metal.
    /// Everything is white light at low opacity, clipped to the shapes, so the greyscale base stays intact.
    private func drawGlassAndGloss(_ art: MouseArt, in c: inout GraphicsContext) {
        let b = art.silhouette.boundingRect
        let strength = dark ? 1.0 : 1.35
        func light(_ opacity: Double) -> Color { .white.opacity(min(opacity * strength, 1)) }

        // Smoked glass on the main buttons: a faint cool tint, a clear-to-milky fall-off from the light,
        // one sharp reflection band across both buttons, and a bright inner edge.
        let tint = Color(red: 0.55, green: 0.75, blue: 1.0)
        let glassSpots = layout.hotspots.filter { $0.style == .shellRegion }
        let glassBounds = glassSpots.map(\.rect).reduce(CGRect.null) { $0.union($1) }
        for spot in glassSpots {
            let r = spot.rect
            var glass = c
            glass.clip(to: spot.path)
            glass.fill(spot.path, with: .color(tint.opacity(dark ? 0.07 : 0.05)))
            glass.fill(spot.path, with: .linearGradient(Gradient(stops: [.init(color: light(0.26), location: 0), .init(color: light(0.06), location: 0.5),
                                                                         .init(color: light(0.0), location: 1)]),
                                                       startPoint: CGPoint(x: r.maxX, y: r.minY), endPoint: CGPoint(x: r.minX, y: r.maxY)))
            // A crisp reflection band, the same across both buttons so it reads as one glass surface.
            var band = glass
            band.translateBy(x: glassBounds.midX, y: glassBounds.minY + glassBounds.height * 0.34)
            band.rotate(by: .degrees(-38))
            band.fill(Path(CGRect(x: -glassBounds.width, y: -4, width: glassBounds.width * 2, height: 9)), with: .color(light(0.13)))
            band.fill(Path(CGRect(x: -glassBounds.width, y: 9, width: glassBounds.width * 2, height: 2.5)), with: .color(light(0.10)))
            // The stroke is clipped to the inside, so only its inner half shows: a crisp lit edge.
            glass.stroke(spot.path, with: .linearGradient(Gradient(colors: [light(0.7), tint.opacity(0.25), light(0.0)]),
                                                          startPoint: CGPoint(x: r.maxX, y: r.minY), endPoint: CGPoint(x: r.minX, y: r.maxY)),
                         lineWidth: 2.6)
        }

        var shell = c
        shell.clip(to: art.silhouette)

        // Gloss: a long soft streak down the crown, a tight bright core inside it, and a small one on the nose.
        var streak = shell
        streak.addFilter(.blur(radius: 9))
        streak.translateBy(x: b.minX + b.width * 0.70, y: b.minY + b.height * 0.47)
        streak.rotate(by: .degrees(-24))
        streak.fill(Path(ellipseIn: CGRect(x: -b.width * 0.07, y: -b.height * 0.27, width: b.width * 0.14, height: b.height * 0.54)),
                    with: .color(light(0.24)))
        var core = shell
        core.addFilter(.blur(radius: 1.6))
        core.translateBy(x: b.minX + b.width * 0.72, y: b.minY + b.height * 0.45)
        core.rotate(by: .degrees(-24))
        core.fill(Path(ellipseIn: CGRect(x: -b.width * 0.012, y: -b.height * 0.17, width: b.width * 0.024, height: b.height * 0.34)),
                  with: .color(light(0.42)))
        var nose = shell
        nose.addFilter(.blur(radius: 6))
        nose.fill(Path(ellipseIn: CGRect(x: b.minX + b.width * 0.42, y: b.minY + b.height * 0.03, width: b.width * 0.26, height: b.height * 0.07)),
                  with: .color(light(0.16)))

        // Sheen: one faint diagonal band of reflected light across the whole body.
        var sheen = shell
        sheen.translateBy(x: b.midX, y: b.midY)
        sheen.rotate(by: .degrees(-35))
        sheen.fill(Path(CGRect(x: -b.width, y: -b.height * 0.10, width: b.width * 2, height: b.height * 0.07)),
                   with: .linearGradient(Gradient(colors: [light(0), light(0.07), light(0)]),
                                         startPoint: CGPoint(x: 0, y: -b.height * 0.10), endPoint: CGPoint(x: 0, y: -b.height * 0.03)))

        // Polished metal: a sharp specular line along each wheel.
        for facet in art.fills where facet.metal {
            let r = facet.path.boundingRect
            var metal = c
            metal.clip(to: facet.path)
            var line = Path()
            line.move(to: CGPoint(x: r.minX + r.width * 0.42, y: r.minY))
            line.addLine(to: CGPoint(x: r.minX + r.width * 0.62, y: r.maxY))
            metal.addFilter(.blur(radius: 1.2))
            metal.stroke(line, with: .color(.white.opacity(0.7)), lineWidth: 2.2)
        }
    }

    /// Rim light: the outline glows along the lit (top right) side, as if a light sits behind the mouse.
    private func drawRimLight(_ art: MouseArt, in c: inout GraphicsContext) {
        let b = art.silhouette.boundingRect
        var rim = c
        rim.clip(to: art.silhouette)
        rim.stroke(art.silhouette, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(dark ? 0.55 : 0.9), location: 0),
                                                                          .init(color: .white.opacity(0), location: 0.55)]),
                                                         startPoint: CGPoint(x: b.maxX, y: b.minY), endPoint: CGPoint(x: b.minX, y: b.maxY)),
                   lineWidth: 4)
    }

    /// Wheels look round: darker at both ends, with ridges that bunch up toward the ends.
    private func drawWheel(_ spot: MouseHotspot, in c: inout GraphicsContext, time: TimeInterval) {
        let r = spot.rect
        let mid = dark ? Color(white: 0.42) : Color(white: 0.99)
        let end = dark ? Color(white: 0.16) : Color(white: 0.72)
        c.fill(spot.path, with: .linearGradient(Gradient(stops: [.init(color: end, location: 0), .init(color: mid, location: 0.45),
                                                                  .init(color: end, location: 1)]),
                                               startPoint: CGPoint(x: r.midX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.maxY)))
        if let fill = highlight(for: spot, time: time) { c.fill(spot.path, with: .color(fill)) }
        var ribs = Path()
        let count = spot.style == .wheel ? 11 : 9
        for i in 1..<count {
            // cos spacing: the ridges crowd together where the wheel turns away from you.
            let f = 0.5 - 0.5 * cos(Double(i) / Double(count) * .pi)
            let y = r.minY + r.height * f
            ribs.move(to: CGPoint(x: r.minX + 2.5, y: y))
            ribs.addLine(to: CGPoint(x: r.maxX - 2.5, y: y))
        }
        var clipped = c
        clipped.clip(to: spot.path)
        clipped.stroke(ribs, with: .color(line.opacity(0.35)), lineWidth: 0.8)
    }

    private func pulse(_ time: TimeInterval) -> Double {
        reduceMotion ? 1 : 0.55 + 0.45 * (0.5 + 0.5 * sin(time * 2 * .pi / 1.2))
    }

    private func highlight(for spot: MouseHotspot, time: TimeInterval) -> Color? {
        if pressed.contains(spot.id) { return Color.accentColor.opacity(0.8) }
        if confirmed.contains(spot.id) { return good.opacity(0.32) }
        if prompting == spot.id { return Color.accentColor.opacity(0.15 + 0.25 * pulse(time)) }
        if selected == spot.id { return Color.accentColor.opacity(0.22) }
        return nil
    }

    private func outline(_ path: Path, for spot: MouseHotspot, in c: inout GraphicsContext, time: TimeInterval, base: Color, width: CGFloat) {
        if skipped.contains(spot.id) {
            c.stroke(path, with: .color(.orange), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
        } else if prompting == spot.id {
            c.stroke(path, with: .color(Color.accentColor.opacity(pulse(time))), lineWidth: reduceMotion ? 3.5 : 2.5)
        } else if confirmed.contains(spot.id) {
            c.stroke(path, with: .color(good), lineWidth: 2)
        } else if selected == spot.id {
            c.stroke(path, with: .color(.accentColor), lineWidth: 2.5)
        } else {
            c.stroke(path, with: .color(base), lineWidth: width)
        }
    }

    private func badge(check: Bool, color: Color, near spot: MouseHotspot, in c: inout GraphicsContext) {
        let r = spot.style == .shellRegion ? CGRect(x: spot.rect.midX - 8, y: spot.rect.midY - 8, width: 16, height: 16)
            : CGRect(x: spot.rect.maxX - 4, y: spot.rect.minY - 10, width: 14, height: 14)
        c.fill(Path(ellipseIn: r), with: .color(color))
        var mark = Path()
        if check {
            mark.move(to: CGPoint(x: r.minX + r.width * 0.27, y: r.midY + 0.5))
            mark.addLine(to: CGPoint(x: r.minX + r.width * 0.44, y: r.maxY - r.height * 0.28))
            mark.addLine(to: CGPoint(x: r.maxX - r.width * 0.25, y: r.minY + r.height * 0.3))
        } else {
            let i = r.insetBy(dx: r.width * 0.3, dy: r.height * 0.3)
            mark.move(to: CGPoint(x: i.minX, y: i.minY)); mark.addLine(to: CGPoint(x: i.maxX, y: i.maxY))
            mark.move(to: CGPoint(x: i.maxX, y: i.minY)); mark.addLine(to: CGPoint(x: i.minX, y: i.maxY))
        }
        c.stroke(mark, with: .color(.white), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
    }

    private func drawArrow(_ direction: LiveInput.WheelDirection, near rect: CGRect, in c: inout GraphicsContext) {
        var path = Path()
        let size: CGFloat = 9
        let p: CGPoint
        switch direction {
        // Up and down sit beside the wheel, so they never cover the button behind it.
        case .up:
            p = CGPoint(x: rect.maxX + 18, y: rect.minY + 8)
            path.move(to: CGPoint(x: p.x - size, y: p.y + size / 2)); path.addLine(to: p); path.addLine(to: CGPoint(x: p.x + size, y: p.y + size / 2))
        case .down:
            p = CGPoint(x: rect.maxX + 18, y: rect.maxY - 8)
            path.move(to: CGPoint(x: p.x - size, y: p.y - size / 2)); path.addLine(to: p); path.addLine(to: CGPoint(x: p.x + size, y: p.y - size / 2))
        case .left:
            p = CGPoint(x: rect.minX - 14, y: rect.midY)
            path.move(to: CGPoint(x: p.x + size / 2, y: p.y - size)); path.addLine(to: p); path.addLine(to: CGPoint(x: p.x + size / 2, y: p.y + size))
        case .right:
            p = CGPoint(x: rect.maxX + 14, y: rect.midY)
            path.move(to: CGPoint(x: p.x - size / 2, y: p.y - size)); path.addLine(to: p); path.addLine(to: CGPoint(x: p.x - size / 2, y: p.y + size))
        }
        c.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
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
    /// Its exact shape, in canvas coordinates.
    let path: Path

    var rect: CGRect { path.boundingRect }

    static func == (a: MouseHotspot, b: MouseHotspot) -> Bool {
        a.id == b.id && a.button == b.button && a.style == b.style && a.rect == b.rect
    }

    /// Small parts get a bigger target, so they're easy to click.
    var hitRect: CGRect {
        style == .shellRegion ? rect : rect.insetBy(dx: min(0, rect.width - 26) / 2, dy: min(0, rect.height - 26) / 2)
    }
}

/// Which art to draw for a mouse, and which of its controls get hotspots.
struct MouseLayout: Equatable {
    enum Shape: String, CaseIterable { case basic, travel, everyday, gaming, productivity, vertical, trackball, ambidextrous, mmo }

    let shape: Shape
    let art: MouseArt
    let hotspots: [MouseHotspot]

    static func == (a: MouseLayout, b: MouseLayout) -> Bool { a.shape == b.shape && a.hotspots == b.hotspots }

    /// - Parameters:
    ///   - template: the device file's template ("productivity", "gaming", ...). Unknown mice get "everyday".
    ///   - controls: control IDs the mouse has. Nil means "unknown, show the template's usual set".
    ///   - buttons: the button number each control sends on this mouse (from its device file).
    static func make(template: String?, controls: Set<String>?, buttons: [String: Int] = [:]) -> MouseLayout {
        let shape = Shape(rawValue: template ?? "") ?? (controls?.contains("gesture") == true ? .productivity : .everyday)
        let art = MouseArt.make(shape)
        let all = art.hotspots.map { s in
            MouseHotspot(id: s.id, label: s.label, button: buttons[s.id] ?? s.button, style: s.style, path: s.path)
        }
        // Left, right and the trackball's ball always show; other parts only if the mouse has them.
        let visible = controls.map { ids in all.filter { ids.contains($0.id) || ["left", "right", "ball"].contains($0.id) } } ?? all
        return MouseLayout(shape: shape, art: art, hotspots: visible)
    }
}
