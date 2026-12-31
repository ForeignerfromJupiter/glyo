import SwiftUI
import WindowLogic

/// The mouse and the light on each of its parts, drawn once at the closest size. Moving in only moves these pictures:
/// drawing the mouse again for every frame would be far too slow.
@MainActor
struct MousePictures {
    /// The drawing's own 300 × 400, at the closest size.
    static let size = CGSize(width: MouseArt.canvas.width * StageCamera.closest, height: MouseArt.canvas.height * StageCamera.closest)

    struct Glow {
        let image: CGImage
        /// In the drawing's units.
        let frame: CGRect
    }

    /// The whole part, or only one of many side buttons.
    struct Light: Hashable {
        let kind: MousePart.Kind
        var spot: String?
    }

    let mouse: CGImage?
    let glows: [Light: Glow]

    private struct Key: Hashable { let id: String, theme: Bool }
    /// The last few, so going back to a mouse or to the other look doesn't draw again. The mouse is black in both looks, only
    /// its shadow isn't the same.
    private static var recent: [(key: Key, pictures: MousePictures)] = []

    static func make(_ geometry: MouseGeometry, theme: WindowTheme) -> MousePictures {
        let key = Key(id: geometry.id, theme: theme.dark)
        if let known = recent.first(where: { $0.key == key }) { return known.pictures }
        let pictures = MousePictures(geometry, theme: theme)
        recent.insert((key, pictures), at: 0)
        // One picture is 12 MB. Enough for the mice someone has connected, in one look.
        if recent.count > 4 { recent.removeLast() }
        return pictures
    }

    /// The window closed: give the memory back.
    static func forget() { recent = [] }

    private init(_ geometry: MouseGeometry, theme: WindowTheme) {
        func render(_ view: some View) -> CGImage? {
            let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
            renderer.scale = 2
            return renderer.cgImage
        }
        mouse = render(MouseDiagram(layout: geometry.layout, castsShadow: !theme.dark).frame(width: Self.size.width, height: Self.size.height))
        var glows: [Light: Glow] = [:]
        let lights = geometry.parts.filter { !$0.spots.isEmpty }.flatMap { part in
            [(Light(kind: part.kind), part.spots)] + (part.kind == .sideButtons ? part.spots.map { (Light(kind: part.kind, spot: $0), [$0]) } : [])
        }
        for (light, spots) in lights {
            let paths = geometry.layout.hotspots.filter { spots.contains($0.id) }.map(\.path)
            let bounds = paths.map(\.boundingRect).reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -14, dy: -14)
            let color = theme.glow
            let picture = Canvas { context, _ in
                context.scaleBy(x: StageCamera.closest, y: StageCamera.closest)
                context.translateBy(x: -bounds.minX, y: -bounds.minY)
                for path in paths {
                    context.fill(path, with: .color(color.opacity(0.24)))
                    var blur = context
                    blur.addFilter(.blur(radius: 4 * StageCamera.closest))
                    blur.stroke(path, with: .color(color.opacity(0.64)), lineWidth: 2.5)
                }
            }.frame(width: bounds.width * StageCamera.closest, height: bounds.height * StageCamera.closest)
            if let image = render(picture) { glows[light] = Glow(image: image, frame: bounds) }
        }
        self.glows = glows
    }
}
