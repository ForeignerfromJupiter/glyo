import AppKit
import GlyoModel
import SwiftUI
import WindowLogic

/// One group of jobs, for a button.
struct JobGroupPage: View {
    @Environment(WindowModel.self) private var model
    let place: JobPlace
    let group: JobGroup

    var body: some View {
        PageColumn(back: (model.backTitle, model.back), title: group.title.replacingOccurrences(of: "…", with: "")) {
            JobGroupList(group: group, now: model.buttonWords.action(at: place)) { model.choose($0, at: place) }
        }
    }
}

/// What's in a group, for a button and for a bubble of the ring.
struct JobGroupList: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let group: JobGroup
    let now: GlyoAction?
    let choose: (GlyoAction?) -> Void

    var body: some View {
        switch group {
        case .keys: RecordKeys(now: now, choose: choose)
        case .menu: PickMenuCommand(now: now, choose: choose)
        case .more: TypedJob(now: now, choose: choose)
        case .windows, .sound, .mouse:
            WindowBox {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(JobCatalog.sections(group, wheelSwitch: model.hasWheelSwitch, sensorSteps: model.hasSensorSteps), id: \.title) { section in
                        if let title = section.title { Text(title).font(.window12).foregroundStyle(theme.softText).accessibilityAddTraits(.isHeader) }
                        // The long group is a little tighter, so all of it is there without scrolling.
                        JobTiles(actions: section.actions, now: now, columns: section.title == "Editing" ? 3 : 2, height: group == .windows ? 27 : 32, choose: choose)
                            .padding(.bottom, 3)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
        }
    }
}

/// Click the box, press the keys.
private struct RecordKeys: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let now: GlyoAction?
    let choose: (GlyoAction?) -> Void
    @State private var keys: KeyShortcut?
    @State private var monitor: Any?
    private var isRecording: Bool { monitor != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { isRecording ? stop() : start() } label: {
                VStack(spacing: 5) {
                    Text(isRecording ? "Press the keys now" : keys?.displayString ?? "Click here, then press the keys")
                        .font(.system(size: keys == nil || isRecording ? 15 : 26, weight: .semibold)).foregroundStyle(isRecording || keys != nil ? theme.mark : theme.text)
                    if keys != nil, !isRecording { Text("Click to press other keys").font(.window12).foregroundStyle(theme.softText) }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 96)
                // While it listens the keyboard is here.
                .overlay { if isRecording { windowShape(11).strokeBorder(theme.focus, lineWidth: 1.5) } }
            }
            .buttonStyle(Pressable(isRecording ? .glyosWord : .tile, radius: 11))
            .accessibilityHint("Then press the keys of the shortcut")
            Text("Glyo presses these keys for you, in the app that’s in front.").font(.window13).foregroundStyle(theme.softText)
            PushButton(title: "Use These Keys", isMain: true) { if let keys { choose(.keyboardShortcut(keys)) } }.disabled(keys == nil || isRecording)
        }
        .onAppear { if case let .keyboardShortcut(k)? = now { keys = k } }
        .onDisappear(perform: stop)
    }

    private func start() {
        model.isRecordingKeys = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let label = event.charactersIgnoringModifiers?.uppercased().trimmingCharacters(in: .whitespaces) ?? ""
            let isPlain = label.unicodeScalars.first.map { $0.value > 32 && $0.value < 0xF700 && $0.value != 127 } ?? false
            keys = KeyShortcut(keyCode: event.keyCode, modifiers: UInt64(CGEventFlags(flags).rawValue), keyLabel: isPlain ? label : ShortcutRecorder.name(for: event.keyCode))
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        model.isRecordingKeys = false
    }
}

