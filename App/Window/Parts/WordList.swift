import SwiftUI
import WindowLogic

/// Puts the open list under its word, over everything else in the window.
struct WordListOverlay: View {
    @Environment(\.windowIsCalm) private var calm
    @Environment(WindowModel.self) private var model
    let anchor: Anchor<CGRect>?

    var body: some View {
        GeometryReader { proxy in
            if let anchor, let word = model.openWord {
                let frame = proxy[anchor], words = model.pageWords(for: word)
                let options = words.options(for: word)
                let sliders = word == .turning ? WheelSliders.count(model) : 0
                let width = options.contains { $0.detail.count > 40 } || sliders > 0 ? 388.0 : 330.0
                let height = WordList.height(options, heading: words.heading(for: word) != nil, sliders: sliders)
                // Below the word if there's room, else above it.
                let below = frame.maxY + 9 + height < WindowSize.window.height - 8
                let y = below ? frame.maxY + 9 : max(frame.minY - 9 - height, 8)
                let x = min(max(frame.minX - 24, WindowSize.column - 20), WindowSize.window.width - width - 14)
                let tip = min(max(frame.midX - x - 9, 16), width - 34)
                WordList(word: word, words: words, options: options, width: width, tip: tip, isBelow: below)
                    .frame(width: width, height: height)
                    .onAppear { model.listFrame = CGRect(x: x, y: y, width: width, height: height); model.wordFrame = frame }
                    .onChange(of: frame) { model.wordFrame = frame }
                    .onChange(of: CGRect(x: x, y: y, width: width, height: height)) { _, new in model.listFrame = new }
                    .id(word)
                    .transition(ListGrows(from: UnitPoint(x: (tip + 9) / width, y: below ? 0 : 1), calm: calm))
                    .offset(x: x, y: y)
            }
        }
    }
}

private struct ListGrows: Transition {
    let from: UnitPoint
    let calm: Bool
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .animation(phase == .didDisappear ? .easeOut(duration: 0.08) : .easeOut(duration: 0.12)) { $0.opacity(phase.isIdentity ? 1 : 0) }
            .animation(.easeOut(duration: 0.16)) { $0.scaleEffect(phase == .willAppear && !calm ? 0.96 : 1, anchor: from) }
            .allowsHitTesting(phase != .didDisappear)
    }
}

/// The choices for one word: what each is, and what you'll notice.
struct WordList: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let word: WindowWord
    let words: any PageWords
    let options: [WindowLogic.Option]
    let width: Double, tip: Double
    let isBelow: Bool

    private static func row(_ o: WindowLogic.Option) -> Double { o.detail.isEmpty ? 32 : o.detail.count > 52 ? 63 : 48 }

    static func height(_ options: [WindowLogic.Option], heading: Bool, sliders: Int) -> Double {
        28 + options.map(row).reduce(0, +) + Double(options.count - 1) * 2 + (heading ? 28 : 0) + (sliders > 0 ? 25 : 0) + Double(sliders) * 63 + Double(max(sliders - 1, 0)) * 12
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let heading = words.heading(for: word) {
                Text(heading).font(.window13Bold).foregroundStyle(theme.text).frame(height: 16)
            }
            VStack(spacing: 2) {
                ForEach(Array(options.enumerated()), id: \.offset) { i, option in
                    Button { model.choose(word, option: i) } label: { row(option, isLit: model.litOption == i) }
                        .buttonStyle(QuietPress())
                        .onHover { if $0 { model.litOption = i } else if model.litOption == i { model.litOption = nil } }
                        .accessibilityAddTraits(option.isOn ? .isSelected : [])
                }
            }
            if word == .turning, WheelSliders.count(model) > 0 {
                WindowHair()
                WheelSliders()
            }
        }
        .padding(14)
        .frame(width: width, alignment: .top)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(windowShape(14).fill(theme.panel))
        .overlay(windowShape(14).strokeBorder(theme.edge, lineWidth: 0.75))
        .overlay(alignment: isBelow ? .topLeading : .bottomLeading) {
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
        .compositingGroup()
        .shadow(color: theme.listShadow, radius: 22, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(words.heading(for: word) ?? "Choices")
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { model.closeList() }
    }

    private func row(_ option: WindowLogic.Option, isLit: Bool) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(option.title).font(.system(size: 13, weight: option.isOn ? .semibold : .medium)).foregroundStyle(option.isOn ? theme.onAction : theme.text)
                if !option.detail.isEmpty {
                    Text(option.detail).font(.window12).foregroundStyle(option.isOn ? theme.onActionSoft : theme.softText)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            if option.isOn { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.onAction).accessibilityHidden(true) }
        }
        .padding(.horizontal, 10)
        .frame(height: Self.row(option))
        .background(windowShape(8).fill(option.isOn ? theme.action : isLit ? theme.tile : .clear))
        .overlay { if option.isOn, isLit { windowShape(8).strokeBorder(theme.onAction.opacity(0.7), lineWidth: 1.5).padding(1.5) } }
    }
}

/// How the wheel spins and clicks. These go into the mouse itself, so they're written once, when the slider is let go.
struct WheelSliders: View {
    @Environment(WindowModel.self) private var model
    /// The page of the button behind the wheel has only the first.
    var withStrength = true
    @State private var force: Double?
    @State private var strength: Double?

    static func count(_ model: WindowModel) -> Int {
        let words = model.words
        return (words.flickForce != nil ? 1 : 0) + (words.clickStrength != nil ? 1 : 0)
    }

    var body: some View {
        let words = model.words
        if let now = words.flickForce {
            let value = force ?? Double(now)
            WindowSlider(title: "What sets it spinning", low: "A soft flick", high: "Only a hard flick", position: (value - 1) / 99,
                         change: { force = 1 + $0 * 99 }, ended: {
                             if let force, Int(force.rounded()) != now { model.make(model.words.settingFlickForce(Int(force.rounded())), on: .turning) }
                             force = nil
                         })
        }
        if withStrength, let now = words.clickStrength {
            let value = strength ?? Double(now)
            WindowSlider(title: "How strong the clicks are", value: "\(Int(value.rounded()))%", low: "Light", high: "Strong", position: (value - 1) / 99,
                         change: { strength = 1 + $0 * 99 }, ended: {
                             if let strength, Int(strength.rounded()) != now { model.make(model.words.settingClickStrength(Int(strength.rounded())), on: .turning) }
                             strength = nil
                         })
        }
    }
}
