import SwiftUI
import WindowLogic

struct PopupFrameKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// What a list, a bubble's choices and a question stand on: a panel that points at what it belongs to.
struct PointingPanel: ViewModifier {
    @Environment(\.windowTheme) private var theme
    /// From its left edge. Nil: it doesn't point.
    let tip: Double?
    let isBelow: Bool

    func body(content: Content) -> some View {
        content
            .background(windowShape(14).fill(theme.panel))
            .overlay(windowShape(14).strokeBorder(theme.edge, lineWidth: 0.75))
            .overlay(alignment: isBelow ? .topLeading : .bottomLeading) {
                if let tip {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: 9))
                        p.addLine(to: CGPoint(x: 9, y: 0))
                        p.addLine(to: CGPoint(x: 18, y: 9))
                    }
                    .fill(theme.panel)
                    .frame(width: 18, height: 9)
                    .scaleEffect(y: isBelow ? 1 : -1)
                    .offset(x: tip, y: isBelow ? -8.5 : 8.5)
                }
            }
            .compositingGroup()
            .shadow(color: theme.listShadow, radius: 22, y: 10)
    }
}

extension WindowModel.Popup {
    var isAtTheName: Bool { self == .mouse || self == .putBack }
    var isAtTheGear: Bool { [.glyo, .licenses, .awayMice, .load].contains(self) }
    /// It belongs to the line at the bottom, which is as wide as the window.
    var isAtTheBottom: Bool { [.addPlace, .morePlaces, .whichMice, .placeMenu, .forget].contains(self) }
}

/// Puts what floats over the page of the ring beside what was clicked.
struct PopupOverlay: View {
    @Environment(\.windowIsCalm) private var calm
    @Environment(WindowModel.self) private var model
    let anchor: Anchor<CGRect>?

    private let top = 8.0
    private var bottom: Double { model.room.height - 8 }

    var body: some View {
        GeometryReader { proxy in
            if let anchor, let popup = model.popup {
                let frame = proxy[anchor], width = Self.width(popup)
                let rows = model.rows(of: popup), tall = rows.isEmpty ? Self.height(popup) : PopupList.height(rows)
                let fitsBelow = frame.maxY + 9 + tall <= bottom, fitsAbove = frame.minY - 9 - tall >= top
                // A bubble in the middle has too little room on both sides: then it stands as low as it can.
                let isBelow = fitsBelow || !fitsAbove, y = fitsBelow ? frame.maxY + 9 : max(bottom - tall, top)
                let left = popup.isAtTheName || popup == .moreMice ? frame.minX : popup.isAtTheBottom ? 14 : WindowSize.column - 20
                let x = min(max(popup.isAtTheName ? left : popup.isAtTheBottom ? frame.minX - 8 : frame.midX - width / 2, left), model.width - width - 14)
                let tip = fitsBelow || fitsAbove ? min(max(frame.midX - x - 9, 16), width - 34) : nil
                let moved = proxy.frame(in: .named("window")).origin, wordNow = frame.offsetBy(dx: moved.x, dy: moved.y)
                OrScrolls(isOn: model.isSmall) {
                    switch popup {
                    case let .bubble(i): BubbleChoices(index: i)
                    case .howItWorks: HowItWorks()
                    case .reset: ResetRing()
                    case .mouse: AboutMouse()
                    case .putBack:
                        PopupQuestion(title: "Put the \(model.mouseName) back to how it was?",
                                      text: "How its wheel turns and how fast its sensor is go back to before Glyo. Your buttons and your scrolling stay. Undo brings this back.",
                                      yes: "Put It Back", no: "Keep It", action: model.putMouseBack, cancel: model.closeList)
                    case .forget:
                        PopupQuestion(title: "Forget what’s different \(model.scope.inPlace)?", text: model.forgetText,
                                      yes: "Forget It", no: "Keep It", action: model.forgetPlace, cancel: model.closeList)
                    case .addPlace, .morePlaces, .whichMice, .placeMenu, .moreMice: PopupList(rows: rows)
                    case .glyo: GlyoItself()
                    case .licenses: Licenses()
                    case .awayMice: AwayMice()
                    case .load: LoadQuestion()
                    }
                }
                .frame(width: width)
                .modifier(PointingPanel(tip: tip, isBelow: isBelow))
                .accessibilityElement(children: .contain)
                // Not while there's an Undo at the top: VoiceOver has to get there.
                .accessibilityAddTraits(model.visibleChange == nil ? .isModal : [])
                .accessibilityAction(.escape) { model.closeList() }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("window")) } action: { model.listFrame = $0 }
                .onAppear { model.wordFrame = wordNow }
                .onChange(of: wordNow) { _, new in model.wordFrame = new }
                .id(popup)
                .transition(ListGrows(from: UnitPoint(x: ((tip ?? width / 2) + 9) / width, y: isBelow ? 0 : 1), calm: calm))
                .frame(height: !isBelow ? frame.minY - 9 - top : model.isSmall ? bottom - y : nil, alignment: isBelow ? .top : .bottom)
                .offset(x: x, y: isBelow ? y : top)
            }
        }
    }

    private static func width(_ popup: WindowModel.Popup) -> Double {
        switch popup { case .bubble: 318; case .howItWorks: 400; case .reset, .mouse, .putBack, .forget: 340; case .addPlace, .morePlaces, .whichMice, .moreMice: 270; case .placeMenu, .licenses: 320; case .glyo, .awayMice: 360; case .load: 400 }
    }

    /// What it needs, to choose between above and below.
    private static func height(_ popup: WindowModel.Popup) -> Double {
        switch popup { case .bubble: BubbleChoices.height; case .howItWorks: 350; case .reset: 150; case .mouse: 260; case .glyo: 430; case .load: 400; case .licenses: 140; case .awayMice: 380; case .forget, .putBack: 150; default: 0 }
    }
}

