import DeviceKit
import DeviceDatabase
import SwiftUI
import WindowLogic

/// One mouse as the window needs it: its drawing, its parts, and where each of them is. All of it comes from the drawing
/// and the device file, so a new shape needs nothing here.
struct MouseGeometry {
    let layout: MouseLayout
    let parts: [MousePart]
    /// Where each part's dot sits, in the drawing's own units. A part that isn't drawn has none.
    let dots: [MousePart.Kind: CGPoint]
    let labels: [StageLabel]
    let body: CGRect
    /// The drawing and the parts it shows: the same for two mice of the same shape.
    let id: String

    init(device: PointingDevice) {
        let layout = DeviceDiagram.layout(for: device)
        // Not heard from it yet (asleep, just connected, no permission): believe its device file, or every button would say
        // it can't be changed until the mouse answers.
        let hidpp = device.hidpp.map { $0.has(.reprogControlsV4) || $0.has(.thumbWheel) } ?? true
        let parts = MouseParts.make(drawn: layout.hotspots.map(\.id), controls: device.entry?.controls, speaksHIDPP: hidpp)
        let silhouette = layout.art.silhouette, body = silhouette.boundingRect
        let rects = Dictionary(layout.hotspots.map { ($0.id, $0.rect) }, uniquingKeysWith: { a, _ in a })

        var dots: [MousePart.Kind: CGPoint] = [:]
        for part in parts {
            let bounds = part.spots.compactMap { rects[$0] }.reduce(CGRect.null) { $0.union($1) }
            if !bounds.isNull { dots[part.kind] = CGPoint(x: bounds.midX, y: bounds.midY) }
        }
        if dots[.pointer] == nil {
            dots[.pointer] = Stage.pointerSpot(body: body, avoiding: layout.hotspots.filter { $0.style != .shellRegion }.map(\.rect)) { silhouette.contains($0) }
        }
        self.layout = layout
        self.parts = parts
        self.dots = dots
        self.body = body
        labels = Stage.labels(parts.map { (kind: $0.kind, dot: dots[$0.kind]) }, bodyMiddle: body.midX)
        id = layout.shape.rawValue + ":" + layout.hotspots.map(\.id).joined(separator: ",")
    }

    func part(_ kind: MousePart.Kind) -> MousePart? { parts.first { $0.kind == kind } }

    func camera(for kind: MousePart.Kind) -> StageCamera {
        // Buttons that aren't drawn: the whole mouse, as for the pointer.
        guard let dot = dots[kind], !(kind == .pointer && part(kind)?.spots.isEmpty == true) else { return .near(dots[.pointer]!, isPointer: true) }
        return .near(dot, isPointer: false)
    }

    /// The part under a point of the drawing.
    func part(at point: CGPoint) -> MousePart.Kind? {
        if let spot = layout.hotspots.first(where: { $0.style != .shellRegion && $0.hitRect.contains(point) }) {
            return parts.first { $0.spots.contains(spot.id) }?.kind
        }
        guard let dot = dots[.pointer], hypot(dot.x - point.x, dot.y - point.y) < 16 else { return nil }
        return .pointer
    }

    func cutOut(for part: MousePart) -> CutOut {
        guard !part.spots.isEmpty else { return Stage.wholeCutOut(body: body) }
        return Stage.cutOut(for: part.spots, in: layout.hotspots.filter { $0.style != .shellRegion }.map {
            .init(id: $0.id, rect: $0.rect, isWheel: $0.style == .wheel, isPad: $0.style == .pad || $0.style == .thumbWheel)
        })
    }
}

/// The small round picture of a part: the real button on this mouse, cut out of the drawing.
struct PartPicture: View {
    @Environment(\.windowTheme) private var theme
    let geometry: MouseGeometry
    let part: MousePart
    var size = 32.0
    /// Resting on the button that goes there.
    var isLit = false

    var body: some View {
        Canvas { context, _ in draw(in: context) }
            .frame(width: size, height: size)
            .background(Circle().fill(theme.picture))
            .clipShape(Circle())
            .accessibilityHidden(true)
    }

    private func draw(in base: GraphicsContext) {
        let art = geometry.layout.art, cut = geometry.cutOut(for: part), scale = size / cut.side
        let square = CGRect(x: cut.center.x - cut.side / 2, y: cut.center.y - cut.side / 2, width: cut.side, height: cut.side)
        let ink = theme.softText, picked = isLit ? theme.glow : theme.text
        var c = base
        c.scaleBy(x: scale, y: scale)
        c.translateBy(x: -square.minX, y: -square.minY)
        func width(_ points: Double) -> Double { points / scale }
        let shell = geometry.layout.hotspots.filter { $0.style == .shellRegion }

        c.fill(art.silhouette, with: .color(theme.pictureBody))
        c.stroke(art.silhouette, with: .color(ink), lineWidth: width(1.4))
        guard !part.spots.isEmpty else {
            // The pointer: you move the whole mouse, so it's all of it, with the arrow on it.
            for spot in shell { c.stroke(spot.path, with: .color(ink.opacity(0.7)), lineWidth: width(1)) }
            let tip = geometry.dots[.pointer] ?? cut.center, k = cut.side / 62
            var arrow = Path()
            for (i, p) in [(0.0, 0.0), (0, 21), (4.8, 16.6), (8.2, 24.4), (11.6, 23), (8.3, 15.4), (14.8, 15)].enumerated() {
                let point = CGPoint(x: tip.x + (p.0 - 7) * k, y: tip.y + (p.1 - 12) * k)
                if i == 0 { arrow.move(to: point) } else { arrow.addLine(to: point) }
            }
            arrow.closeSubpath()
            c.stroke(arrow, with: .color(theme.picture), style: StrokeStyle(lineWidth: width(3), lineJoin: .round))
            c.fill(arrow, with: .color(picked))
            return
        }
        // The panel the button sits on, so you see where on the mouse you are.
        let bounds = geometry.layout.hotspots.filter { cut.parts.contains($0.id) }
        let group = bounds.map(\.rect).reduce(CGRect.null) { $0.union($1) }
        let around = art.fills.filter { fill in
            guard !fill.hidden, !fill.metal, !fill.designed else { return false }
            let r = fill.path.boundingRect
            return r.width * r.height > 2 * group.width * group.height && bounds.allSatisfy { fill.path.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }
        }.min { $0.path.boundingRect.width * $0.path.boundingRect.height < $1.path.boundingRect.width * $1.path.boundingRect.height }
        if let around { c.stroke(around.path, with: .color(ink.opacity(0.7)), lineWidth: width(1)) }
        for spot in geometry.layout.hotspots where !part.spots.contains(spot.id) && spot.rect.intersects(square) {
            c.stroke(spot.path, with: .color(ink), lineWidth: width(1))
        }
        for spot in geometry.layout.hotspots where part.spots.contains(spot.id) {
            c.fill(spot.path, with: .color(picked))
            guard spot.style == .wheel || spot.style == .thumbWheel else { continue }
            var ridges = c
            ridges.clip(to: spot.path)
            for fill in art.fills where fill.metal && fill.path.boundingRect.intersects(spot.rect) {
                ridges.stroke(fill.ridges, with: .color(theme.picture), lineWidth: width(0.9))
            }
        }
    }
}
