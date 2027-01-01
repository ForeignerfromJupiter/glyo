import GlyoModel
import SwiftUI
import WindowLogic

/// Small things every page of the main window is made of.
enum WindowSize {
    static let window = CGSize(width: 1040, height: 730)
    static let foot = 74.0
    /// The pages end 24 points before the edge then. Narrower than this, all of it scrolls sideways.
    static let leastWidth = 1016.0
    /// Where the white sheet begins, in light.
    static let sheet = 452.0
    /// Where the settings of a part begin, beside the drawing.
    static let column = 478.0, columnWidth = 522.0
    static var stage: CGSize { CGSize(width: window.width, height: window.height - foot) }
}

extension Font {
    static let window13 = Font.system(size: 13)
    static let window13Bold = Font.system(size: 13, weight: .semibold)
    static let window12 = Font.system(size: 12)
}

/// From 16 up it's a pill or a circle, half as round as it's high. There a line round the smooth kind of corner comes out broken.
func windowShape(_ radius: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: radius < 16 ? .continuous : .circular) }

/// White box with a fine edge.
struct WindowBox<Content: View>: View {
    @Environment(\.windowTheme) private var theme
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .frame(maxWidth: .infinity)
            .background(theme.panel)
            .clipShape(windowShape(11))
            .overlay(windowShape(11).strokeBorder(theme.hair, lineWidth: 1))
    }
}

struct WindowHair: View {
    @Environment(\.windowTheme) private var theme
    var inset = 0.0
    var body: some View { Rectangle().fill(theme.hair).frame(height: 1).padding(.leading, inset).accessibilityHidden(true) }
}

struct PushButton: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    var icon: String?
    var isMain = false
    var height = 30.0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .medium)) }
                Text(title)
            }
            .font(.system(size: 13, weight: isMain ? .semibold : .medium))
            .foregroundStyle(isMain ? (isEnabled ? theme.onAction : theme.onActionOff) : isEnabled ? theme.text : theme.offText)
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(height: height)
        }
        .buttonStyle(Pressable(isMain ? .picked : .quiet))
    }
}

/// On: orange with a black knob. Off: hollow, like everything that's as it came.
struct WindowSwitch: View {
    let title: String
    let isOn: Bool
    let change: (Bool) -> Void

    var body: some View {
        Button { change(!isOn) } label: { Color.clear.frame(width: 29, height: 17) }
            .buttonStyle(Face(isOn: isOn))
            .accessibilityRepresentation { Toggle(title, isOn: Binding(get: { isOn }, set: { change($0) })) }
    }

    private struct Face: ButtonStyle {
        let isOn: Bool
        func makeBody(configuration: Configuration) -> some View { Picture(isOn: isOn, isPressed: configuration.isPressed) }
    }

    private struct Picture: View {
        @Environment(\.windowTheme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let isOn: Bool, isPressed: Bool
        @State private var isOver = false

        var body: some View {
            let touch: WindowTheme.Touch = !isEnabled ? .off : isPressed ? .down : isOver ? .over : .rest
            let quiet = isEnabled ? theme.softText : theme.offText
            Capsule(style: .circular).fill(theme.fill(isOn ? .picked : .row, touch))
                .overlay { if !isOn { Capsule(style: .circular).strokeBorder(quiet, lineWidth: 1.5) } }
                .frame(width: 29, height: 17)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Capsule(style: .circular).fill(isOn ? (isEnabled ? theme.onAction : theme.onActionOff) : quiet)
                        .frame(width: isOn ? 15 : 11, height: isOn ? 13 : 9).padding(.horizontal, isOn ? 2 : 4)
                }
                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: isOn)
                .contentShape(Rectangle().inset(by: -6))
                .modifier(KeyboardLine(radius: 8.5))
                .onHover { isOver = $0 }
        }
    }
}

/// Like the Mac's own slider: it also works with the click that brings the window to the front.
private struct TakesFirstClick: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) { content.allowsWindowActivationEvents(true) } else { content }
    }
}

