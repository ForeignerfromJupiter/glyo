import GlyoModel
import SwiftUI
import WindowLogic

/// Say it in your own words, and the answer is the control itself.
struct SearchPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    @FocusState private var typing: Bool

    var body: some View {
        @Bindable var model = model
        let isEmpty = model.asked.allSatisfy(\.isWhitespace)
        VStack(alignment: .leading, spacing: 12) {
            field($model.asked)
            if !isEmpty, model.findings.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Nothing for “\(model.asked)”").font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                    Text("Try what you notice, like “too fast”.").font(.window13).foregroundStyle(theme.softText)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            } else if !isEmpty {
                heading(model.findings.contains(where: model.changesHere) ? "Change it right here" : "Here it is")
                ForEach(model.findings) { Answer(finding: $0) }
                NotHere(places: model.findings.compactMap { if case let .word(word) = $0.control, model.missing($0) == nil { word.place } else { nil } }, isMixed: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                heading(isEmpty ? "For example" : "You can also type")
                ChipFlow { ForEach(Finding.ideas, id: \.self) { idea in PushButton(title: idea) { model.asked = idea } } }
            }
            .padding(.top, 2)
        }
        .onAppear { typing = true }
        .onChange(of: model.findings.map(\.id)) { _, found in
            guard !isEmpty else { return }
            AccessibilityNotification.Announcement(found.isEmpty ? "Nothing found" : "\(found.count) found. First: \(found[0])").post()
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.softText).accessibilityAddTraits(.isHeader)
    }

    private func field(_ text: Binding<String>) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).foregroundStyle(theme.softText).accessibilityHidden(true)
            TextField("Search", text: text, prompt: Text("What would you like to change?").foregroundStyle(theme.softText))
                .accessibilityLabel("Search for something to change")
                .textFieldStyle(.plain).font(.system(size: 16)).foregroundStyle(theme.text).focused($typing)
                .onSubmit { model.findings.first.flatMap(model.way(to:))?.go() }
            if !text.wrappedValue.isEmpty {
                Button { model.asked = ""; typing = true } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(theme.softText) }
                    .buttonStyle(.bare)
                    .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(windowShape(10).fill(theme.tile))
        .overlay { if typing { windowShape(10).strokeBorder(theme.focus, lineWidth: 1.5) } }
        .onTapGesture { typing = true }
    }
}

