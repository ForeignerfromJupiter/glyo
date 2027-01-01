import DeviceKit
import SwiftUI
import WindowLogic

/// A mouse Glyo hasn't met: press each button once. The part to press is the one that's lit.
struct SetupPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        if let setup = model.setup, let flow = setup.flow {
            let rows = SetupWords.rows(flow)
            PageColumn(title: "Press each button once", detail: flow.freeLearn
                ? "Press every button except left and right, one at a time. Each one gets a line here."
                : setup.device.identification == .needsSetup ? "Glyo hasn’t met this mouse before. Do this once, and you can change what every button does."
                : "Glyo learns every button again. What you set up for them stays.") {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                                if i > 0 { WindowHair(inset: 44) }
                                line(row, setup)
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: min(Double(rows.count) * 45 - 1, 268))
                    .onChange(of: flow.current?.id) { _, id in if let id { withAnimation(.smooth(duration: 0.25)) { reader.scrollTo(id, anchor: .center) } } }
                }
                .background(theme.panel)
                .clipShape(windowShape(11))
                .overlay(windowShape(11).strokeBorder(theme.hair, lineWidth: 1))
                .onChange(of: flow.current?.id) { _, _ in if let now = rows.first(where: { $0.state == .now }) { AccessibilityNotification.Announcement("\(now.title). \(now.note)").post() } }
                trouble(setup, flow)
                HStack(spacing: 8) {
                    field("Its name", prompt: setup.device.name, Binding(get: { setup.name }, set: { setup.name = $0 }))
                    field("Its maker", prompt: "If you know it", Binding(get: { setup.brand }, set: { setup.brand = $0 }))
                }
                if let error = setup.saveError { NoteBox(text: error) }
            }
        }
    }

    private func field(_ title: String, prompt: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.window13Bold).foregroundStyle(theme.softText).accessibilityHidden(true)
            WindowField(prompt: prompt, label: title, text: text)
        }
    }

    private func line(_ row: SetupWords.Row, _ setup: SetupModel) -> some View {
        let isNow = row.state == .now
        return HStack(spacing: 14) {
            switch row.state {
            case .done: TickCircle()
            case .now: Circle().strokeBorder(theme.onAction, lineWidth: 1.75).overlay { Circle().fill(theme.onAction).padding(5) }.frame(width: 18, height: 18)
            case .skipped: Image(systemName: "minus").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.softText).frame(width: 18, height: 18).overlay(Circle().strokeBorder(theme.softText, lineWidth: 1.5))
            case .later: Circle().strokeBorder(theme.softText, lineWidth: 1.5).frame(width: 18, height: 18)
            }
            Text(row.title).accessibilityLabel("\(row.title), \(row.note)").font(.system(size: 14, weight: isNow ? .semibold : .regular)).foregroundStyle(isNow ? theme.onAction : row.state == .later ? theme.softText : theme.text)
            Spacer()
            // Pressed the wrong one, or it was skipped too soon.
            if row.id != "known", !row.id.hasPrefix("extra"), row.state == .skipped || (row.state == .done && row.note == "Got it"), setup.flow?.freeLearn == false {
                Button("Again") { setup.retry(row.id) }.buttonStyle(.bare).font(.window13Bold).foregroundStyle(theme.text).accessibilityLabel("\(row.title) again")
            }
            Text(row.note).font(.system(size: 13, weight: isNow ? .semibold : .regular)).foregroundStyle(isNow ? theme.onAction : theme.softText).accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(isNow ? theme.action : .clear)
        .id(row.id)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func trouble(_ setup: SetupModel, _ flow: SetupFlow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let bigger = setup.suggestion {
                NoteBox(text: "That was one button more than this shape has. \(bigger.name) fits better.")
                HStack(spacing: 8) {
                    PushButton(title: "Take That Shape", isMain: true) { setup.acceptSuggestion() }
                    PushButton(title: "Keep This One") { setup.dismissSuggestion() }
                }
            } else {
                Text(heard(setup) ?? "Not going well?").font(.window13Bold).foregroundStyle(theme.softText)
                // Two lines, because all three are too long for one.
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        if flow.current != nil { PushButton(title: "Nothing Happens When I Press It") { setup.skipCurrent() }.help("Some buttons work inside the mouse and never reach the Mac. This one is left out.") }
                        if setup.biggerShape != nil { PushButton(title: "It Has More Buttons") { setup.takeBiggerShape() } }
                    }
                    PushButton(title: "It Has Another Shape") { model.show(.shapes) }
                }
            }
        }
    }

    /// What just came in, when it wasn't the button that was asked for.
    private func heard(_ setup: SetupModel) -> String? { setup.received.flatMap { $0.good ? nil : $0.text } }
}

