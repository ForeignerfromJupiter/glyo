import AppKit
import SwiftUI

/// The icon of an app, kept only as big as it's shown. macOS hands out icons up to 1024 points wide: 4 MB each.
struct AppIcon: View {
    @Environment(\.displayScale) private var scale
    let path: String
    let size: Double

    var body: some View {
        Image(nsImage: Self.image(path, pixels: Int(size * max(scale, 2)))).resizable().frame(width: size, height: size)
    }

    private static let kept: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 80
        return c
    }()

    static func forget() { kept.removeAllObjects() }

    @MainActor
    private static func image(_ path: String, pixels: Int) -> NSImage {
        let key = "\(pixels) \(path)" as NSString
        if let known = kept.object(forKey: key) { return known }
        return autoreleasepool {
            let icon = NSWorkspace.shared.icon(forFile: path), size = NSSize(width: pixels, height: pixels)
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let context = NSGraphicsContext(bitmapImageRep: rep) else { return icon }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            context.imageInterpolation = .high
            icon.draw(in: NSRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
            let small = NSImage(size: size)
            small.addRepresentation(rep)
            kept.setObject(small, forKey: key)
            return small
        }
    }
}