/// One answer: its name, the way to its page, and the control if it has one.
private struct Answer: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let finding: Finding

    var body: some View {
        let missing = model.missing(finding)
        WindowBox {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(finding.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1).accessibilityAddTraits(.isHeader)
                    if missing == nil, case let .word(word) = finding.control, word.place != .everyApp {
                        Text(word.place == .thisMouse ? "Only this mouse" : "Every mouse").font(.window12).foregroundStyle(theme.softText)
                            .help(word.place == .thisMouse ? "Only this mouse, in every app" : "Every mouse, in every app")
                    }
                    Spacer(minLength: 8)
                    if let way = model.way(to: finding) {
                        Button(action: way.go) {
                            HStack(spacing: 4) {
                                Text(way.title).font(.window13Bold)
                                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                            }
                            .foregroundStyle(theme.text)
                            .fixedSize()
                        }
                        .buttonStyle(.bare)
                        .accessibilityLabel("\(finding.title): \(way.title)")
                    }
                }
                .frame(height: 20)
                if let missing { said(missing) } else {
                    control
                    // Changed here, it wouldn't change this mouse.
                    if let note = model.note(for: finding) { KeptNote(note: note, isShort: true).padding(.top, 6) }
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func said(_ text: String) -> some View { Text(text).font(.window13).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder
    private var control: some View {
        let words = model.words
        switch finding.control {
        case .speed: SpeedSlider(words: words, isBare: true).padding(.top, 2)
        case .glide: GlideSlider(words: words, low: "Stops at once", high: "Glides far", isBare: words.glides).padding(.top, 2)
        case let .word(word): if let sentence = model.sentence(with: word) { SentenceView(sentence: sentence) }
        case nil: said(finding.detail)
        }
    }
}

/// Buttons beside each other, in as many rows as it takes.
private struct ChipFlow: Layout {
    private let gap = 8.0

    private func places(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], height: CGFloat) {
        var x = 0.0, y = 0.0, row = 0.0, points: [CGPoint] = []
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += row + gap; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + gap
            row = max(row, size.height)
        }
        return (points, y + row)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? WindowSize.columnWidth
        return CGSize(width: width, height: places(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, places(bounds.width, subviews).points) { view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
    }
}

// MARK: Where an answer leads

extension WindowModel {
    struct Way { let title: String, go: () -> Void }

    /// The sentence a word stands in. Nil: this mouse hasn't got it.
    func sentence(with word: WindowWord) -> Sentence? {
        let all: [Sentence] = switch word.page {
        case .wheel: words.groups.flatMap(\.sentences)
        case .thumbWheel: [thumbWords.inAVideo, thumbWords.whichWay]
        case .pointer: [pointerWords.reports].compactMap { $0 }
        case .ring, .looks: []
        }
        return all.first { $0.holds(word) }
    }

    /// The button an answer about buttons opens: the last one you pressed, or the first beside the wheel.
    private var someButton: (part: MousePart, number: Int)? {
        let all = (geometry?.parts ?? []).filter { ![.thumbWheel, .pointer].contains($0.kind) }.flatMap { part in part.buttons.compactMap { b in b.number.map { (part: part, number: $0) } } }
        return all.first { $0.number == pickedButton } ?? all.first { ![.wheel, .behindWheel].contains($0.part.kind) } ?? all.first
    }

    /// The part that lights up for it.
    func part(of finding: Finding) -> MousePart.Kind? {
        let kind: MousePart.Kind? = switch finding.goal {
        case let .part(kind): kind
        case .wheelMore, .tryPage, .tryCanvas, .tryCompare: .wheel
        case .looks: .pointer
        case .button, .moves, .scroll, .partner, .jobs: someButton?.part.kind
        case .turnThumb, .restThumb: .thumbWheel
        case .ring: ringWords.openerPart?.kind
        default: nil
        }
        return kind.flatMap { geometry?.part($0)?.kind }
    }

    /// Its control is right there, and can be changed in the place that's picked.
    func changesHere(_ finding: Finding) -> Bool {
        guard missing(finding) == nil else { return false }
        return switch finding.control {
        case .speed, .glide: true
        case let .word(word): scope.canChange(word.place)
        case nil: false
        }
    }

    func note(for finding: Finding) -> Scope.Note? {
        switch finding.control {
        case .speed, .glide: mouseNote(.scrolling)
        case let .word(word) where word.place == .everyApp: word.page == .wheel ? mouseNote(.scrolling) : word.page == .ring ? mouseNote(.ring) : nil
        default: nil
        }
    }

    /// Why it isn't there right now. Nil: it is.
    func missing(_ finding: Finding) -> String? {
        let name = mouseName
        let hasIt = switch finding.need {
        case .thumbWheel: geometry?.part(.thumbWheel) != nil
        case .freeSpin: words.wheel != nil
        case .clickStrength: words.clickStrength != nil
        case .fineSteps: words.stepsPerClick != nil
        case .sensor: pointerWords.dpi != nil
        case .reports: pointerWords.reports != nil
        case nil: true
        }
        if !hasIt, finding.need == .thumbWheel { return "The \(name) has no thumb wheel." }
        if !hasIt { return device?.isOnline == false ? "The \(name) is off or asleep, so this isn’t here right now." : "The \(name) doesn’t have this, or doesn’t let Glyo change it." }
        switch finding.control {
        case .speed where !words.isSmooth, .glide where !words.isSmooth: return words.jumpsNote
        case .word(.videoSlide) where sentence(with: .videoSlide) == nil: return "It only matters while the wheel changes the volume over a video."
        case let .word(word) where sentence(with: word) == nil: return words.jumpsNote
        default: break
        }
        switch finding.goal {
        case .button, .moves, .scroll, .partner, .jobs: return someButton == nil ? "Glyo doesn’t know a button of this mouse yet. Set up its buttons first." : nil
        case .restThumb: return geometry?.part(.thumbWheel)?.buttons.first?.number == nil ? "The \(name) doesn’t feel your thumb there." : nil
        case .whichMice: return canPickMouse ? nil : "There’s only one mouse connected, so everything is for it."
        case .placeMenu, .place where finding.numbers != [70]: return store.settings.profiles.isEmpty ? "Nothing is different in any app yet." : nil
        case .putBack: return puttingBack?.change == nil ? puttingBack?.reason : nil
        case .setUp: return device?.isOnline == false ? "Turn the mouse on first." : nil
        case .permissions: return out == .permission ? nil : "Accessibility and Input Monitoring. Glyo has both."
        default: return nil
        }
    }

    /// Nil: there's nothing to open.
    func way(to finding: Finding) -> Way? {
        if missing(finding) != nil {
            // Scrolling in jumps has its way out on the page of the wheel.
            guard finding.need == nil, finding.control != nil else { return nil }
            return finding.control == .word(.videoSlide) ? Way(title: "More about the wheel") { self.open(.wheelMore, of: .wheel) } : Way(title: "Wheel") { self.open(.part, of: .wheel) }
        }
        func way(_ title: String, _ page: Page, _ kind: MousePart.Kind) -> Way { Way(title: title) { self.open(page, of: kind) } }
        func job(_ page: (Int) -> Page) -> Way? { someButton.map { way(PartSummary.title(of: $0.part), page($0.number), $0.part.kind) } }
        func trying(_ kind: TryKind) -> Way { Way(title: "Try it") { self.open(.tryPage, of: .wheel); self.tryOut(kind) } }
        switch finding.goal {
        case let .part(kind): return geometry?.part(kind).map { way(kind == .wheel ? "Wheel" : PartSummary.title(of: $0), .part, kind) }
        case .wheelMore: return way("More about the wheel", .wheelMore, .wheel)
        case .looks: return way("How it looks", .looks, .pointer)
        case .tryPage: return trying(.page)
        case .tryCanvas: return trying(.canvas)
        case .tryCompare: return trying(.compare)
        case .button: return job { self.page(ofButton: $0) }
        case .moves: return job { .moves($0) }
        case .scroll: return job { .scroll($0) }
        case .partner: return job { .partner($0) }
        case let .jobs(group): return job { .pick(.press($0), group) }
        case .ring: return Way(title: "Ring", go: showRing)
        case .turnThumb: return way("Thumb wheel", .turnThumb, .thumbWheel)
        case .restThumb: return geometry?.part(.thumbWheel)?.buttons.first?.number.map { way("Thumb wheel", .scroll($0), .thumbWheel) }
        case .addPlace: return Way(title: "Add one") { self.toggle(.addPlace) }
        case .whichMice: return Way(title: "Pick one") {
            if !self.scope.isEvery, self.scope.kind != .device { self.pick(.every) }
            self.toggle(.whichMice)
        }
        case .place, .placeMenu:
            if !scope.isEvery { return Way(title: "Show") { if finding.goal == .placeMenu { self.toggle(.placeMenu) } else { self.goHome() } } }
            // Picked: then what you can do with it stands at the bottom.
            return places.first.map { place in Way(title: "Pick \(place.name)") { self.pick(.profile(place.id)) } } ?? Way(title: "Pick an app") { self.toggle(.addPlace) }
        case .mouse: return Way(title: "Show") { self.toggle(.mouse) }
        case .setUp: return Way(title: "Start", go: startSetup)
        case .putBack: return Way(title: "Put it back…") { self.toggle(.putBack) }
        case .check: return Way(title: "Check this mouse", go: showCheck)
        case .numbers: return Way(title: "Show") { self.standAlone(.numbers) }
        case .record: return Way(title: "Show") { self.standAlone(.record) }
        case .glyo: return Way(title: "Show") { self.toggle(.glyo) }
        case .awayMice: return Way(title: "Show") { self.toggle(.awayMice) }
        case .licenses: return Way(title: "Show") { self.toggle(.licenses) }
        case .feature: return Way(title: "Open") { self.app.giveFeedback(.feature) }
        case .problem: return Way(title: "Open") { self.app.giveFeedback(.problem) }
        case .permissions: return Way(title: "Show", go: goHome)
        }
    }
}
