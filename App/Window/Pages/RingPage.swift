import AppKit
import GlyoModel
import SwiftUI
import UniformTypeIdentifiers
import WindowLogic

/// The ring: which button opens it, what's on it, and how big it is.
struct RingPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        let words = model.ringWords
        PageColumn(title: "The ring", detail: words.detail, gap: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if let uses = words.uses { SentenceView(sentence: uses) }
                SentenceView(sentence: words.opens)
                if let more = words.alsoOpens { SentenceView(sentence: more) }
                if let more = words.otherWays { Text(more).font(.window13).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true) }
            }
            if let note = model.mouseNote(.ring) { KeptNote(note: note, isShort: true) }
            RingPicture()
            HStack(spacing: 8) {
                PushButton(title: "Add an App…", icon: "plus", action: addApp)
                PushButton(title: "Try It") { model.closeList(); model.app.tryRing(model.seen.ring) }
                    .help("The ring opens around the pointer")
                opens(.howItWorks, "How It Works")
                opens(.reset, "Reset…")
            }
            .frame(maxWidth: .infinity)
            if let note = model.ringNote { NoteBox(text: note).transition(.opacity) }
            VStack(alignment: .leading, spacing: 0) {
                SentenceView(sentence: words.shape)
                SentenceView(sentence: words.start)
            }
        }
    }

    private func opens(_ popup: WindowModel.Popup, _ title: String) -> some View {
        PushButton(title: title) { model.toggle(popup) }
            .anchorPreference(key: PopupFrameKey.self, value: .bounds) { model.popup == popup ? $0 : nil }
    }

    private func addApp() {
        model.closeList()
        if let path = AppList.choose(button: "Add") { model.addToRing(path) }
    }
}

/// The bubbles that one bubble holds.
struct RingGroupPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let slot: Int
    @State private var name = ""

    var body: some View {
        let words = model.ringWords
        // Taken off the ring from somewhere else: nothing is left to show here.
        if let group = words.slot(.init(slot))?.group {
            PageColumn(back: (model.backTitle, model.back), title: group.name, detail: "Rest on it in the ring and these fan out.") {
                HStack(spacing: 10) {
                    Text("Its name").font(.window13Bold).foregroundStyle(theme.text)
                    WindowField(prompt: "A short name", label: "Name of this group", text: $name) { model.endDrag() }.frame(width: 220)
                }
                WindowBox {
                    ForEach(group.slots.indices, id: \.self) { i in
                        if i > 0 { WindowHair(inset: 52) }
                        row(group.slots[i], at: .init(slot, inside: i))
                    }
                }
                if let size = words.groupSize { SentenceView(sentence: size) }
            }
            .onAppear { name = group.name }
            .onChange(of: name) { _, new in model.drag(model.ringWords.naming(new, at: slot), of: .groupName(slot)) }
            // Undo, or a change in another place. An emptied field stays empty while you type.
            .onChange(of: group.name) { _, new in
                if !name.trimmingCharacters(in: .whitespaces).isEmpty, name.trimmingCharacters(in: .whitespaces) != new { name = new }
            }
            .onDisappear { model.endDrag() }
        } else {
            PageColumn(back: (model.backTitle, model.back), title: "No group any more", detail: "This bubble holds no others now.") {}
        }
    }

    private func row(_ action: GlyoAction?, at place: RingWords.Place) -> some View {
        Button { model.endDrag(); model.show(.ringJobs(place, nil)) } label: {
            HStack(spacing: 12) {
                BubbleIcon(slot: action.map(RingSlot.action), ink: action == nil ? theme.softText : theme.text, size: 30)
                    .background(Circle().fill(action == nil ? .clear : theme.tile))
                    .overlay { if action == nil { Circle().strokeBorder(theme.bubbleGap, style: StrokeStyle(lineWidth: 1, dash: [3, 3])) } }
                Text(action.map(RingWords.name) ?? "Empty").font(.system(size: 14, weight: .medium)).foregroundStyle(action == nil ? theme.softText : theme.text).lineLimit(1)
                Spacer(minLength: 8)
                Text(action == nil ? "Pick a job" : "Change").font(.window13).foregroundStyle(theme.softText)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.softText)
            }
            .padding(.horizontal, 11)
            .frame(height: 43)
        }
        .buttonStyle(Pressable(.boxRow, radius: 0))
        .accessibilityElement(children: .combine)
    }
}

