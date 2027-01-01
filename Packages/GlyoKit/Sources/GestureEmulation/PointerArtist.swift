import CoreGraphics
import Foundation
import GlyoModel
import ImageIO

/// Makes the pictures macOS is given from one drawing per pointer: 10 pixels to a point, without its shadow. The
/// shadow or the glow and the smaller sizes are made here, so the app carries a third of the files.
public enum PointerArtist {
    /// Pixels to a point. macOS picks the nearest, and the big ones keep a pointer sharp when it's shaken large.
    public static let detail = [1, 2, 5, 10]
    /// How far the light of Glow reaches past the picture.
    public static let glowRoom = 13.0

    public static let folder = Bundle.module.resourceURL!.appendingPathComponent("pointers")

    public static func drawing(_ kind: PointerKind, _ arrow: PointerArrow) -> CGImage? {
        let url = folder.appendingPathComponent("\(arrow.rawValue)/\(kind.rawValue).png")
        guard let file = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(file, 0, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    public static func picture(_ kind: PointerKind, _ arrow: PointerArrow, size: PointerSize = .usual, glows: Bool = false) -> PointerPicture? {
        guard let drawing = drawing(kind, arrow), let full = dressed(drawing, kind, glows: glows) else { return nil }
        let room = glows ? glowRoom : 0, scale = size.scale
        let images = detail.compactMap { z -> PointerPicture.Pixels? in
            guard var p = smaller(full, by: detail.last! / z) else { return nil }
            p.setMark()
            return p
        }
        guard images.count == detail.count else { return nil }
        return PointerPicture(size: CGSize(width: (kind.box.width + 2 * room) * scale, height: (kind.box.height + 2 * room) * scale),
                              tip: CGPoint(x: (kind.tip.x + room) * scale, y: (kind.tip.y + room) * scale), images: images)
    }

    /// The drawing with its shadow, or with the light around it, at full detail.
    public static func dressed(_ drawing: CGImage, _ kind: PointerKind, glows: Bool) -> CGImage? {
        let z = Double(detail.last!), room = glows ? glowRoom : 0
        let w = Int((kind.box.width + 2 * room) * z), h = Int((kind.box.height + 2 * room) * z)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: PointerPicture.Pixels.layout.rawValue) else { return nil }
        let place = CGRect(x: room * z, y: room * z, width: kind.box.width * z, height: kind.box.height * z)
        /// Only the light or the shade of the drawing: the drawing itself stays outside the picture.
        func cast(_ r: Double, _ g: Double, _ b: Double, _ strength: Double, blur: Double, down: Double = 0) {
            c.saveGState()
            c.setShadow(offset: CGSize(width: 2 * Double(w), height: -down * z), blur: 2 * blur * z, color: CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: strength))
            c.draw(drawing, in: place.offsetBy(dx: -2 * Double(w), dy: 0))
            c.restoreGState()
        }
        if glows {
            cast(226, 112, 0, 0.95, blur: 4.68)
            // Stronger than the drawing itself: once in full and a little more on top.
            cast(255, 188, 48, 1, blur: 2.1)
            cast(255, 188, 48, 0.15, blur: 2.1)
        } else {
            cast(0, 0, 0, 0.34, blur: 0.95, down: 0.9)
        }
        c.draw(drawing, in: place)
        return c.makeImage()
    }

    /// Every pixel is the mean of the ones it stands for.
    static func smaller(_ image: CGImage, by n: Int) -> PointerPicture.Pixels? {
        guard let full = PointerPicture.Pixels(image) else { return nil }
        guard n > 1 else { return full }
        let w = image.width / n, h = image.height / n, row = image.width * 4, half = n * n / 2, all = n * n
        var out = Data(count: w * h * 4)
        full.bytes.withUnsafeBytes { from in
            out.withUnsafeMutableBytes { to in
                let from = from.bindMemory(to: UInt8.self).baseAddress!, to = to.bindMemory(to: UInt8.self).baseAddress!
                for y in 0..<h {
                    for x in 0..<w {
                        var a = 0, b = 0, c = 0, d = 0
                        for j in 0..<n {
                            var p = from + (y * n + j) * row + x * n * 4
                            for _ in 0..<n { a += Int(p[0]); b += Int(p[1]); c += Int(p[2]); d += Int(p[3]); p += 4 }
                        }
                        let q = to + (y * w + x) * 4
                        q[0] = UInt8((a + half) / all); q[1] = UInt8((b + half) / all); q[2] = UInt8((c + half) / all); q[3] = UInt8((d + half) / all)
                    }
                }
            }
        }
        return .init(width: w, height: h, bytes: out)
    }
}