/// Any item from the menus of an app that's open, read from the app itself.
private struct PickMenuCommand: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let now: GlyoAction?
    let choose: (GlyoAction?) -> Void
    @State private var apps: [NSRunningApplication] = []
    @State private var app: NSRunningApplication?
    @State private var inAnyApp = false
    @State private var items: [MenuNode]?

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(apps, id: \.processIdentifier) { one in Button(one.localizedName ?? "App") { app = one } }
                } label: {
                    HStack(spacing: 7) {
                        if let path = app?.bundleURL?.path { AppIcon(path: path, size: 18) }
                        Text(app?.localizedName ?? "Choose an app").font(.window13Bold).foregroundStyle(theme.text).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .bold)).foregroundStyle(theme.softText)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(windowShape(8).fill(theme.tile))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .fixedSize()
                WindowField(icon: "magnifyingglass", prompt: "Search its menus", text: $model.search)
            }
            HStack(spacing: 9) {
                WindowSwitch(title: "Use it in whichever app is in front", isOn: inAnyApp) { inAnyApp = $0 }
                Text("Use it in whichever app is in front, for what most apps have, like Save").font(.window13).foregroundStyle(theme.text)
            }
            WindowBox { list.frame(height: 372) }
        }
        .task { loadApps() }
        .task(id: app?.processIdentifier) { await read() }
    }

    @ViewBuilder
    private var list: some View {
        if app == nil {
            note("Choose an app first. It has to be open.")
        } else if let items {
            let query = model.search.trimmingCharacters(in: .whitespaces)
            let shown = query.isEmpty ? items : items.filter { $0.path.joined(separator: " ").localizedCaseInsensitiveContains(query) }
            if items.isEmpty {
                VStack(spacing: 10) {
                    note("Glyo can’t read this app’s menus. Bring the app to the front once, then try again.")
                    PushButton(title: "Try Again") { Task { await read() } }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shown.isEmpty {
                note("No menu has “\(query)”.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(shown) { item in
                            Button { use(item) } label: { row(item) }.buttonStyle(Pressable(isNow(item) ? .picked : .row, radius: 7))
                        }
                    }
                    .padding(8)
                }
            }
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel("Reading the menus")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.window13).foregroundStyle(theme.softText).multilineTextAlignment(.center).frame(maxWidth: 340).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func isNow(_ item: MenuNode) -> Bool {
        if case let .menuCommand(c)? = now { c.path == item.path && (c.app == nil || c.app == app?.bundleIdentifier) } else { false }
    }

    private func row(_ item: MenuNode) -> some View {
        let isNow = isNow(item)
        return HStack(spacing: 8) {
            Text(item.title).font(.system(size: 13, weight: isNow ? .semibold : .regular)).foregroundStyle(isNow ? theme.onAction : theme.text)
            Text(item.path.dropLast().joined(separator: ", ")).font(.window12).foregroundStyle(isNow ? theme.onActionSoft : theme.softText)
            Spacer(minLength: 4)
            if let keys = item.shortcut { Text(keys).font(.window12).foregroundStyle(isNow ? theme.onActionSoft : theme.softText) }
            if isNow { Tick() }
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 27)
        .accessibilityElement(children: .combine)
    }

    private func use(_ item: MenuNode) {
        choose(.menuCommand(MenuCommand(app: inAnyApp ? nil : app?.bundleIdentifier, appName: inAnyApp ? nil : app?.localizedName, path: item.path)))
    }

    private func loadApps() {
        apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
        guard case let .menuCommand(c)? = now else { return }
        inAnyApp = c.app == nil
        app = apps.first { $0.bundleIdentifier == c.app }
    }

    private func read() async {
        guard let pid = app?.processIdentifier else { items = nil; return }
        items = nil
        // A big app's menus take a moment.
        let read = await Task.detached(priority: .userInitiated) { MenuNode.read(pid: pid).flatMap(\.leaves) }.value
        if app?.processIdentifier == pid { items = read }
    }
}

private extension MenuNode {
    /// Everything that can be clicked, without the menus round it.
    var leaves: [MenuNode] { childrenOrNil?.flatMap(\.leaves) ?? [self] }
}

/// Jobs you write yourself.
private struct TypedJob: View {
    private enum Kind: String, CaseIterable { case site = "Website", shortcut = "Shortcut", script = "AppleScript", command = "Command" }
    @Environment(\.windowTheme) private var theme
    let now: GlyoAction?
    let choose: (GlyoAction?) -> Void
    @State private var kind = Kind.site
    @State private var texts: [Kind: String] = [:]

    private var text: String { (texts[kind] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PillChoice(choices: Kind.allCases.map(\.rawValue), picked: Kind.allCases.firstIndex(of: kind)) { kind = Kind.allCases[$0] }
            WindowField(prompt: prompt, label: label, text: Binding(get: { texts[kind] ?? "" }, set: { texts[kind] = $0 }), isTall: kind == .script || kind == .command) { use() }
            Text(note).font(.window13).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
            PushButton(title: "Use It", isMain: true, action: use).disabled(action == nil)
        }
        .onAppear {
            switch now {
            case let .openURL(t): (kind, texts[.site]) = (.site, t)
            case let .appleShortcut(t): (kind, texts[.shortcut]) = (.shortcut, t)
            case let .appleScript(t): (kind, texts[.script]) = (.script, t)
            case let .shellCommand(t): (kind, texts[.command]) = (.command, t)
            default: break
            }
        }
    }

    private var prompt: String {
        switch kind {
        case .site: "example.com"
        case .shortcut: "The name of the shortcut"
        case .script: "The script"
        case .command: "The command"
        }
    }

    private var label: String {
        switch kind {
        case .site: "Web address"
        case .shortcut: "Name of the shortcut"
        case .script: "AppleScript"
        case .command: "Command"
        }
    }

    private var note: String {
        switch kind {
        case .site: "Opens in your browser."
        case .shortcut: "Its name, exactly as it is in the Shortcuts app."
        case .script: "Runs by itself, so a slow script never holds up your mouse."
        case .command: "Runs with zsh. You won’t see what it prints. Only use commands you trust."
        }
    }

    private var action: GlyoAction? {
        guard !text.isEmpty else { return nil }
        switch kind {
        case .site:
            let full = text.contains(":") ? text : "https://" + text
            return URL(string: full) == nil ? nil : .openURL(full)
        case .shortcut: return .appleShortcut(name: text)
        case .script: return .appleScript(source: text)
        case .command: return .shellCommand(text)
        }
    }

    private func use() { if let action { choose(action) } }
}

/// Two or more choices beside each other, one of them filled.
struct PillChoice: View {
    @Environment(\.windowTheme) private var theme
    let choices: [String]
    let picked: Int?
    let choose: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(choices.enumerated()), id: \.offset) { i, title in
                let isPicked = i == picked
                Button { choose(i) } label: {
                    HStack(spacing: 6) {
                        if isPicked { Tick() }
                        Text(title).font(.system(size: 13, weight: isPicked ? .semibold : .medium)).foregroundStyle(isPicked ? theme.onAction : theme.text)
                    }
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                }
                .buttonStyle(Pressable(isPicked ? .picked : .row, radius: 7))
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .padding(2)
        .background(windowShape(9).fill(theme.tile))
    }
}