/// The page's own slider. `change` runs while it moves, `ended` once, when it's let go.
struct WindowSlider: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    /// What it says now: "57%".
    var value: String?
    let low: String, high: String
    /// 0 to 1.
    let position: Double
    /// Something above it says what it is already.
    var isBare = false
    /// One press of an arrow key.
    var step = 0.02
    var isOn: Bool?
    var toggle: ((Bool) -> Void)?
    let change: (Double) -> Void
    /// True: it was one step, by an arrow key or VoiceOver.
    var ended: (Bool) -> Void = { _ in }
    @Environment(WindowModel.self) private var model
    @FocusState private var focused: Bool
    @State private var dragging = false
    @State private var isOver = false
    /// Where on the knob it was taken, so it doesn't jump to the pointer.
    @State private var grab = 0.0

    private static let knob = 24.0

    var body: some View {
        VStack(spacing: 7) {
            if !isBare { HStack(spacing: 8) {
                Text(title).font(.window13).foregroundStyle(theme.text)
                if let isOn, let toggle { WindowSwitch(title: title, isOn: isOn, change: toggle) }
                Spacer(minLength: 4)
                if let value {
                    Text(value).font(.window12).monospacedDigit().foregroundStyle(theme.softText)
                        // Not `numericText`: macOS keeps every size it drew a rolling digit in, over 1 MB per change, until Glyo quits.
                        .contentTransition(reduceMotion || dragging ? .identity : .opacity)
                }
            }
            // The same height with a switch and without, so two sliders beside each other line up.
            .frame(height: 17) }
            GeometryReader { proxy in
                let travel = proxy.size.width - Self.knob, x = travel * min(max(position, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule(style: .circular).fill(theme.well).frame(height: 5)
                    Capsule(style: .circular).fill(isOn == false ? theme.barOff : dragging ? theme.actionDown : isOver ? theme.actionOver : theme.action).frame(width: x + Self.knob / 2, height: 5)
                    knob.offset(x: x)
                }
                .frame(height: 17)
                .contentShape(Rectangle().inset(by: -4))
                .onHover { isOver = $0 }
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !dragging {
                            dragging = true
                            let on = drag.startLocation.x - x
                            grab = (0...Self.knob).contains(on) ? on : Self.knob / 2
                        }
                        change(min(max((drag.location.x - grab) / travel, 0), 1))
                    }
                    .onEnded { _ in dragging = false; ended(false) })
                .modifier(TakesFirstClick())
                .animation(reduceMotion || dragging ? nil : .smooth(duration: 0.25), value: position)
            }
            .frame(height: 17)
            // By the keyboard only, like the Mac’s own slider.
            .focusable(interactions: .activate)
            .focused($focused)
            .focusEffectDisabled()
            .onMoveCommand { direction in
                switch direction {
                case .left, .down: move(-1)
                case .right, .up: move(1)
                @unknown default: break
                }
            }
            .accessibilityRepresentation {
                Slider(value: Binding(get: { position }, set: { change($0); ended(true) }), in: 0...1, step: step) { Text(title) }
                    .accessibilityValue(value ?? "\(Int((position * 100).rounded()))%")
            }
            HStack { Text(low); Spacer(); Text(high) }.font(.window12).foregroundStyle(theme.softText).accessibilityHidden(true)
        }
        .onChange(of: focused) { if focused { model.focusedSlider = title } else if model.focusedSlider == title { model.focusedSlider = nil } }
        .onDisappear { if model.focusedSlider == title { model.focusedSlider = nil } }
    }

    /// Black in light, white in dark. Its ring says what the pointer does with it.
    private var knob: some View {
        let isOff = isOn == false
        return Capsule(style: .circular).fill(isOff ? theme.offText : theme.knob).frame(width: Self.knob, height: 17)
            .overlay { if let edge = theme.knobEdge { Capsule(style: .circular).strokeBorder(edge, lineWidth: 2) } }
            .shadow(color: theme.knobShadow, radius: 1.6, y: 0.8)
            .overlay { if focused { Capsule(style: .circular).strokeBorder(theme.focus, lineWidth: 2).padding(-4) } }
            .background {
                if !isOff, dragging || isOver { Capsule(style: .circular).fill(dragging ? theme.actionDown : theme.actionOver).padding(dragging ? -4.5 : -3) }
            }
    }

    private func move(_ by: Double) {
        change(min(max(position + by * step, 0), 1))
        ended(true)
    }
}

/// Filled: Glyo does it. Hollow: as the mouse came. The sign besides the colour.
struct WindowDot: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(WindowModel.self) private var model
    let byGlyo: Bool
    var size = 8.0
    /// Whose work it speaks for. With an app picked, its icon stands where the dot would.
    var place = WindowPlace.everyApp
    var body: some View {
        if byGlyo, place == .everyApp, !model.scope.isEvery {
            PlaceIcon(scope: model.scope, size: size + 7)
        } else {
            dot
        }
    }

    private var dot: some View {
        Group {
            if byGlyo {
                Circle().fill(isEnabled ? theme.dotSmall : theme.onActionOff).overlay { if let edge = theme.dotSmallEdge, isEnabled { Circle().strokeBorder(edge, lineWidth: 1.25) } }
            } else { Circle().strokeBorder(theme.softText, lineWidth: 1.5) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// What the filled and the hollow dot mean. While Glyo is out, one line says why nothing is filled.
struct DotLegend: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let glyoIsOut: String?
    var body: some View {
        HStack(spacing: 14) {
            if let glyoIsOut {
                HStack(spacing: 5) { WindowDot(byGlyo: false); Text(glyoIsOut) }
            } else {
                HStack(spacing: 5) { WindowDot(byGlyo: true); Text(model.scope.isEvery ? "Glyo does it" : model.scope.onlyHere) }
                HStack(spacing: 5) { WindowDot(byGlyo: false); Text(model.scope.isEvery ? "As the mouse came" : model.scope.sameAs) }
            }
        }
        .font(.window13)
        .foregroundStyle(theme.softText)
        .fixedSize()
    }
}

/// The shape of a scroll: how fast the page moves after a flick, and how it comes to rest.
struct FeelCurve: View {
    let kind: ScrollPreset
    let ink: Color, area: Color
    var width = 1.75

    private func speed(_ x: Double) -> Double {
        let rise = x / 0.07
        switch kind {
        case .precise: return x < 0.07 ? rise * 0.55 : 0.55 * exp(-(x - 0.07) / 0.09)
        case .natural: return x < 0.07 ? rise * 0.72 : 0.72 * exp(-(x - 0.07) / 0.23)
        case .fast: return x < 0.07 ? rise : exp(-(x - 0.07) / 0.42)
        case .noGlide: return x < 0.07 ? rise * 0.66 : x < 0.34 ? 0.66 : max(0, 0.66 - (x - 0.34) / 0.05)
        }
    }

    var body: some View {
        Canvas { context, size in
            var line = Path()
            for i in 0...120 {
                let x = Double(i) / 120, point = CGPoint(x: size.width * x, y: size.height - 1.5 - (size.height - 4) * speed(x))
                if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            var under = line
            under.addLine(to: CGPoint(x: size.width, y: size.height))
            under.addLine(to: CGPoint(x: 0, y: size.height))
            under.closeSubpath()
            context.fill(under, with: .color(area))
            context.stroke(line, with: .color(ink), style: StrokeStyle(lineWidth: width, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