/// Which app a bubble opens.
struct RingAppsPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let place: RingWords.Place

    private var found: [JobCatalog.App] {
        let text = model.search.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? AppList.shared.apps : AppList.shared.apps.filter { $0.name.localizedCaseInsensitiveContains(text) }
    }

    var body: some View {
        @Bindable var model = model
        let found = found, now = model.ringWords.slot(place)
        PageColumn(back: (model.backTitle, model.back), title: "Open an app") {
            WindowBox {
                VStack(alignment: .leading, spacing: 7) {
                    WindowField(icon: "magnifyingglass", prompt: "Search apps", text: $model.search) { if let first = found.first { choose(first.path) } }
                    if AppList.shared.apps.isEmpty {
                        note("Looking for your apps…")
                    } else if found.isEmpty {
                        note("No app called “\(model.search)”. If it’s in another folder, use Other…")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 2) { ForEach(found, id: \.path) { app in row(app, isNow: now == .action(.openApp(path: app.path))) } }.padding(4)
                        }
                        .frame(height: min(Double(found.count) * 36 + 8, 372))
                        .padding(-4)
                    }
                    WindowHair()
                    Button { if let path = AppList.choose(button: "Choose") { choose(path) } } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "ellipsis").font(.system(size: 12.5)).foregroundStyle(theme.softText).frame(width: 24)
                            Text("Other…").font(.window13).foregroundStyle(theme.text)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 30)
                    }
                    .buttonStyle(Pressable(.row))
                    .accessibilityLabel("Choose another app")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .task { await AppList.shared.load() }
    }

    private func note(_ text: String) -> some View { Text(text).font(.window13).foregroundStyle(theme.softText).frame(maxWidth: .infinity, minHeight: 90) }

    private func row(_ app: JobCatalog.App, isNow: Bool) -> some View {
        Button { choose(app.path) } label: {
            HStack(spacing: 10) {
                AppIcon(path: app.path, size: 24)
                Text(app.name).font(.system(size: 13, weight: isNow ? .semibold : .regular)).foregroundStyle(isNow ? theme.onAction : theme.text).lineLimit(1)
                Spacer(minLength: 4)
                if isNow { Tick() }
            }
            .padding(.horizontal, 8)
            .frame(height: 34)
        }
        .buttonStyle(Pressable(isNow ? .picked : .row))
        .accessibilityAddTraits(isNow ? .isSelected : [])
    }

    private func choose(_ path: String) { model.choose(.action(.openApp(path: path)), at: place) }
}

/// What a bubble does: the same list as for a button.
struct RingJobsPage: View {
    @Environment(WindowModel.self) private var model
    let place: RingWords.Place
    let group: JobGroup?

    var body: some View {
        let now = model.ringWords.slot(place)
        if let group {
            PageColumn(back: (model.backTitle, model.back), title: group.title.replacingOccurrences(of: "…", with: "")) { JobGroupList(group: group, now: now?.action, choose: choose) }
        } else {
            PageColumn(back: (model.backTitle, model.back), title: "This bubble…", gap: 10) {
                JobList(now: now?.action, without: now == nil ? nil : "Leave this place empty", withoutSymbol: "circle.dashed", offersRing: false,
                        openGroup: { model.show(.ringJobs(place, $0)) }, choose: choose)
            }
        }
    }

    private func choose(_ action: GlyoAction?) { model.choose(action.map(RingSlot.action), at: place) }
}

/// A bubble that holds something else each time.
struct RingFillsPage: View {
    @Environment(WindowModel.self) private var model
    let slot: Int
    var body: some View {
        PageColumn(back: (model.backTitle, model.back), title: "This bubble fills itself", detail: "It fans out with what’s there at that moment.") {
            ChoiceBox(options: model.ringWords.fillOptions(at: slot)) { i in if let i { model.choose(.smart(SmartGroup.allCases[i]), at: .init(slot)) } }
        }
    }
}

extension AppList {
    /// An app from anywhere on this Mac. Nil: changed your mind.
    static func choose(button: String) -> String? {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = button
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}
