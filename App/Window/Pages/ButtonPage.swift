import GlyoModel
import SwiftUI
import WindowLogic

/// One button: every job it has, and the ways it could have one more.
struct ButtonPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let part: MousePart
    let number: Int

    var body: some View {
        let words = model.buttonWords, rows = words.rows(number), free = words.free(number)
        PageColumn(back: back, title: title(words), detail: detail, gap: part.kind == .behindWheel ? 12 : 14) {
            WindowBox {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    if i > 0 { WindowHair(inset: 62) }
                    JobButton(row: row, own: model.scope.owns(button: number, row.way), isPressed: row.way == .press && isPressed, isNew: row.place != nil && row.place == model.justChosen) { change(row) }
                    if row.action == .actionRing, i == rows.firstIndex(where: { $0.action == .actionRing }) { WindowHair(inset: 62); ToTheRing() }
                }
            }
            if let note = model.mouseNote(.button(number)) { KeptNote(note: note) } else if let note = model.scope.ownNote(button: number, parts: model.geometry?.parts ?? []) { OwnNote(note: note, thing: .button(number), name: words.title(number)) }
            if part.kind == .behindWheel, model.words.wheel != nil { HowItTurns() }
            if !free.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Give it one more job").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.softText).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                        ForEach(free, id: \.self) { way in OneMoreJob(way: way) { add(way) } }
                    }
                }
            }
            if part.kind == .behindWheel, model.words.wheel != nil {
                Text("If you give Press another job, the switch can go on any other button. It’s in the list under “Mouse clicks and wheel”.")
                    .font(.window12).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
            }
            if words.normalAgain(number) != nil {
                Button { model.make(model.buttonWords.normalAgain(number)) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.uturn.backward").font(.system(size: 11, weight: .semibold))
                        Text(words.normalTitle(number))
                    }
                    .font(.window13)
                    .foregroundStyle(theme.softText)
                }
                .buttonStyle(.bare)
            }
        }
    }

    private var back: (title: String, action: () -> Void)? {
        guard model.isDeeper else { return nil }
        return (title: part.name, action: { model.back() })
    }

    private var isPressed: Bool { model.justPressed == number || model.live.pressedButtons.contains(number) }

    private func title(_ words: ButtonWords) -> String { part.kind == .wheel ? "Press the wheel" : words.title(number) }

    private var detail: String? {
        if model.out != nil { return nil }
        if !model.scope.isEvery { return model.scope.kind == .app ? "What it does while \(model.scope.name) is in front." : "What it does \(model.scope.inPlace)." }
        // Until it has a job the mouse keeps this press to itself.
        if part.kind == .behindWheel { return "On its own it switches the wheel between clicking and spinning free." }
        return "Press it on your mouse and it lights up here. Move the pointer off this window to use it for real."
    }

    private func change(_ row: ButtonWords.Row) {
        switch row.way {
        case .move: model.show(.moves(number))
        case .scroll: model.show(.scroll(number))
        default: if let place = row.place { model.show(.pick(place, nil)) }
        }
    }

    private func add(_ way: ButtonJob.Way) {
        switch way {
        case .press: model.show(.pick(.press(number), nil))
        case .twice: model.show(.pick(.twice(number), nil))
        case .hold: model.show(.pick(.hold(number), nil))
        case .move: model.show(.moves(number))
        case .scroll: model.show(.scroll(number))
        case .together: model.show(.partner(number))
        }
    }
}

/// From a button that opens the ring, to what's in it.
private struct ToTheRing: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    var body: some View {
        Button(action: model.showRing) {
            HStack(spacing: 12) {
                JobPicture(summary: PartSummary([.init("", byGlyo: model.out == nil)], picture: .ring)).frame(width: 36)
                Text("Change what’s in the ring").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.softText)
            }
            .padding(.horizontal, 14)
            .frame(height: 54)
        }
        .buttonStyle(Pressable(.boxRow, radius: 0))
    }
}

