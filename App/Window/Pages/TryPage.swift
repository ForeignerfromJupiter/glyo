import SwiftUI
import WindowLogic

/// Something to scroll, and two feels to choose between without knowing which is which.
struct TryPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    private var detail: String {
        switch model.tryKind {
        case .page: "Turn the wheel, flick it and stop it. This is how every page moves."
        case .canvas: "In every direction, with the thumb wheel or a button that drags the page."
        case .compare: "Scroll the page, then switch between A and B. Keep the one you like."
        }
    }

    var body: some View {
        PageColumn(back: ("Wheel", model.back), title: "Try on a page", detail: detail) {
            Segments(titles: WindowModel.TryKind.allCases.map(\.rawValue), picked: WindowModel.TryKind.allCases.firstIndex(of: model.tryKind) ?? 0) { model.tryOut(WindowModel.TryKind.allCases[$0]) }
            if let out = model.outText { Text("\(out). You’d feel the plain mouse now.").font(.window13).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true) }
            Group {
                if model.tryKind == .canvas { TryCanvas() } else { TravelPage() }
            }
            .frame(height: model.outText == nil ? 318 : 280)
            .background(theme.panel)
            .clipShape(windowShape(11))
            .overlay(windowShape(11).strokeBorder(theme.hair, lineWidth: 1))
            if model.tryKind == .compare { compare }
        }
        // Compared in the other window now: this one doesn't show what isn't felt.
        .onChange(of: model.store.trial.place) { _, now in if now == .settings { model.tryOut(.page) } }
        // Paused halfway, and resumed: it starts over.
        .onChange(of: model.out) { if model.tryKind == .compare { model.tryOut(.compare) } }
    }

    @ViewBuilder
    private var compare: some View {
        if let result = model.trial?.result {
            HStack(spacing: 10) {
                TickCircle()
                Text(result).font(.window13Bold).foregroundStyle(theme.text).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                PushButton(title: "Compare Again") { model.tryOut(.compare) }
            }
        } else if let trial = model.trial {
            HStack(spacing: 12) {
                Text("Now feeling").font(.window13).foregroundStyle(theme.softText)
                Segments(titles: GlideTrial.Side.allCases.map(\.rawValue), picked: trial.side == .a ? 0 : 1) { model.feel($0 == 0 ? .a : .b) }.frame(width: 128)
                Spacer(minLength: 8)
                if !trial.canKeep { Text("Try B too, then keep one").font(.window12).foregroundStyle(theme.softText) }
                PushButton(title: "Keep \(trial.side.rawValue)", isMain: true, action: model.keepTrial).disabled(!trial.canKeep)
            }
        } else if let obstacle = model.trialObstacle {
            NoteBox(text: obstacle)
        }
    }
}

/// A few choices side by side, one of them picked.
struct Segments: View {
    @Environment(\.windowTheme) private var theme
    let titles: [String]
    let picked: Int
    let pick: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(titles.enumerated()), id: \.offset) { i, title in
                Button { pick(i) } label: {
                    Text(title).font(.system(size: 13, weight: i == picked ? .semibold : .medium)).foregroundStyle(i == picked ? theme.onAction : theme.text)
                        .frame(maxWidth: .infinity).frame(height: 28)
                }
                .buttonStyle(Pressable(i == picked ? .picked : .row, radius: 7))
                .accessibilityAddTraits(i == picked ? .isSelected : [])
            }
        }
        .padding(2)
        .background(windowShape(9).fill(theme.tile))
    }
}

/// Long enough to flick through a few times.
private struct TravelPage: View {
    @Environment(\.windowTheme) private var theme

