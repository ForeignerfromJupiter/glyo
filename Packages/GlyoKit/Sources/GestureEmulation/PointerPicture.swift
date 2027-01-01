import CoreGraphics
import Foundation

/// One pointer as the window server keeps it: its box and the spot that clicks, in points, and the same drawing in
/// several sizes. A moving pointer (the beach ball) is one tall picture with its frames under each other.
public struct PointerPicture: Codable, Equatable, Sendable {
    /// Raw pixels, the way macOS hands them out: 32 bits, blue first, premultiplied, rows without gaps.
    public struct Pixels: Codable, Equatable, Sendable {
        public var width: Int
        public var height: Int
        public var bytes: Data

        public init(width: Int, height: Int, bytes: Data) { (self.width, self.height, self.bytes) = (width, height, bytes) }
    }

    public var size: CGSize
    public var tip: CGPoint
    public var frames: Int
    public var secondsPerFrame: Double
    public var images: [Pixels]

    public init(size: CGSize, tip: CGPoint, frames: Int = 1, secondsPerFrame: Double = 0, images: [Pixels]) {
        (self.size, self.tip, self.frames, self.secondsPerFrame, self.images) = (size, tip, frames, secondsPerFrame, images)
    }

    /// Glyo's own pictures carry a mark, so that they're never taken for the Mac's own: not after a crash, not by a
    /// second Glyo, not when the note on disk is gone.
    public var isGlyos: Bool { images.contains(where: \.isMarked) }

    /// The same pixels. macOS may round the box of a resized pointer.
    public func looksLike(_ other: PointerPicture) -> Bool {
        images == other.images && frames == other.frames
            && abs(size.width - other.size.width) < 1 && abs(size.height - other.size.height) < 1
            && abs(tip.x - other.tip.x) < 1 && abs(tip.y - other.tip.y) < 1
    }
}

extension PointerPicture.Pixels {
    /// The mark: the last eight pixels of the last row, black at 1/255 or clear. No shadow fades in and out like that.
    static let mark: [UInt8] = [1, 0, 1, 1, 0, 1, 0, 1]

    var isMarked: Bool {
        guard width >= Self.mark.count, bytes.count == width * height * 4 else { return false }
        let tail = bytes.suffix(Self.mark.count * 4)
        return zip(stride(from: tail.startIndex, to: tail.endIndex, by: 4), Self.mark).allSatisfy { i, alpha in
            tail[i] == 0 && tail[i + 1] == 0 && tail[i + 2] == 0 && tail[i + 3] == alpha
        }
    }

    mutating func setMark() {
        guard width >= Self.mark.count, bytes.count == width * height * 4 else { return }
        bytes.replaceSubrange((bytes.count - Self.mark.count * 4)..., with: Self.mark.flatMap { [0, 0, 0, $0] })
    }

    static let layout = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)

    public var image: CGImage? {
        guard let data = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: Self.layout, provider: data, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Nil if macOS ever hands them out in another form: then Glyo couldn't put them back exactly, so it doesn't start.
    public init?(_ image: CGImage) {
        guard image.bitsPerPixel == 32, image.bitsPerComponent == 8, image.bitmapInfo == Self.layout,
              let data = image.dataProvider?.data as Data?, data.count >= image.bytesPerRow * (image.height - 1) + image.width * 4 else { return nil }
        let row = image.width * 4
        if image.bytesPerRow == row {
            self.init(width: image.width, height: image.height, bytes: Data(data.prefix(row * image.height)))
        } else {
            var tight = Data(capacity: row * image.height)
            for y in 0..<image.height { tight.append(data.subdata(in: (y * image.bytesPerRow)..<(y * image.bytesPerRow + row))) }
            self.init(width: image.width, height: image.height, bytes: tight)
        }
    }
}
