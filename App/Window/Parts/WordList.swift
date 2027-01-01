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
                let width = word == .ringButton || word == .ringButton2 ? 300.0 : options.contains { $0.detail.count > 40 } || sliders > 0 ? 388.0 : 330.0
                // A mouse with very many buttons: the list scrolls.
                let height = min(WordList.height(options, heading: words.heading(for: word) != nil, sliders: sliders), 470, model.room.height - 16)
                // Below the word if there's room, else above it.
                let below = frame.maxY + 9 + height < model.room.height - 8
                let y = below ? frame.maxY + 9 : max(min(frame.minY - 9, model.room.height - 8) - height, 8)
                let x = min(max(frame.minX - 24, WindowSize.column - 20), model.width - width - 14)
                let tip = min(max(frame.midX - x - 9, 16), width - 34)
                // Where both are in the window, for its clicks. A narrow window may have been scrolled sideways.
                let moved = proxy.frame(in: .named("window")).origin
                let wordNow = frame.offsetBy(dx: moved.x, dy: moved.y), list = CGRect(x: x, y: y, width: width, height: height).offsetBy(dx: moved.x, dy: moved.y)
                WordList(word: word, words: words, options: options, width: width, tip: tip, isBelow: below)
                    .frame(width: width, height: height)
                    .onAppear { model.listFrame = list; model.wordFrame = wordNow }
                    .onChange(of: wordNow) { _, new in model.wordFrame = new }
                    .onChange(of: list) { _, new in model.listFrame = new }
                    .id(word)
                    .transition(ListGrows(from: UnitPoint(x: (tip + 9) / width, y: below ? 0 : 1), calm: calm))
                    .offset(x: x, y: y)
            }
        }
    }
}

struct ListGrows: Transition {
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
            if Self.height(options, heading: false, sliders: 0) > 470 {
                ScrollViewReader { reader in
                    ScrollView { rows.padding(4) }.padding(-4)
                        .onChange(of: model.litOption) { _, lit in if let lit { reader.scrollTo(lit) } }
                }
            } else {
                rows
            }
            if word == .turning, WheelSliders.count(model) > 0 {
                WindowHair()
                WheelSliders()
            }
        }
        .padding(14)
        .frame(width: width, alignment: .top)
        .frame(maxHeight: .infinity, alignment: .top)
        .modifier(PointingPanel(tip: tip, isBelow: isBelow))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(words.heading(for: word) ?? "Choices")
        // Not while there's an Undo at the top: VoiceOver has to get there.
        .accessibilityAddTraits(model.visibleChange == nil ? .isModal : [])
        .accessibilityAction(.escape) { model.closeList() }
    }

    private var rows: some View {
        VStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, option in
                Button { model.choose(word, option: i) } label: { row(option, hasKeyboard: model.litOption == i) }
                    .buttonStyle(Pressable(option.isOn ? .picked : .row))
                    .accessibilityAddTraits(option.isOn ? .isSelected : [])
            }
        }
    }

    private func row(_ option: WindowLogic.Option, hasKeyboard: Bool) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(option.title).font(.system(size: 13, weight: option.isOn ? .semibold : .medium)).foregroundStyle(option.isOn ? theme.onAction : theme.text)
                if !option.detail.isEmpty {
                    Text(option.detail).font(.window12).foregroundStyle(option.isOn ? theme.onActionSoft : theme.softText)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            if option.isOn { Tick() }
        }
        .padding(.horizontal, 10)
        .frame(height: Self.row(option))
        .overlay { if hasKeyboard { windowShape(11).strokeBorder(theme.focus, lineWidth: 2).padding(-3) } }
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
                         change: { force = 1 + $0 * 99 }, ended: { isStep in
                             if let force, Int(force.rounded()) != now { model.make(model.words.settingFlickForce(Int(force.rounded())), on: .turning, stepOf: isStep ? .flick : nil) }
                             force = nil
                         })
        }
        if withStrength, let now = words.clickStrength {
            let value = strength ?? Double(now)
            WindowSlider(title: "How strong the clicks are", value: "\(Int(value.rounded()))%", low: "Light", high: "Strong", position: (value - 1) / 99,
                         change: { strength = 1 + $0 * 99 }, ended: { isStep in
                             if let strength, Int(strength.rounded()) != now { model.make(model.words.settingClickStrength(Int(strength.rounded())), on: .turning, stepOf: isStep ? .clicks : nil) }
                             strength = nil
                         })
        }
    }
}