    private static let days: [(String, [String])] = [
        ("Day one: the ferry", ["The morning boat is the quiet one. Sit on the left for the cliffs, and on the right for the sun.", "The crossing takes forty minutes. Coffee on board is good, the sandwiches are not."]),
        ("Day two: the lighthouse", ["The path starts behind the harbour office. It is steep for the first twenty minutes and flat after that. Take water, because the kiosk at the top only opens at weekends.", "From the lamp room you can see both islands. On a clear morning the fishing boats come in just below."]),
        ("Lunch", ["There are two places to eat. The one with the blue door is better, and smaller, so go before noon. They do one soup and one fish a day, and when it is gone they close."]),
        ("Day three: the long beach", ["Nobody is here before ten. The sand is firm near the water, so you can walk the whole bay in an hour and a half.", "Halfway there is an old boathouse with a bench on its dry side. It is the best place to sit when the wind turns."]),
        ("If it rains", ["The little museum has two rooms and a stove. One room is about knots, and it is much better than it sounds.", "The library lends books to visitors. Leave a coin in the jar and bring the book back before the last boat."]),
        ("Day four: the hill road", ["Rent a bicycle with more gears than you think you need. The road climbs in three steps, and each one has a view that makes up for it.", "At the top there is a stone wall and a tap. The water is cold all year."]),
        ("The market", ["Saturday only, in the square, from eight until the bread runs out. Bring a bag.", "The woman with the yellow awning sells pears that are ready today, and pears that are ready on Tuesday. She will ask which."]),
        ("Going home", ["The last boat leaves at six, and it does leave at six. Stand at the back and watch the lighthouse come on."]),
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                // Four weeks of it, so a hard flick has somewhere to go.
                ForEach(0..<(Self.days.count * 4), id: \.self) { i in
                    let day = Self.days[i % Self.days.count]
                    Text(day.0).font(.system(size: 17, weight: .bold)).foregroundStyle(theme.text).padding(.top, 8)
                    ForEach(day.1, id: \.self) { Text($0).font(.system(size: 14)).lineSpacing(4).foregroundStyle(theme.text).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
    }
}

/// A big map of numbered squares, to go in every direction.
private struct TryCanvas: View {
    @Environment(\.windowTheme) private var theme
    private static let columns = 24, rows = 40

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            // Only the rows you see are made.
            LazyVStack(spacing: 10) {
                ForEach(0..<Self.rows, id: \.self) { row in
                    HStack(spacing: 10) {
                        ForEach(0..<Self.columns, id: \.self) { column in
                            Text("\(letter(column))\(row + 1)").font(.system(size: 15, weight: .semibold)).foregroundStyle((row + column) % 5 == 0 ? theme.text : theme.softText)
                                .frame(width: 120, height: 84)
                                .background(windowShape(8).fill(theme.tile))
                                .overlay { if (row + column) % 5 == 0 { windowShape(8).strokeBorder(theme.softText, lineWidth: 1.5) } }
                        }
                    }
                }
            }
            .padding(10)
        }
        .accessibilityLabel("A big canvas to scroll in every direction")
    }

    private func letter(_ i: Int) -> String { String(UnicodeScalar(UInt8(65 + i))) }
}

extension WindowModel {
    enum TryKind: String, CaseIterable { case page = "Long page", canvas = "Big canvas", compare = "Compare A and B" }

    /// The page and the mouse you feel in this window: what's set for every app.
    var trialObstacle: String? { device.flatMap { GlideTrial.obstacle(store.settings, isSmooth: store.deviceSettings($0.id).smoothScrolling) } }

    func tryOut(_ kind: TryKind) {
        tryKind = kind
        trial = kind == .compare && trialObstacle == nil && out == nil ? GlideTrial() : nil
        store.tryGlide(trial?.feeling, in: .window)
    }

    func feel(_ side: GlideTrial.Side) {
        trial?.side = side
        store.tryGlide(trial?.feeling, in: .window)
    }

    func keepTrial() {
        guard let change = trial?.keep(in: store.settings) else { return }
        if !change.isNothing { make(change) }
        store.tryGlide(nil, in: .window)
    }

    /// What's only being tried is never left on.
    func endTrial() {
        trial = nil
        tryKind = .page
        store.tryGlide(nil, in: .window)
    }
}
