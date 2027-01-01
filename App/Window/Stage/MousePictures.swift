import SwiftUI
import WindowLogic

/// The mouse, what's under it, and the light on each of its parts, drawn once at the closest size. Moving in only moves
/// these pictures: drawing the mouse again for every frame would be far too slow.
@MainActor
struct MousePictures {
    /// The drawing's own 300 × 400, at the closest size.
    static let size = CGSize(width: MouseArt.canvas.width * StageCamera.closest, height: MouseArt.canvas.height * StageCamera.closest)

    struct Picture {
        let image: CGImage
        /// In the drawing's units.
        let frame: CGRect
    }

    /// The whole part, or only one of many side buttons.
    struct Light: Hashable {
        let kind: MousePart.Kind
        var spot: String?
    }

    let mouse: Picture?
    let ground: Picture?
    let glows: [Light: Picture]

    private static var last: (mouse: String, isDark: Bool, pictures: MousePictures)?

    /// Keeps only what's on screen: one mouse is 7 MB, and drawing another takes a few thousandths of a second.
    static func make(_ geometry: MouseGeometry, theme: WindowTheme) -> MousePictures {
        let same = last.flatMap { $0.mouse == geometry.id ? $0 : nil }
        if let same, same.isDark == theme.dark { return same.pictures }
        // The mouse is black in both looks, only what's under it isn't the same.
        let pictures = MousePictures(geometry, theme: theme, same: same?.pictures)
        last = (geometry.id, theme.dark, pictures)
        return pictures
    }

    /// The window closed: give the memory back.
    static func forget() { last = nil }

    private init(_ geometry: MouseGeometry, theme: WindowTheme, same: MousePictures?) {
        let canvas = CGRect(origin: .zero, size: MouseArt.canvas)
        func diagram(_ piece: MouseDiagram.Piece) -> some View {
            MouseDiagram(layout: geometry.layout, piece: piece, castsShadow: !theme.dark).frame(width: Self.size.width, height: Self.size.height)
        }
        // Only a blur, so it can be small.
        ground = Self.image(diagram(.ground), scale: 0.5).map { Picture(image: $0, frame: canvas) }
        if let same {
            mouse = same.mouse
            glows = same.glows
            return
        }
        // The lines round it glow a little.
        let frame = geometry.body.insetBy(dx: -10, dy: -10).intersection(canvas).integral
        let k = StageCamera.closest
        mouse = Self.image(diagram(.mouse).offset(x: -frame.minX * k, y: -frame.minY * k)
            .frame(width: frame.width * k, height: frame.height * k, alignment: .topLeading).clipped(), scale: 2).map { Picture(image: $0, frame: frame) }

        var glows: [Light: Picture] = [:]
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
            // Its edge lies under a line of the mouse, so half the size looks the same.
            if let image = Self.image(picture, scale: 1) { glows[light] = Picture(image: image, frame: bounds) }
        }
        self.glows = glows
    }

    private static func image(_ view: some View, scale: Double) -> CGImage? {
        autoreleasepool {
            let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
            renderer.scale = scale
            return renderer.cgImage
        }
    }
}
