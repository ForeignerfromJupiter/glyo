import GlyoModel
import SwiftUI
import WindowLogic

/// The wheel: how scrolling feels, and trying it.
struct WheelPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        let words = model.words, kept = model.mouseNote(.scrolling)
        PageColumn(title: "Wheel", detail: "How the page moves when you scroll.", gap: 12) {
            if words.isSmooth {
                if let kept { KeptNote(note: kept) }
                FeelPicker(words: words)
                sliders(words)
                // A flick in this window feels like in every app, so with another one picked there's nothing to feel here.
                // Nor when this mouse has its own.
                if kept == nil, model.scope.isEvery || model.scope.kind == .device { FlickBox(words: words) }
                if kept == nil, let note = model.scope.scrollingNote { OwnNote(note: note, thing: .scrolling, isShort: model.scope.kind == .device) }
            } else {
                JumpsNote(words: words)
            }
            press
            door
        }
    }

    private func sliders(_ words: WheelWords) -> some View {
        WindowBox {
            HStack(alignment: .top, spacing: 26) {
                SpeedSlider(words: words)
                GlideSlider(words: words)
            }
            .padding(.horizontal, 13)
            .padding(.top, 12)
            .padding(.bottom, 10)
            if let own = words.ownTuning {
                WindowHair()
                HStack {
                    Text(own).font(.window13).foregroundStyle(theme.softText)
                    Spacer()
                    PushButton(title: words.backToPlainTitle, icon: "arrow.uturn.backward", height: 26) { model.make(model.words.backToPlain()) }
                }
                .padding(.horizontal, 13)
                .frame(height: 40)
            }
        }
    }

    /// What pressing it does. All its jobs have a page of their own.
    @ViewBuilder
    private var press: some View {
        if let number = model.part?.buttons.first?.number {
            let jobs = model.buttonWords.rows(number).filter(\.byGlyo)
            let isPressed = model.justPressed == number, isLit = model.isLit(!jobs.isEmpty, button: number)
            Button { model.show(.button(number)) } label: {
                HStack(spacing: 9) {
                        Text("Press the wheel").font(.window13).foregroundStyle(isPressed ? theme.onAction : theme.text)
                        Spacer(minLength: 8)
                        if !jobs.isEmpty || isLit, !isPressed { WindowDot(byGlyo: isLit) }
                        Text(jobs.isEmpty ? "Middle click" : jobs.count > 1 ? "\(jobs.count) jobs" : jobs[0].way == .press ? jobs[0].what : "\(jobs[0].how): \(jobs[0].what)")
                            .font(.system(size: 13, weight: jobs.isEmpty ? .regular : .medium)).foregroundStyle(isPressed ? theme.onAction : isLit ? theme.mark : jobs.isEmpty ? theme.softText : theme.text).lineLimit(1)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(isPressed ? theme.onAction : theme.softText)
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
            }
            .buttonStyle(Pressable(isPressed ? .picked : .tile, radius: 11))
            .accessibilityElement(children: .combine)
            if let note = model.mouseNote(.button(number), button: "pressing the wheel") { KeptNote(note: note, isShort: true) }
        }
    }

    private var door: some View {
        Button { model.show(.wheelMore) } label: {
                HStack(spacing: 11) {
                    Image(systemName: "text.alignleft").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text)
                        .frame(width: 34, height: 34).background(Circle().fill(theme.tile))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("More about the wheel").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.text)
                        Text("How it clicks and spins, videos, direction, special keys").font(.window12).foregroundStyle(theme.softText)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.softText)
                }
                .padding(.horizontal, 12)
                .frame(height: 56)
        }
        .buttonStyle(Pressable(.tile, radius: 11))
        .accessibilityElement(children: .combine)
    }
}

/// How fast the page moves.
struct SpeedSlider: View {
    @Environment(WindowModel.self) private var model
    let words: WheelWords
    var isBare = false
    var body: some View {
        WindowSlider(title: "Speed", value: "\(words.speedPercent)%", low: "Slower", high: "Faster", position: Double(words.speedPercent) / 100, isBare: isBare,
                     change: { model.drag(model.words.settingSpeed(value($0, ScrollTuning.speedRange)), of: .speed) }, ended: { model.endDrag(isStep: $0) })
    }
}

/// How far it glides, and whether it does.
struct GlideSlider: View {
    @Environment(WindowModel.self) private var model
    let words: WheelWords
    var low = "Short", high = "Long"
    var isBare = false
    var body: some View {
        WindowSlider(title: "Glide", value: words.glides ? "\(words.glidePercent)%" : "Off", low: low, high: high, position: Double(words.glidePercent) / 100, isBare: isBare,
                     isOn: words.glides, toggle: { model.make(model.words.switchingGlide(on: $0)) },
                     change: { model.drag(model.words.settingGlide(value($0, ScrollTuning.glideRange)), of: .glide) }, ended: { model.endDrag(isStep: $0) })
    }
}

private func value(_ position: Double, _ range: ClosedRange<Double>) -> Double {
    // Whole percents, so the number beside it is the real value.
    range.lowerBound + (position * 100).rounded() / 100 * (range.upperBound - range.lowerBound)
}

