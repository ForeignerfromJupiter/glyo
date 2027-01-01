import AppKit
import GlyoModel
import SwiftUI
import UniformTypeIdentifiers
import WindowLogic

/// Everything a button can do. One click and it works.
struct JobPicker: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let place: JobPlace

    var body: some View {
        let words = model.buttonWords, now = words.action(at: place)
        PageColumn(back: (model.backTitle, model.back), title: words.question(place), gap: 10) {
            JobList(now: now, without: words.withoutTitle(place), openGroup: { model.show(.pick(place, $0)) }, choose: { model.choose($0, at: place) })
        }
    }
}

/// The list itself, for a button and for a bubble of the ring.
struct JobList: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let now: GlyoAction?
    /// "Back to normal (Forward)". Nil: there's nothing to take away.
    let without: String?
    var withoutSymbol = "arrow.uturn.backward"
    /// The ring can't open itself.
    var offersRing = true
    let openGroup: (JobGroup) -> Void
    let choose: (GlyoAction?) -> Void

    var body: some View {
        @Bindable var model = model
        WindowBox {
            VStack(alignment: .leading, spacing: 7) {
                WindowField(icon: "magnifyingglass", prompt: "Search apps and actions", text: $model.search) { if let first = found.first { choose(first) } }
                if model.search.trimmingCharacters(in: .whitespaces).isEmpty { all } else { results }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .task { await AppList.shared.load() }
    }

    private var found: [GlyoAction] {
        JobCatalog.find(model.search, apps: AppList.shared.apps, wheelSwitch: model.hasWheelSwitch, sensorSteps: model.hasSensorSteps)
            .filter { offersRing || $0 != .actionRing }
    }

    @ViewBuilder
    private var results: some View {
        let found = found
        if found.isEmpty {
            Text("Nothing for “\(model.search)”. Try what it does, like “copy” or “volume”.").font(.window13).foregroundStyle(theme.softText)
                .frame(maxWidth: .infinity, minHeight: 90)
        } else {
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(found, id: \.self) { action in
                        Button { choose(action) } label: { FoundRow(action: action, isNow: action == now) }.buttonStyle(Pressable(action == now ? .picked : .row))
                    }
                }
                .padding(4)
            }
            .frame(height: min(CGFloat(found.count) * 41, 410) + 8)
            .padding(-4)
        }
    }

    @ViewBuilder
    private var all: some View {
        smallTitle("Open an app")
        HStack(spacing: 0) {
            ForEach(AppList.shared.close, id: \.path) { app in
                let isNow = now == .openApp(path: app.path)
                Button { choose(.openApp(path: app.path)) } label: {
                    VStack(spacing: 4) {
                        AppIcon(path: app.path, size: 34)
                        Text(app.name).font(.system(size: 12, weight: isNow ? .semibold : .regular)).foregroundStyle(isNow ? theme.onAction : theme.text).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .overlay(alignment: .topTrailing) { if isNow { Tick().padding(6) } }
                }
                .buttonStyle(Pressable(isNow ? .picked : .row))
                .accessibilityLabel("Open \(app.name)")
                .accessibilityAddTraits(isNow ? .isSelected : [])
            }
            Button(action: chooseApp) {
                VStack(spacing: 4) {
                    Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.softText)
                        .frame(width: 30, height: 30).background(windowShape(8).fill(theme.tile)).padding(2)
                    Text("Other…").font(.window12).foregroundStyle(theme.text)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 56)
            }
            .buttonStyle(Pressable(.row))
            .accessibilityLabel("Open another app")
        }
        smallTitle("Used most")
        JobTiles(actions: JobCatalog.mostUsed.filter { offersRing || $0 != .actionRing }, now: now, choose: choose)
        WindowHair().padding(.top, 2)
        VStack(spacing: 0) {
            ForEach(JobGroup.allCases, id: \.self) { group in
                Button { openGroup(group) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: group.symbol).font(.system(size: 12.5)).foregroundStyle(theme.softText).frame(width: 18)
                        Text(group.title).font(.window13).foregroundStyle(theme.text)
                        Spacer()
                        if let now, holds(group, now) { WindowDot(byGlyo: true); Text(JobCatalog.title(now)).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.mark).lineLimit(1) }
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.softText)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 25)
                }
                .buttonStyle(Pressable(.row))
            }
        }
        if let without {
            WindowHair()
            Button { choose(nil) } label: {
                HStack(spacing: 10) {
                    Image(systemName: withoutSymbol).font(.system(size: 12.5)).foregroundStyle(theme.softText).frame(width: 18)
                    Text(without).font(.window13).foregroundStyle(theme.text)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .frame(height: 25)
            }
            .buttonStyle(Pressable(.row))
        }
    }

    private func smallTitle(_ text: String) -> some View { Text(text).font(.window12).foregroundStyle(theme.softText).accessibilityAddTraits(.isHeader) }

    /// What it does now is behind this door, not on this page.
    private func holds(_ group: JobGroup, _ action: GlyoAction) -> Bool {
        if JobCatalog.mostUsed.contains(action) { return false }
        switch action {
        case .keyboardShortcut: return group == .keys
        case .menuCommand: return group == .menu
        case .openURL, .appleShortcut, .appleScript, .shellCommand: return group == .more
        default: return JobCatalog.sections(group, wheelSwitch: true, sensorSteps: true).contains { $0.actions.contains(action) }
        }
    }

    private func chooseApp() { if let path = AppList.choose(button: "Choose") { choose(.openApp(path: path)) } }
}

