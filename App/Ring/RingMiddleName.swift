import ActionEngine
import AppKit
import SwiftUI

/// The name of the bubble you're on, in the middle of the ring: one line, or two, and then shortened inside its second
/// one. It never reaches a bubble.
struct RingMiddleName: View {
    let text: String
    /// Of the ring, to the middle of its bubbles.
    let radius: Double
    /// Under it, for a bubble that fans out when you let go.
    var hint: String?
    var ink: Color
    var softInk: Color

    var size = RingMiddleName.textSize

    /// As big as macOS says body text is, as far as two lines still fit the smallest ring.
    static var textSize: Double {
        #if DEBUG
        let asked = UserDefaults.standard.double(forKey: "GlyoRingText")
        if asked > 0 { return min(max(asked, 13), 20) }
        #endif
        return min(max(NSFont.preferredFont(forTextStyle: .body).pointSize, 13), 20)
    }

    /// How it stands there.
    private struct Setting {
        var size: Double, lines: Int, width: Double, hasHint: Bool
    }

    private static let smallest = 13.0

    /// As big as it can be with every word whole. The hint gives way to the name, and only a name that doesn't fit at all
    /// is shortened.
    private var setting: Setting {
        let words = text.split(separator: " ").map { String($0) as NSString }
        for size in stride(from: max(size, Self.smallest), through: Self.smallest, by: -1) {
            let font = Self.font(size), space = Self.width(" ", font), widths = words.map { Self.width($0, font) }
            for hasHint in hint == nil ? [false] : [true, false] {
                for lines in 1...2 {
                    let room = Self.room(radius, font, lines, hasHint)
                    if let used = RingGeometry.lines(widths, space: space, room: room - 1), used <= lines {
                        return Setting(size: size, lines: lines, width: room, hasHint: hasHint)
                    }
                }
            }
        }
        return Setting(size: Self.smallest, lines: 2, width: Self.room(radius, Self.font(Self.smallest), 2, false), hasHint: false)
    }

    private static func font(_ size: Double) -> NSFont { .systemFont(ofSize: size, weight: .semibold) }
    private static func width(_ word: NSString, _ font: NSFont) -> Double { word.size(withAttributes: [.font: font]).width }
    private static func room(_ radius: Double, _ font: NSFont, _ lines: Int, _ hasHint: Bool) -> Double {
        let line = (font.ascender - font.descender + font.leading).rounded(.up)
        return RingGeometry.middleWidth(radius: radius, height: Double(lines) * line + (hasHint ? font.pointSize + 5 : 0))
    }

    var body: some View {
        let setting = setting
        VStack(spacing: 3) {
            Text(text)
                .font(.system(size: setting.size, weight: .semibold))
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .lineLimit(setting.lines)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
            if let hint, setting.hasHint {
                Image(systemName: hint).font(.system(size: setting.size, weight: .semibold)).foregroundStyle(softInk).frame(height: setting.size + 2)
            }
        }
        .frame(width: setting.width)
        // One name makes way for the next at once: two on top of each other can't be read.
        .transaction { $0.animation = nil }
    }
}
