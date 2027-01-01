import AppKit
import SwiftUI

/// Every colour of the main window and of the menu bar menu, by the job it does, each with a light and a dark value. A new
/// theme is this file: nothing else in `App/Window` or `App/MenuBar` names a colour.
///
/// Five rules hold it together:
/// 1. Orange fills and lights. In light it never writes: words and thin lines are ink, the black of the mouse.
/// 2. What's on orange is ink, in light and dark.
/// 3. Picked is orange, a tick and semibold, so it also reads without colour.
/// 4. A line around something means the keyboard is there, and nothing else.
/// 5. Red is only for a low battery.
///
/// The mouse is the same black drawing in both, so what's drawn on it has the same colours in both.
struct WindowTheme: Equatable {
    let dark: Bool
    /// Increase Contrast.
    var strong = false
    /// In the menu bar menu, where the Mac's own glass is behind everything: greys let it through.
    var onGlass = false

    // MARK: Glyo's colour

    /// What's picked, the main button, a sign's circle, the filled part of a slider, a switch that's on.
    var action: Color { Self.brand.color }
    var actionOver: Color { Tone(0xFEC13E).color }
    var actionDown: Color { Tone(0xFB9800).color }
    var actionOff: Color { pick(0xD3D5DA, 0x3B3E44) }
    /// Words, signs and the tick on it.
    var onAction: Color { Self.ink.color }
    /// The weaker line of text on it: the same ink, regular instead of semibold.
    var onActionSoft: Color { Self.ink.color }
    var onActionOff: Color { pick(0x55575E, 0xB4B6BC) }
    /// The area under the little curve on a picked tile.
    var onActionArea: Color { .white.opacity(0.5) }
    /// Round everything orange, with Increase Contrast.
    var actionEdge: Color? { strong && !dark ? Self.ink.color : nil }
    var softFillEdge: Color? { strong ? pick(Self.ink, .white) : nil }

    /// Behind a word Glyo set.
    var softFill: Color { pick(0xFFE6B0, 0x27292D) }
    var softFillOver: Color { pick(0xFFD782, 0x2F3237) }
    var softFillDown: Color { pick(0xFFC95A, 0x36393F) }
    /// Words that say what Glyo does.
    var mark: Color { pick(Self.ink, Self.brand) }
    /// Lights up the line that was just changed, once.
    var flash: Color { pick(Tone(0xFFE6B0), Self.brand.with(0.22)) }
    /// The small filled dot, and what holds it on white.
    var dotSmall: Color { action }
    var dotSmallEdge: Color? { dark ? nil : Self.ink.color }
    /// The line for the keyboard: 2 points, 2 points away from the thing.
    var focus: Color { pick(Self.ink, Self.paper) }

    // MARK: On the mouse, and to it

    /// The light on the part that's open or pressed.
    var glow: Color { action }
    /// From a part to its name, outside the mouse.
    var line: Color { pick(Self.ink, Self.brand.with(0.60)) }
    var lineOnMouse: Color { pick(Self.brand.with(0.85), Self.brand.with(0.60)) }
    /// The same for a part Glyo leaves as it came.
    var lineSoft: Color { pick(Tone(0x5A5C63).with(0.60), Self.silver.with(0.40)) }
    var lineSoftOnMouse: Color { pick(Self.silver.with(0.60), Self.silver.with(0.40)) }
    /// The dot of a part Glyo works on, and of the open part.
    var dot: Color { action }
    var dotEdge: Color { Tone(0x0F1012).color }
    /// A part as it came, and close up the parts that aren't open.
    var dotHollow: Color { Tone(0x111214).color }
    var dotHollowEdge: Color { Self.silver.color }
    var onDotHollow: Color { Self.paper.color }
    /// The part you point at, or where Next would go: its dot, the ring round it, and its shape.
    var dotOverEdge: Color { action }
    var dotOverRing: Color { Self.brand.with(0.45).color }
    var partOver: Color { Self.brand.with(0.22).color }
    var partOverEdge: Color { action }
    /// The four ways to move while a button is held.
    var arrow: Color { action }

