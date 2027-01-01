import SwiftUI
import WindowLogic

/// Back to the whole mouse, and on to the part beside this one, with a picture of the real button.
struct NextControl: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.windowIsCalm) private var calm
    @Environment(WindowModel.self) private var model
    let geometry: MouseGeometry
    private var overNext: Bool { model.restingWay == 1 }
    private var overPrevious: Bool { model.restingWay == -1 }

    private static let width = 262.0

    var body: some View {
        ZStack(alignment: .leading) {
            Button(action: model.goHome) {
                HStack(spacing: 6) {
                    Image(systemName: "computermouse").font(.system(size: 12, weight: .semibold))
                    Text("Whole mouse").font(.window13Bold)
                }
                .foregroundStyle(theme.text)
                .fixedSize()
                .padding(.horizontal, 13)
                .frame(height: 32)
            }
            .buttonStyle(FloatingPress())
            .help("Esc")
            // Ends before the sheet does.
            nextAndPrevious.offset(x: 158)
        }
        .onDisappear { model.restingWay = nil }
    }

    @ViewBuilder
    private var nextAndPrevious: some View {
        if let next = model.neighbour(1), let previous = model.neighbour(-1), next.kind != model.open {
            // With two parts, both would go to the same place.
            let both = geometry.parts.count > 2
            HStack(spacing: 0) {
                if both {
                    Button(action: model.previous) {
                        Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.text)
                            .frame(width: 34, height: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(NextPress(isOver: overPrevious))
                    .onHover { rest($0, -1) }
                    .help("←")
                    .accessibilityLabel("Previous: \(previous.name)")
                    Rectangle().fill(theme.hair).frame(width: 1, height: 20)
                }
                Button(action: model.next) {
                    HStack(spacing: 0) {
                        PartPicture(geometry: geometry, part: next).modifier(PressSmaller()).padding(.trailing, 8)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Next").font(.system(size: 11)).foregroundStyle(theme.softText)
                            Text(next.name).font(.window13Bold).foregroundStyle(theme.text).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.text)
                            .offset(x: overNext && !calm ? 2 : 0)
                            .animation(.easeOut(duration: 0.12), value: overNext)
                    }
                    .padding(.leading, both ? 5 : 4)
                    .padding(.trailing, 11)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(NextPress(isOver: overNext))
                .onHover { rest($0, 1) }
                .help("→")
                .accessibilityLabel("Next: \(next.name)")
            }
            .transaction { $0.animation = nil }
            .frame(width: Self.width, height: 40)
            .clipShape(Capsule(style: .circular))
            .modifier(FloatingPill())
            .overlay(alignment: .topLeading) {
                if overPrevious, both {
                    HStack(spacing: 8) {
                        PartPicture(geometry: geometry, part: previous, size: 26)
                        Text(previous.name).font(.window13Bold).foregroundStyle(theme.text).fixedSize()
                    }
                    .padding(.leading, 5)
                    .padding(.trailing, 12)
                    .frame(height: 36)
                    .modifier(FloatingPill())
                    .offset(y: -44)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity.animation(.easeOut(duration: 0.1)))
                }
            }
        }
    }

    private func rest(_ isOver: Bool, _ way: Int) {
        if isOver { model.restingWay = way } else if model.restingWay == way { model.restingWay = nil }
    }
}

private struct IsPressedKey: EnvironmentKey { static let defaultValue = false }
private extension EnvironmentValues {
    var isNextPressed: Bool {
        get { self[IsPressedKey.self] }
        set { self[IsPressedKey.self] = newValue }
    }
}

/// One half of the button: a little darker under the pointer, and more when it's pressed.
private struct NextPress: ButtonStyle {
    let isOver: Bool
    func makeBody(configuration: Configuration) -> some View {
        Face(label: configuration.label, isPressed: configuration.isPressed, isOver: isOver).environment(\.isNextPressed, configuration.isPressed)
    }

    private struct Face<Label: View>: View {
        @Environment(\.windowTheme) private var theme
        let label: Label, isPressed: Bool, isOver: Bool
        var body: some View {
            label.background(isPressed ? theme.nextDown : isOver ? theme.nextOver : .clear).modifier(KeyboardLine(radius: 18, gap: -4))
        }
    }
}

/// A button that floats over the mouse.
private struct FloatingPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(label: configuration.label, isPressed: configuration.isPressed) }

    private struct Face<Label: View>: View {
        @Environment(\.windowTheme) private var theme
        let label: Label, isPressed: Bool
        @State private var isOver = false
        var body: some View {
            label.background(Capsule(style: .circular).fill(isPressed ? theme.nextDown : isOver ? theme.nextOver : .clear)).modifier(FloatingPill())
                .modifier(KeyboardLine(radius: 16)).onHover { isOver = $0 }
        }
    }
}

/// Pressing pushes the picture in, not the whole button.
private struct PressSmaller: ViewModifier {
    @Environment(\.isNextPressed) private var isPressed
    @Environment(\.windowIsCalm) private var calm
    func body(content: Content) -> some View {
        content.animation(.easeOut(duration: 0.1)) { $0.scaleEffect(isPressed && !calm ? 0.92 : 1) }
    }
}

struct FloatingPill: ViewModifier {
    @Environment(\.windowTheme) private var theme
    func body(content: Content) -> some View {
        content
            .background(Capsule(style: .circular).fill(theme.panel).shadow(color: theme.shadow, radius: 5, y: 2))
            .overlay(Capsule(style: .circular).strokeBorder(theme.edge, lineWidth: 0.75))
            .contentShape(Capsule(style: .circular))
    }
}
