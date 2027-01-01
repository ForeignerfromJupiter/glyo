import SwiftUI
import WindowLogic

/// Everything else about the wheel, as sentences. Click a word to change it.
struct WheelMorePage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        let words = model.words
        PageColumn(back: ("Wheel", model.back), title: "More about the wheel", gap: 12) {
            DotLegend(glyoIsOut: nil)
            if words.isSmooth, let note = model.mouseNote(.scrolling) { KeptNote(note: note) }
            ForEach(words.groups, id: \.title) { group in
                VStack(alignment: .leading, spacing: 2) {
                    GroupHeading(title: group.title, place: group.place)
                    if group.sentences.isEmpty {
                        JumpsNote(words: words).padding(.top, 4)
                    }
                    ForEach(Array(group.sentences.enumerated()), id: \.offset) { _, sentence in
                        SentenceView(sentence: sentence)
                    }
                }
            }
            NotHere(places: words.groups.map(\.place))
        }
    }
}

/// The name of a group, and where it works.
struct GroupHeading: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let title: String
    let place: WindowPlace

    var body: some View {
        let isHere = place == .everyApp && !model.scope.isEvery
        let (works, icon) = switch place {
        case .everyApp: ("Every app", "square.grid.2x2")
        case .thisMouse: ("Only this mouse, in every app", "computermouse")
        case .everyMouse: ("Every mouse, in every app", "globe")
        }
        HStack(spacing: 8) {
            Text(title).font(.window13Bold).foregroundStyle(theme.text)
            Rectangle().fill(theme.hair).frame(height: 1)
            if isHere { PlaceIcon(scope: model.scope, size: 15) } else { Image(systemName: icon).font(.system(size: 11.5)).foregroundStyle(theme.softText) }
            Text(isHere ? model.scope.onlyHere : works).font(.window12).foregroundStyle(theme.softText)
        }
        .frame(height: 20)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A sentence that wraps like text, with boxes for the words you can change.
struct SentenceView: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let sentence: Sentence

    /// One word of plain text each, so the line breaks where text would.
    private struct Piece: Identifiable {
        enum Kind { case text(String), word(WindowWord, String, Bool) }
        let id: Int, kind: Kind, isTight: Bool
    }

    private var pieces: [Piece] {
        var out: [Piece] = []
        let scope = model.scope
        for bit in sentence.bits {
            switch bit {
            case let .word(word, text, _) where !scope.canChange(word.place) && word.page != .looks:
                // The same everywhere, so with an app picked it's only said. The looks' page says so for all of itself.
                for part in text.split(separator: " ") { out.append(Piece(id: out.count, kind: .text(String(part)), isTight: false)) }
            case let .text(text):
                for (i, part) in text.split(separator: " ").enumerated() {
                    let tight = i == 0 && !out.isEmpty && ",.".contains(part.first!)
                    out.append(Piece(id: out.count, kind: .text(String(part)), isTight: tight))
                }
            case let .word(word, text, byGlyo):
                out.append(Piece(id: out.count, kind: .word(word, text, model.isLit(byGlyo, word: word)), isTight: false))
            }
        }
        return out
    }

    var body: some View {
        SentenceFlow {
            ForEach(pieces) { piece in
                switch piece.kind {
                case let .text(text):
                    Text(text).font(.system(size: 16)).foregroundStyle(theme.text).layoutValue(key: SentenceFlow.Tight.self, value: piece.isTight)
                        .accessibilityHidden(true)
                case let .word(word, text, byGlyo):
                    WordBox(word: word, text: text, byGlyo: byGlyo, spoken: sentence.spoken).layoutValue(key: SentenceFlow.Box.self, value: true)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(sentence.spoken)
    }
}

/// Lays words out in lines, 32 points apart.
struct SentenceFlow: Layout {
    /// A full stop or a comma: right behind what it ends. Behind a box it goes a little closer, or it seems to float.
    struct Tight: LayoutValueKey { static let defaultValue = false }
    struct Box: LayoutValueKey { static let defaultValue = false }
    private let gap = 4.5, row = 32.0

    private func places(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x = 0.0, y = 0.0, far = 0.0, points: [CGPoint] = [], isBox = false
        for (i, view) in views.enumerated() {
            let size = view.sizeThatFits(.unspecified), before = i == 0 ? 0 : view[Tight.self] ? (isBox ? -0.5 : 0) : gap
            if x + before + size.width > width, x > 0, !view[Tight.self] { x = 0; y += row } else { x += before }
            isBox = view[Box.self]
            points.append(CGPoint(x: x, y: y + (row - size.height) / 2))
            x += size.width
            far = max(far, x)
        }
        return (points, CGSize(width: far, height: y + row))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(proposal.width ?? 600, subviews).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, places(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
}

struct WordFrameKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// A word you can change. The dot says whose work it is.
private struct WordBox: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.windowIsCalm) private var calm
    @Environment(WindowModel.self) private var model
    let word: WindowWord
    let text: String
    let byGlyo: Bool
    let spoken: String

    var body: some View {
        let isOpen = model.openWord == word
        Button { model.toggleList(word) } label: {
            HStack(spacing: 5) {
                if !isOpen { WindowDot(byGlyo: byGlyo, size: 7, place: word.place) }
                Text(text).font(.system(size: 16, weight: .medium)).contentTransition(calm ? .identity : .opacity)
                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 8.5, weight: .bold)).opacity(0.7)
            }
            .foregroundStyle(isOpen ? theme.onAction : byGlyo ? theme.mark : theme.text)
            .fixedSize()
            .padding(.horizontal, 9)
            .frame(height: 28)
        }
        .buttonStyle(Pressable(isOpen ? .picked : byGlyo ? .glyosWord : .ownWord, radius: 7))
        .anchorPreference(key: WordFrameKey.self, value: .bounds) { isOpen ? $0 : nil }
        .accessibilityLabel(text)
        .accessibilityHint("In “\(spoken)” Opens the choices.")
        .accessibilityValue(model.meaning(byGlyo))
    }
}