    // MARK: Your last flick

    var curve: Color { mark }
    var curveWidth: Double { dark ? 2.25 : 1.75 }
    /// Under it, from top to bottom.
    var curveArea: [Color] { dark ? [Self.brand.with(0.38).color, Self.brand.with(0.04).color] : [action, action] }

    // MARK: Surfaces

    /// Behind the mouse.
    var page: Color { pick(0xF1F2F4, 0x111214) }
    /// Behind the settings. In light it meets the mouse with a crisp edge; in dark the mouse fades into it.
    var sheet: Color { pick(0xFFFFFF, 0x111214) }
    var sheetEdge: Color? { dark ? nil : Tone(0xE0E1E5).color }
    var hasCrispSheet: Bool { !dark }
    /// The bottom line.
    var base: Color { pick(0xFFFFFF, 0x18191C) }
    /// Boxes, lists and floating buttons.
    var panel: Color { pick(0xFFFFFF, 0x18191C) }
    var panelOver: Color { pick(0xF6F7F9, 0x202226) }
    var panelDown: Color { pick(0xEBECF0, 0x27292D) }
    /// Quiet buttons, and an app that isn't picked.
    var tile: Color { onGlass ? pick(Self.ink.with(0.09), Tone.white.with(0.09)) : pick(0xE6E7EA, 0x27292D) }
    /// Also the row under the pointer in lists.
    var tileOver: Color { onGlass ? pick(Self.ink.with(0.14), Tone.white.with(0.14)) : pick(0xDADCE1, 0x2F3237) }
    var tileDown: Color { onGlass ? pick(Self.ink.with(0.19), Tone.white.with(0.19)) : pick(0xD2D5DA, 0x36393F) }
    /// Over the Next half of its button: with the pointer, and pressed.
    var nextOver: Color { pick(Self.ink.with(0.06), Self.paper.with(0.06)) }
    var nextDown: Color { pick(Self.ink.with(0.13), Self.paper.with(0.13)) }
    /// The empty part of a slider.
    var well: Color { pick(Self.ink.with(0.13), Tone.white.with(0.15)) }
    /// The filled part, greyed.
    var barOff: Color { pick(0xB4B6BC, 0x5A5D64) }
    /// The knob of a slider, and the line that holds it on orange.
    var knob: Color { pick(Self.ink, .white) }
    var knobEdge: Color? { dark ? nil : .white }
    var knobShadow: Color { .black.opacity(0.28) }
    /// Lines between things, and round boxes.
    var hair: Color { strong ? pick(0x6E7076, 0x8A8C93) : pick(0xE0E1E5, 0x2B2D31) }
    var hairOver: Color { strong ? hair : pick(0xA9ACB3, 0x5A5D64) }
    /// Round what floats.
    var edge: Color { strong ? pick(0x3A3C42, 0xB4B6BC) : pick(0xCDCFD4, 0x44464C) }
    /// The small picture of a part in Next: always the black mouse.
    var picture: Color { Tone(0x17181B).color }
    var pictureBody: Color { Tone(0x17181B).color }
    var pictureLine: Color { Self.silver.color }
    var shadow: Color { .black.opacity(dark ? 0.30 : 0.10) }
    var listShadow: Color { .black.opacity(dark ? 0.50 : 0.24) }

    // MARK: Words

    var text: Color { strong ? pick(0x000000, 0xFFFFFF) : pick(Self.ink, Self.paper) }
    var softText: Color { strong ? pick(0x3A3C42, 0xD2D4D9) : onGlass ? pick(0x4A4C52, 0xC2C4C9) : pick(0x5A5C63, 0xA0A2A9) }
    /// Greyed.
    var offText: Color { pick(0x85878E, 0x7C7E85) }

    // MARK: The ring

