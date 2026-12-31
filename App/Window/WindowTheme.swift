import AppKit
import SwiftUI

/// Every colour of the main window, by the job it does, each with a light and a dark value. A new theme is this file:
/// nothing else in `App/Window` names a colour.
///
/// The mouse drawing itself is grey and comes from `MouseDiagram`; what lights up on it is `glow`.
struct WindowTheme: Equatable {
    let dark: Bool

    // MARK: Glyo's colour
    //
    // One colour, but three tones, because one that's right for an area can be too weak as a line or a word: `action` for
    // areas, `actionLine` for thin lines, `mark` for words and symbols.

    /// The main thing to press, what's picked, and every filled circle: Glyo does this.
    var action: Color { pick(Self.brand, Self.brand) }
    /// Lights up what was just changed, once.
    var flash: Color { pick(Self.brand.with(0.16), Self.brandLight.with(0.20)) }
    /// Text and symbols on `action`.
    var onAction: Color { pick(.white, .white) }
    /// The weaker line of text on `action`.
    var onActionSoft: Color { pick(.white(0.92), .white(0.92)) }
    /// A soft area behind something that's Glyo's work.
    var softFill: Color { pick(Self.brand.with(0.10), Tone(0.55, 0.52, 1, 0.20)) }
    /// The thin edge round what's picked or has the keyboard, on `page` and `panel`.
    var actionLine: Color { pick(Self.brand, Self.brand) }
    /// The small filled dot before a word: Glyo does it.
    var dotSmall: Color { pick(Self.brand, Self.brandLight) }
    /// Words and symbols in Glyo's colour, readable on `page`, `panel` and `softFill`.
    var mark: Color { pick(Self.brand, Self.brandLight) }

    // MARK: On the drawing

    /// The light on a part of the mouse: pressed, open, or where Next would go.
    var glow: Color { pick(Self.brand, Self.brandLight) }
    /// The four ways to move while a button is held.
    var arrow: Color { pick(Self.brand, Self.brandLight) }
    /// The line from a part to its name.
    var line: Color { pick(Self.brand.with(0.55), Self.brandLight.with(0.55)) }
    /// The same for a part Glyo leaves as it came.
    var lineSoft: Color { pick(.black(0.62 * 0.35), .white(0.66 * 0.35)) }
    /// The dot of a part Glyo works on, and its edge.
    var dot: Color { action }
    var dotEdge: Color { onAction }
    /// The dot of a part that's as it came, and its edge.
    var dotHollow: Color { pick(.white, .grey(0.2)) }
    /// Close up, the parts that aren't open.
    var dotQuiet: Color { pick(.white, .white) }
    var dotHollowEdge: Color { pick(.black(0.62), .white(0.66)) }
    /// Your last flick.
    var curve: Color { mark }

    // MARK: Surfaces

    /// The bottom line.
    var base: Color { pick(.white, .grey(0.135)) }
    /// Behind the mouse and the settings.
    var page: Color { pick(.grey(0.985), .grey(0.115)) }
    /// Boxes, lists and floating buttons.
    var panel: Color { pick(.white, .grey(0.215)) }
    /// The small round pictures of a part: behind the mouse, and the mouse itself.
    var picture: Color { pick(.grey(0.93), .grey(0.16)) }
    var pictureBody: Color { pick(.grey(0.975), .grey(0.20)) }
    /// Quiet buttons.
    var tile: Color { pick(.black(0.05), .white(0.08)) }
    /// The empty part of a slider or a switch.
    var well: Color { pick(.black(0.08), .white(0.13)) }
    var switchOff: Color { pick(.black(0.62 * 0.4), .white(0.66 * 0.4)) }
    /// The knob of a slider or a switch.
    var knob: Color { pick(.white, .white) }
    var knobShadow: Color { pick(.black(0.28), .black(0.28)) }
    /// Lines between things.
    var hair: Color { pick(.black(0.09), .white(0.10)) }
    /// Round something that floats.
    var edge: Color { pick(.black(0.13), .white(0.18)) }
    var shadow: Color { pick(.black(0.10), .black(0.30)) }
    var listShadow: Color { pick(.black(0.24), .black(0.50)) }

    // MARK: Words

    var text: Color { pick(.black(0.88), .white(0.94)) }
    var softText: Color { pick(.black(0.62), .white(0.66)) }
    var warning: Color { pick(Tone(0.76, 0.13, 0.10), Tone(1, 0.52, 0.46)) }

    // MARK: Glyo's colour itself

    private static let brand = Tone(0.353, 0.294, 0.941)
    /// The same on dark, light enough to read.
    private static let brandLight = Tone(0.68, 0.67, 1)

    private func pick(_ light: Tone, _ night: Tone) -> Color { (dark ? night : light).color }
}

private struct Tone {
    var r, g, b, a: Double
    init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) { (self.r, self.g, self.b, self.a) = (r, g, b, a) }
    static let white = Tone(1, 1, 1)
    static func white(_ a: Double) -> Tone { Tone(1, 1, 1, a) }
    static func black(_ a: Double) -> Tone { Tone(0, 0, 0, a) }
    static func grey(_ w: Double) -> Tone { Tone(w, w, w) }
    func with(_ a: Double) -> Tone { Tone(r, g, b, a) }
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
}

extension Color {
    /// For the layers of the drawing.
    var cg: CGColor { NSColor(self).cgColor }
}

private struct WindowThemeKey: EnvironmentKey { static let defaultValue = WindowTheme(dark: false) }
extension EnvironmentValues {
    var windowTheme: WindowTheme {
        get { self[WindowThemeKey.self] }
        set { self[WindowThemeKey.self] = newValue }
    }
}