/// On the page of the button behind the wheel: the wheel it switches.
private struct HowItTurns: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        let words = model.words
        VStack(alignment: .leading, spacing: 4) {
            GroupHeading(title: "How the wheel turns", place: .thisMouse)
            SentenceView(sentence: words.turningHere)
            if let note = words.switchedNote {
                HStack(spacing: 7) {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.softText).accessibilityHidden(true)
                    Text(note).font(.window13).foregroundStyle(theme.text)
                    Spacer(minLength: 4)
                    PushButton(title: "Put It Back", height: 26) { model.putWheelBack() }.disabled(!model.app.mayWriteToMouse())
                }
                .padding(.horizontal, 11)
                .frame(height: 40)
                .background(windowShape(9).fill(theme.tile))
            }
            if words.flickForce != nil, model.scope.canChange(.thisMouse) { WheelSliders(withStrength: false).padding(.top, 4) }
            if let problem = model.mouseProblem { NoteBox(text: problem).padding(.top, 8) }
            NotHere(places: [.thisMouse]).padding(.top, 6)
        }
        .task {
            // The mouse doesn't tell when its own button switched the wheel, so the page asks while it's open.
            while !Task.isCancelled {
                model.askTheWheel()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

/// A job: how you do it, what happens, and the way to change it.
struct JobButton: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let row: ButtonWords.Row
    /// A picture of its own, where the job is about a wheel.
    var symbol: String?
    /// With an app picked: this is different there.
    var own = false
    var isPressed = false
    var isNew = false
    let action: () -> Void

    var body: some View {
        let byGlyo = (model.scope.isEvery ? row.byGlyo : own) && model.out == nil
        Button(action: action) {
            HStack(spacing: 12) {
                JobPicture(summary: PartSummary([.init("", byGlyo: byGlyo)], picture: picture), size: 36, isTurned: isPressed)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(row.how).font(.window12).foregroundStyle(isPressed ? theme.onActionSoft : theme.softText)
                        if isPressed { Text("You just pressed it").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.onAction) }
                    }
                    HStack(spacing: 7) {
                        if byGlyo, !model.scope.isEvery { PlaceIcon(scope: model.scope, size: 15) }
                        Text(row.what).font(.system(size: 16, weight: .semibold)).foregroundStyle(isPressed ? theme.onAction : byGlyo ? theme.mark : theme.text).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text("Change").font(.window13).foregroundStyle(isPressed ? theme.onActionSoft : theme.softText)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(isPressed ? theme.onAction : theme.softText)
            }
            .padding(.horizontal, 14)
            .frame(height: 62)
            .background(theme.flash.opacity(isNew && !isPressed ? 1 : 0))
        }
        .buttonStyle(Pressable(isPressed ? .picked : .boxRow, radius: 0))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.how): \(row.what)")
        .accessibilityValue(model.meaning(byGlyo))
        .accessibilityHint("Change what it does")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, action)
    }

    private var picture: PartSummary.Picture {
        if let symbol { return .symbol(symbol) }
        if row.action == .actionRing { return .symbol("circle.circle") }
        switch row.way {
        case .move: return .symbol("hand.draw")
        case .scroll: return .symbol("arrow.up.and.down")
        default: return row.action.map { .action($0) } ?? .symbol(row.what == "Goes forward" ? "chevron.forward" : row.what == "Goes back" ? "chevron.backward"
            : row.what == "Switches clicks and free spin" ? "arrow.triangle.2.circlepath" : "hand.tap")
        }
    }
}

/// A way to use the button that has no job yet.
private struct OneMoreJob: View {
    @Environment(\.windowTheme) private var theme
    let way: ButtonJob.Way
    let action: () -> Void

    private var words: (icon: String, title: String, detail: String) {
        switch way {
        case .press: ("hand.tap", "Press", "A short press")
        case .twice: ("2.circle", "Press twice", "A quick double press")
        case .hold: ("hand.tap", "Hold", "Keep it pressed")
        case .move: ("arrow.up.and.down.and.arrow.left.and.right", "Press and move", "A job for each direction")
        case .scroll: ("arrow.up.and.down", "Press and scroll", "Zoom, volume, tabs")
        case .together: ("plus.square.on.square", "With another button", "Press both together")
        }
    }

    var body: some View { DashedJob(icon: words.icon, title: words.title, detail: words.detail, action: action) }
}

/// An empty place for a job: click it to fill it.
struct DashedJob: View {
    @Environment(\.windowTheme) private var theme
    let icon: String, title: String, detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.softText)
                    .frame(width: 34, height: 34).background(Circle().fill(theme.tile))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.window13Bold).foregroundStyle(theme.text)
                    Text(detail).font(.window12).foregroundStyle(theme.softText)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.text)
            }
            .padding(.horizontal, 11)
            .frame(height: 58)
            .overlay(windowShape(11).strokeBorder(theme.edge, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        }
        .buttonStyle(Pressable(.boxRow, radius: 11))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Gives it a job")
    }
}