    /// The round band the bubbles stand on, and a bubble.
    var ringBand: Color { pick(0xE0E0E1, 0x353637) }
    /// The one that opens on the screen: a disc that lets a little of what's behind it through, and its bubbles.
    var ringDisc: Color { pick(Tone(0xF1F2F4).with(0.94), Tone(0x18191C).with(0.94)) }
    var ringBubble: Color { pick(0xFFFFFF, 0x27292D) }
    var bubble: Color { pick(0xFFFFFF, 0x18191C) }
    var bubbleOver: Color { pick(0xF6F7F9, 0x202226) }
    var bubbleDown: Color { pick(0xEBECF0, 0x27292D) }
    var bubbleEdge: Color { strong ? edge : pick(Tone(0xFFFFFF), Tone(0x3F4045)) }
    /// A place without a bubble.
    var bubbleGap: Color { strong ? edge : pick(0x85878E, 0x7C7E85) }

    // MARK: Low battery, and something that needs you

    var warning: Color { pick(0xC8102E, 0xFF7088) }
    /// The pill behind "12%".
    var warningFill: Color { pick(0xD11536, 0xDE2445) }
    var onWarning: Color { .white }
    /// The "!". Not red, not orange.
    var notice: Color { pick(Self.ink, Self.paper) }
    var onNotice: Color { pick(.white, Tone(0x111214)) }

    // MARK: Things you can press

    enum Look: Equatable {
        /// Orange, with a tick or as the main button.
        case picked
        /// A white tile with a fine edge.
        case tile
        /// A row in a white box that has an edge of its own.
        case boxRow
        /// A grey button, or an app that isn't picked.
        case quiet
        /// A line in a list: nothing until you point at it.
        case row
        /// A word in a sentence: Glyo set it, or it's as it came.
        case glyosWord, ownWord
        /// Only the words of it.
        case bare
    }

    enum Touch { case rest, over, down, off }

    func fill(_ look: Look, _ touch: Touch) -> Color {
        switch (look, touch) {
        case (.picked, .rest): action
        case (.picked, .over): actionOver
        case (.picked, .down): actionDown
        case (.picked, .off): actionOff
        case (.tile, .over), (.boxRow, .over): panelOver
        case (.tile, .down), (.boxRow, .down): panelDown
        case (.tile, _): panel
        case (.quiet, .over), (.row, .over): tileOver
        case (.quiet, .down), (.row, .down): tileDown
        case (.quiet, _), (.glyosWord, .off): tile
        case (.glyosWord, .rest): softFill
        case (.glyosWord, .over): softFillOver
        case (.glyosWord, .down): softFillDown
        case (.ownWord, .over): pick(Tone(0xF6F7F9), Tone(0x2F3237))
        case (.ownWord, .down): pick(Tone(0xEBECF0), Tone(0x36393F))
        case (.ownWord, _): pick(Tone(0xFFFFFF), Tone(0x27292D))
        case (.boxRow, _), (.row, _), (.bare, _): .clear
        }
    }

    func edge(_ look: Look, _ touch: Touch) -> Color? {
        switch look {
        case .tile: touch == .over || touch == .down ? hairOver : hair
        case .ownWord: dark ? (strong ? edge : nil) : touch == .over || touch == .down ? hairOver : edge
        case .picked: touch == .off ? nil : actionEdge
        case .glyosWord: touch == .off ? nil : softFillEdge
        default: nil
        }
    }

    // MARK: The tones themselves

    private static let brand = Tone(0xFFB014), ink = Tone(0x121316), paper = Tone(0xF4F4F5), silver = Tone(0xA0A2A9)

    private func pick(_ light: Tone, _ night: Tone) -> Color { (dark ? night : light).color }
    private func pick(_ light: Int, _ night: Int) -> Color { pick(Tone(light), Tone(night)) }
}

private struct Tone {
    var r, g, b, a: Double
    /// 0xFFB014.
    init(_ hex: Int, _ a: Double = 1) {
        (r, g, b) = (Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255)
        self.a = a
    }
    static let white = Tone(0xFFFFFF)
    func with(_ a: Double) -> Tone { var t = self; t.a = a; return t }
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