/// Two columns of jobs. The one in use is filled.
struct JobTiles: View {
    @Environment(\.windowTheme) private var theme
    let actions: [GlyoAction]
    let now: GlyoAction?
    var columns = 2
    var height = 32.0
    let choose: (GlyoAction?) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 5) {
            ForEach(actions, id: \.self) { action in
                let isNow = action == now
                Button { choose(action) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: action.symbol).font(.system(size: 12)).foregroundStyle(isNow ? theme.onAction : theme.softText).frame(width: 18)
                        Text(JobCatalog.title(action)).font(.system(size: 13, weight: isNow ? .semibold : .regular)).foregroundStyle(isNow ? theme.onAction : theme.text).lineLimit(1)
                        Spacer(minLength: 2)
                        if isNow { Tick() }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: height)
                }
                .buttonStyle(Pressable(isNow ? .picked : .quiet))
                .help(detail(action))
                .accessibilityLabel(JobCatalog.title(action))
                .accessibilityAddTraits(isNow ? .isSelected : [])
            }
        }
    }

    private func detail(_ action: GlyoAction) -> String { if case let .system(a) = action { a.detail } else { "" } }
}

private struct FoundRow: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let action: GlyoAction
    let isNow: Bool

    var body: some View {
        HStack(spacing: 10) {
            if case let .openApp(path) = action {
                AppIcon(path: path, size: 24).frame(width: 26)
            } else {
                Image(systemName: action.symbol).font(.system(size: 13)).foregroundStyle(isNow ? theme.onAction : theme.softText).frame(width: 26)
            }
            VStack(alignment: .leading, spacing: 0) {
                Found(text: JobCatalog.title(action), letters: isNow ? "" : model.search).foregroundStyle(isNow ? theme.onAction : theme.text)
                if case let .system(a) = action { Text(a.detail).font(.system(size: 11.5)).foregroundStyle(isNow ? theme.onActionSoft : theme.softText) }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if isNow { Tick() }
        }
        .padding(.horizontal, 8)
        .frame(height: 38)
        .accessibilityElement(children: .combine)
    }
}

/// A line that was found, with the letters you typed marked.
private struct Found: View {
    @Environment(\.windowTheme) private var theme
    let text: String, letters: String

    var body: some View {
        let typed = letters.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty, let r = text.range(of: typed, options: [.caseInsensitive, .diacriticInsensitive]) {
            HStack(spacing: 0) {
                Text(text[..<r.lowerBound])
                Text(text[r]).foregroundStyle(theme.onAction).background(RoundedRectangle(cornerRadius: 3).fill(theme.action))
                    .overlay(alignment: .bottom) { if theme.strong { Rectangle().fill(theme.text).frame(height: 1.5) } }
                Text(text[r.upperBound...])
            }
            .font(.window13Bold)
        } else {
            Text(text).font(.window13Bold)
        }
    }
}

/// A field that looks like the rest of the window.
struct WindowField: View {
    @Environment(\.windowTheme) private var theme
    var icon: String?
    let prompt: String
    /// What it's for, where the prompt is only an example.
    var label: String?
    @Binding var text: String
    var isTall = false
    var onReturn: () -> Void = {}
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.softText).accessibilityHidden(true) }
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(theme.softText), axis: isTall ? .vertical : .horizontal)
                .textFieldStyle(.plain).font(.window13).foregroundStyle(theme.text).focused($focused).onSubmit(onReturn)
                .lineLimit(isTall ? 7 : 1, reservesSpace: isTall)
                .accessibilityLabel(label ?? prompt)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, isTall ? 8 : 0)
        .frame(minHeight: 28)
        .background(windowShape(8).fill(theme.tile))
        .overlay { if focused { windowShape(8).strokeBorder(theme.focus, lineWidth: 1.5) } }
        .onTapGesture { focused = true }
    }
}

/// The apps on this Mac, read once and only when a list needs them.
@MainActor
@Observable
final class AppList {
    static let shared = AppList()
    private(set) var apps: [JobCatalog.App] = []
    /// Your browser and the first apps in the Dock.
    let close: [JobCatalog.App] = RingApps.suggested(limit: 4).map { .init(name: ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: ""), path: $0) }

    func load() async {
        guard apps.isEmpty else { return }
        apps = await Task.detached(priority: .userInitiated) { Self.read() }.value
    }

    private nonisolated static func read() -> [JobCatalog.App] {
        var found: [String: JobCatalog.App] = [:]
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        for folder in folders {
            for file in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where file.hasSuffix(".app") && !file.hasPrefix(".") {
                let name = String(file.dropLast(4))
                if found[name] == nil { found[name] = .init(name: name, path: folder + "/" + file) }
            }
        }
        return found.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

extension WindowModel {
    /// What the way back is called: the page it goes to.
    var backTitle: String {
        guard let to = parent(of: page) else { return "" }
        switch to {
        case .part: return part?.name ?? ""
        case .ring: return "The ring"
        case let .ringGroup(i): return ringWords.slot(.init(i)).map(RingWords.name) ?? "The ring"
        case .ringJobs: return "This bubble…"
        case .ringApps, .ringFills, .tryPage, .search, .numbers, .record, .shapes: return ""
        case .check: return "Check this mouse"
        case .setup: return "Press each button once"
        case .wheelMore: return "More about the wheel"
        case .looks: return "How it looks"
        case let .button(n): return open == .wheel ? "Press the wheel" : buttonWords.title(n)
        case let .pick(place, _): return buttonWords.question(place)
        case .moves: return "Press and move"
        case .scroll: return "Press and scroll"
        case .partner: return "With another button"
        case .turnThumb: return "Turn the thumb wheel"
        }
    }
}