/// The shapes Glyo can draw, to pick the closest.
struct ShapesPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        if let setup = model.setup {
            PageColumn(back: ("Press each button once", model.back), title: "Which looks most like yours?", detail: "Pick the closest. What counts is where its buttons are.") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(setup.templates, id: \.id) { t in card(t.id, t.name, setup) { ShapePicture(template: t.id) } }
                    card(SetupModel.freeLearn, "None of these", setup) { Image(systemName: "questionmark").font(.system(size: 30, weight: .light)).foregroundStyle(theme.softText) }
                }
            }
        }
    }

    private func card(_ id: String, _ name: String, _ setup: SetupModel, @ViewBuilder picture: () -> some View) -> some View {
        let isOn = setup.chosen == id, isGuess = setup.guessed == id
        return Button { setup.choose(shape: id); model.show(.setup) } label: {
            VStack(spacing: 6) {
                // The words take their room from the picture, so all tiles stay as tall.
                picture().frame(height: isGuess ? 76 : 92)
                VStack(spacing: 1) {
                    Text(name).font(.system(size: 12.5, weight: isOn ? .semibold : .regular)).foregroundStyle(isOn ? theme.onAction : theme.text)
                    if isGuess { Text("Best guess").font(.system(size: 11.5)).foregroundStyle(isOn ? theme.onActionSoft : theme.softText).frame(height: 15) }
                }
                .lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) { if isOn { Tick().padding(8) } }
        }
        .buttonStyle(Pressable(isOn ? .picked : .tile, radius: 11))
        .accessibilityLabel(isGuess ? "\(name), best guess" : name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A mouse in lines: its outline and its buttons.
private struct ShapePicture: View {
    @Environment(\.windowTheme) private var theme
    let template: String

    var body: some View {
        Canvas { context, size in
            let layout = MouseLayout.make(template: template, controls: nil), box = layout.art.silhouette.boundingRect
            let scale = min(size.width / (box.width + 4), size.height / (box.height + 4))
            context.translateBy(x: (size.width - box.width * scale) / 2 - box.minX * scale, y: (size.height - box.height * scale) / 2 - box.minY * scale)
            context.scaleBy(x: scale, y: scale)
            context.fill(layout.art.silhouette, with: .color(theme.pictureBody))
            context.stroke(layout.art.silhouette, with: .color(theme.pictureLine), lineWidth: 1.4 / scale)
            for spot in layout.hotspots { context.stroke(spot.path, with: .color(theme.pictureLine), lineWidth: 0.9 / scale) }
        }
        .accessibilityHidden(true)
    }
}

extension WindowModel {
    /// Press its buttons one after the other, so Glyo knows them.
    func startSetup() {
        closeList()
        guard let device, let new = app.beginSetup(device.id) else { return }
        offered.insert(device.id)
        openSetup(new)
    }

    /// A new mouse shows it by itself, once. Not while Glyo couldn't hear the buttons anyway.
    func offerSetup() {
        guard let device, OpensByItself.Mouse(device) != nil, isHome, !hasList, out == nil,
              !offered.contains(device.id), !store.settings.setupDeclined.contains(device.id) else { return }
        startSetup()
    }

    func finishSetup() {
        guard let setup else { return }
        let id = setup.device.id, learned = setup.makeEntry()?.name
        setup.save()
        // Couldn't be saved: the page says so and nothing that was learned is lost.
        guard setup.saveError == nil else { return }
        goHome()
        // By the name it has in Glyo, which may be one you gave it earlier.
        if let name = store.deviceSettings(id).nickname ?? learned { say("\(name) is set up") }
    }
}