/// In a window on a small screen, what's higher than its room scrolls.
private struct OrScrolls<Content: View>: View {
    let isOn: Bool
    @ViewBuilder let content: Content
    var body: some View {
        if isOn { ViewThatFits(in: .vertical) { content; ScrollView { content } } } else { content }
    }
}

/// The five things a bubble can be.
private struct BubbleChoices: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let index: Int

    /// The name, five lines of 46 and the one below them.
    static let height = 338.0

    private func icon(_ kind: RingWords.Kind) -> String {
        switch kind {
        case .app: "app"
        case .action: "bolt"
        case .group: "ellipsis.circle"
        case .smart: "sparkles"
        case .nothing: "circle.dashed"
        }
    }

    var body: some View {
        let slot = model.ringWords.slot(.init(index)), now = RingWords.Kind(slot)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                BubbleIcon(slot: slot, ink: theme.text, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(slot.map(RingWords.name) ?? "An empty place").font(.window13Bold).foregroundStyle(theme.text).lineLimit(1)
                    Text("This bubble…").font(.window12).foregroundStyle(theme.softText)
                }
            }
            .padding(.leading, 2)
            .frame(height: 36)
            VStack(spacing: 2) {
                ForEach(Array(RingWords.Kind.allCases.enumerated()), id: \.element) { i, kind in
                    let isNow = kind == now
                    Button { model.choose(kind, at: index) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: icon(kind)).font(.system(size: 14)).foregroundStyle(isNow ? theme.onAction : theme.softText).frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(kind.title).font(.system(size: 13, weight: isNow ? .semibold : .medium)).foregroundStyle(isNow ? theme.onAction : theme.text)
                                Text(kind.detail).font(.window12).foregroundStyle(isNow ? theme.onActionSoft : theme.softText)
                            }
                            .lineLimit(1)
                            Spacer(minLength: 4)
                            if isNow { Tick() }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 46)
                        .overlay { if model.litOption == i { windowShape(11).strokeBorder(theme.focus, lineWidth: 2).padding(-3) } }
                    }
                    .buttonStyle(Pressable(isNow ? .picked : .row))
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isNow ? .isSelected : [])
                }
            }
            Text("Drag a bubble onto another to swap them.").font(.window12).foregroundStyle(theme.softText).padding(.leading, 10).frame(height: 16)
        }
        .padding(14)
    }
}

private struct HowItWorks: View {
    @Environment(\.windowTheme) private var theme

    private let tips: [(icon: String, title: String, text: String)] = [
        ("hand.point.up.left", "Flick", "Hold the button, flick toward a bubble and let go. It works right away, and the ring never even appears."),
        ("app.badge", "Apps", "Let go on an app to open it. Rest on it, or keep moving past it, and its windows and video tabs fan out."),
        ("ellipsis.circle", "More", "A group fans out the same way. Move back toward the middle to fold it."),
        ("computermouse", "Scroll", "With the ring open, scroll over volume, brightness or a track to turn it like a dial. Anywhere else you go from bubble to bubble."),
        ("escape", "Cancel", "Let go in the middle, or press Esc."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(tips, id: \.title) { tip in
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: tip.icon).font(.system(size: 14)).foregroundStyle(theme.softText).frame(width: 20).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tip.title).font(.window13Bold).foregroundStyle(theme.text)
                        Text(tip.text).font(.window13).lineSpacing(1.5).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ResetRing: View {
    @Environment(WindowModel.self) private var model

    var body: some View {
        PopupQuestion(title: "Start over with the ring?",
                      text: "Its bubbles, its size and what it starts with go back to how they came. The button that opens it stays. Undo brings yours back.",
                      yes: "Reset", no: "Keep Mine", action: model.resetRing, cancel: model.closeList)
    }
}