/// Four ways to scroll, shown by their shape.
private struct FeelPicker: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.windowIsCalm) private var calm
    @Environment(WindowModel.self) private var model
    let words: WheelWords

    var body: some View {
        let now = words.settings.scrolling.preset
        HStack(spacing: 8) {
            ForEach(ScrollPreset.allCases, id: \.self) { preset in
                let isOn = preset == now
                Button { model.make(model.words.choosing(feel: preset)) } label: {
                    VStack(spacing: 8) {
                        FeelCurve(kind: preset, ink: isOn ? theme.onAction : theme.softText, area: isOn ? theme.onActionArea : theme.softText.opacity(0.16)).padding(.horizontal, 9).padding(.top, 11)
                        Text(preset.displayName).font(.system(size: 12.5, weight: isOn ? .semibold : .regular))
                            .foregroundStyle(isOn ? theme.onAction : theme.text).padding(.bottom, 9)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 90)
                    .overlay(alignment: .topTrailing) { if isOn { Tick().padding(8) } }
                }
                .buttonStyle(Pressable(isOn ? .picked : .tile, radius: 11))
                .accessibilityLabel(preset.displayName)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

/// While this mouse scrolls in jumps, one note stands where the feel would be.
struct JumpsNote: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let words: WheelWords
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Not on this mouse right now").font(.window13Bold).foregroundStyle(theme.text)
                Text(words.jumpsNote).font(.window12).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            PushButton(title: "Make It Smooth", isMain: true) { model.make(model.words.makingItSmooth()) }
        }
        .padding(12)
        .background(windowShape(11).fill(theme.tile))
    }
}

/// Your own last turn of the wheel, drawn.
private struct FlickBox: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.windowIsCalm) private var calm
    @Environment(WindowModel.self) private var model
    let words: WheelWords

    private static let points = 120

    var body: some View {
        let curve = words.glides ? model.flick.curve(points: Self.points) : nil
        WindowBox {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Scroll here to feel it").font(.window13Bold).foregroundStyle(theme.text)
                    Text(line(curve)).font(.window12).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    PushButton(title: "Try on a page", height: 28) { model.show(.tryPage) }
                }
                .frame(width: 142, alignment: .leading)
                ZStack {
                    if let curve {
                        FlickCurve(heights: AnimatableHeights(curve.heights), split: curve.split ?? 0, line: theme.curve, width: theme.curveWidth, area: theme.curveArea, soft: theme.softText)
                            .animation(calm ? nil : .smooth(duration: 0.3), value: curve)
                            .transition(.opacity)
                    } else {
                        Rectangle().fill(theme.hair).frame(height: 1).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 16)
                    }
                }
                .accessibilityHidden(true)
            }
            .padding(12)
            .frame(height: 104)
        }
    }

    private func line(_ curve: LastFlick.Curve?) -> String {
        if model.out != nil { return model.out == .paused ? "Resume to see your flick" : "Glyo isn’t working on this mouse now" }
        if !words.glides { return "This feel doesn’t glide" }
        return curve == nil ? "Flick the wheel to see it glide." : "This is your last flick"
    }
}

/// Many numbers that move together, for a curve that changes into the next one.
struct AnimatableHeights: VectorArithmetic {
    var values: [Double]
    init(_ values: [Double]) { self.values = values }
    static var zero: AnimatableHeights { AnimatableHeights([]) }
    private static func each(_ a: AnimatableHeights, _ b: AnimatableHeights, _ f: (Double, Double) -> Double) -> AnimatableHeights {
        let n = max(a.values.count, b.values.count)
        return AnimatableHeights((0..<n).map { f($0 < a.values.count ? a.values[$0] : 0, $0 < b.values.count ? b.values[$0] : 0) })
    }
    static func + (a: AnimatableHeights, b: AnimatableHeights) -> AnimatableHeights { each(a, b, +) }
    static func - (a: AnimatableHeights, b: AnimatableHeights) -> AnimatableHeights { each(a, b, -) }
    mutating func scale(by k: Double) { for i in values.indices { values[i] *= k } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}

private struct FlickCurve: View, Animatable {
    // SwiftUI moves these on a thread of its own, so they don't belong to the main one.
    nonisolated var heights: AnimatableHeights
    nonisolated var split: Double
    let line: Color, width: Double, area: [Color], soft: Color

    nonisolated var animatableData: AnimatablePair<AnimatableHeights, Double> {
        get { AnimatablePair(heights, split) }
        set { heights = newValue.first; split = newValue.second }
    }

    var body: some View {
        Canvas { context, size in
            let floor = size.height - 16, values = heights.values
            guard values.count > 1 else { return }
            var path = Path()
            for (i, v) in values.enumerated() {
                let p = CGPoint(x: size.width * Double(i) / Double(values.count - 1), y: floor - (floor - 6) * min(max(v, 0), 1) * 0.96)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            var under = path
            under.addLine(to: CGPoint(x: size.width, y: floor))
            under.addLine(to: CGPoint(x: 0, y: floor))
            under.closeSubpath()
            context.fill(under, with: .linearGradient(Gradient(colors: area), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(path, with: .color(line), style: StrokeStyle(lineWidth: width, lineJoin: .round))
            let x = size.width * split
            var mark = Path()
            mark.move(to: CGPoint(x: x, y: 2))
            mark.addLine(to: CGPoint(x: x, y: size.height - 4))
            context.stroke(mark, with: .color(soft.opacity(0.4)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            func label(_ text: String, _ x: Double) {
                context.draw(Text(text).font(.system(size: 11)).foregroundStyle(soft), at: CGPoint(x: x, y: size.height - 6))
            }
            if x > 48 { label("Turning", x / 2) }
            if size.width - x > 72 { label("Gliding", x + 36) }
        }
    }
}
