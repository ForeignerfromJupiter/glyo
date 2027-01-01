import SwiftUI

/// The look of everything you can press: at rest, under the pointer, pressed, greyed, and with the keyboard on it. The
/// colours of each are in `WindowTheme`.
struct Pressable: ButtonStyle {
    let look: WindowTheme.Look
    var radius = 8.0
    /// For the menu bar menu, which looks after the keyboard itself.
    var hasKeyboard = false

    init(_ look: WindowTheme.Look, radius: Double = 8, hasKeyboard: Bool = false) {
        self.look = look
        self.radius = radius
        self.hasKeyboard = hasKeyboard
    }

    func makeBody(configuration: Configuration) -> some View { Face(label: configuration.label, isPressed: configuration.isPressed, look: look, radius: radius, hasKeyboard: hasKeyboard) }

    private struct Face<Label: View>: View {
        @Environment(\.windowTheme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        let label: Label
        let isPressed: Bool
        let look: WindowTheme.Look
        let radius: Double
        let hasKeyboard: Bool
        @State private var isOver = false

        var body: some View {
            let touch: WindowTheme.Touch = !isEnabled ? .off : isPressed ? .down : isOver ? .over : .rest
            label
                .opacity(look == .bare && isPressed ? 0.65 : 1)
                .background(windowShape(radius).fill(theme.fill(look, touch)))
                .overlay { if let edge = theme.edge(look, touch) { windowShape(radius).strokeBorder(edge, lineWidth: 1).allowsHitTesting(false) } }
                .contentShape(windowShape(radius))
                // Rows in a box touch its edges, so there the line is inside.
                .modifier(KeyboardLine(radius: look == .boxRow || radius == 0 ? 9 : radius, gap: look == .boxRow || radius == 0 ? -5 : 2, isOn: hasKeyboard))
                .onHover { isOver = $0 }
        }
    }
}

extension ButtonStyle where Self == Pressable {
    /// Words you can press, without anything behind them.
    static var bare: Pressable { Pressable(.bare, radius: 5) }
}

/// A line around something means the keyboard is on it, and nothing else ever has one.
struct KeyboardLine: ViewModifier {
    @Environment(\.windowTheme) private var theme
    @Environment(\.isFocused) private var isFocused
    let radius: Double
    /// Rows that touch each other have it inside.
    var gap = 2.0
    var isOn = false
    #if DEBUG
    /// For pictures: the keyboard has nowhere to be while the screen is locked.
    static let showsAll = UserDefaults.standard.bool(forKey: "GlyoKeyboardLines")
    #else
    static let showsAll = false
    #endif

    func body(content: Content) -> some View {
        content.overlay {
            if isFocused || isOn || Self.showsAll {
                windowShape(radius + gap + 2).strokeBorder(theme.focus, lineWidth: 2).padding(-gap - 2).allowsHitTesting(false)
            }
        }
    }
}

/// What's picked has one, so it doesn't need its colour to be seen.
struct Tick: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 9.5, weight: .heavy)).foregroundStyle(isEnabled ? theme.onAction : theme.onActionOff).accessibilityHidden(true)
    }
}

/// "This changed": an orange circle with a tick in it.
struct TickCircle: View {
    @Environment(\.windowTheme) private var theme
    var body: some View { Tick().frame(width: 20, height: 20).background { OrangeCircle() } }
}

/// The circle behind a sign.
struct OrangeCircle: View {
    @Environment(\.windowTheme) private var theme
    var body: some View {
        Circle().fill(theme.action).overlay { if let edge = theme.actionEdge { Circle().strokeBorder(edge, lineWidth: 1) } }
    }
}
