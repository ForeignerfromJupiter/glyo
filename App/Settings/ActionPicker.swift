import AppKit
import GlideModel
import SwiftUI

/// Chooses an action (PRD F4). `nil` means "what the button normally does" (or nothing, for gestures).
struct ActionPicker: View {
    let title: String
    @Binding var action: GlideAction?
    var noneTitle = "Normal"

    enum Editor: Identifiable {
        case shortcut, app, url, appleShortcut, appleScript, shell
        var id: Self { self }
    }

    var body: some View {
        EditorRow(title) {
            ActionMenu(action: $action, noneTitle: noneTitle) {
                Text(action?.title ?? noneTitle)
            }
            .frame(maxWidth: 220)
            .accessibilityLabel("\(title): \(action?.title ?? noneTitle)")
        }
    }
}

/// The menu of every action, with any label. Used by `ActionPicker` and the gesture cross.
struct ActionMenu<MenuLabel: View>: View {
    @Binding var action: GlideAction?
    var noneTitle = "Normal"
    @ViewBuilder var label: () -> MenuLabel

    @State private var editor: ActionPicker.Editor?
    @State private var pickingMenu = false

    var body: some View {
        Group {
            Menu {
                Button(noneTitle) { action = nil }
                Divider()
                Button("Keyboard shortcut…") { editor = .shortcut }
                Button("App menu command…") { pickingMenu = true }
                Button("Action ring") { action = .actionRing }
                ForEach(SystemAction.Group.allCases, id: \.self) { group in
                    Menu(group.rawValue) {
                        ForEach(SystemAction.allCases.filter { $0.group == group }, id: \.self) { item in
                            Button { action = .system(item) } label: {
                                Text(item.title)
                                Text(item.detail)
                            }
                        }
                    }
                }
                Menu("Media") {
                    ForEach(MediaKey.allCases, id: \.self) { item in
                        Button(item.title) { action = .media(item) }
                    }
                }
                Menu("Mouse") {
                    ForEach(MouseAction.allCases, id: \.self) { item in
                        Button(item.title) { action = .mouse(item) }
                    }
                }
                Menu("Logitech") {
                    ForEach(LogitechAction.allCases, id: \.self) { item in
                        Button(item.title) { action = .logitech(item) }
                    }
                }
                Divider()
                Button("Open app…") { chooseApp() }
                Button("Open URL…") { editor = .url }
                Button("Run Apple Shortcut…") { editor = .appleShortcut }
                Button("Run AppleScript…") { editor = .appleScript }
                Button("Run shell command…") { editor = .shell }
            } label: {
                label()
            }
        }
        .sheet(item: $editor) { editor in
            ActionEditor(kind: editor, action: $action)
        }
        .background(EmptyView().sheet(isPresented: $pickingMenu) {
            MenuCommandPicker(action: $action)
        })
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            action = .openApp(path: url.path)
        }
    }
}

private struct ActionEditor: View {
    let kind: ActionPicker.Editor
    @Binding var action: GlideAction?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var shortcut: KeyShortcut?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(heading).font(.headline)
            switch kind {
            case .shortcut:
                ShortcutRecorder(shortcut: $shortcut)
            case .appleScript, .shell:
                TextEditor(text: $text)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 120)
                    .border(.quaternary)
            default:
                TextField(placeholder, text: $text)
                    .textFieldStyle(.roundedBorder)
            }
            Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(kind == .shortcut ? shortcut == nil : text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear(perform: load)
    }

    private var heading: String {
        switch kind {
        case .shortcut: "Keyboard shortcut"
        case .app: "Open app"
        case .url: "Open URL"
        case .appleShortcut: "Run Apple Shortcut"
        case .appleScript: "Run AppleScript"
        case .shell: "Run shell command"
        }
    }

    private var placeholder: String {
        switch kind {
        case .url: "https://example.com"
        case .appleShortcut: "Shortcut name, exactly as in the Shortcuts app"
        default: ""
        }
    }

    private var note: String {
        switch kind {
        case .shortcut: "Click the box, then press the keys. Glide sends them as if you typed them."
        case .appleScript: "Runs in its own process. macOS may ask you to allow Glide to control other apps."
        case .shell: "Runs with /bin/zsh in your user account. Output is discarded."
        case .appleShortcut: "Runs the shortcut with the built-in shortcuts command."
        default: ""
        }
    }

    private func load() {
        switch action {
        case let .keyboardShortcut(s): shortcut = s
        case let .openURL(u) where kind == .url: text = u
        case let .appleShortcut(n) where kind == .appleShortcut: text = n
        case let .appleScript(src) where kind == .appleScript: text = src
        case let .shellCommand(c) where kind == .shell: text = c
        default: break
        }
    }

    private func save() {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .shortcut: if let shortcut { action = .keyboardShortcut(shortcut) }
        case .url: action = .openURL(value)
        case .appleShortcut: action = .appleShortcut(name: value)
        case .appleScript: action = .appleScript(source: text)
        case .shell: action = .shellCommand(text)
        case .app: break
        }
    }
}

/// Captures the next key press (with modifiers) while armed.
struct ShortcutRecorder: View {
    @Binding var shortcut: KeyShortcut?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(recording ? "Press keys…" : (shortcut?.displayString ?? "Click to record"))
                .frame(maxWidth: .infinity, minHeight: 28)
        }
        .accessibilityHint("Click, then press the keyboard shortcut")
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let label = event.charactersIgnoringModifiers?.uppercased().trimmingCharacters(in: .whitespaces) ?? ""
            shortcut = KeyShortcut(
                keyCode: event.keyCode,
                modifiers: UInt64(CGEventFlags(modifiers).rawValue),
                keyLabel: label.isEmpty ? Self.name(for: event.keyCode) : label
            )
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    static func name(for keyCode: UInt16) -> String {
        switch keyCode {
        case 0x24: "↩"
        case 0x30: "⇥"
        case 0x31: "Space"
        case 0x33: "⌫"
        case 0x35: "⎋"
        case 0x7B: "←"
        case 0x7C: "→"
        case 0x7D: "↓"
        case 0x7E: "↑"
        default: "Key \(keyCode)"
        }
    }
}

extension CGEventFlags {
    init(_ flags: NSEvent.ModifierFlags) {
        var result: CGEventFlags = []
        if flags.contains(.command) { result.insert(.maskCommand) }
        if flags.contains(.option) { result.insert(.maskAlternate) }
        if flags.contains(.control) { result.insert(.maskControl) }
        if flags.contains(.shift) { result.insert(.maskShift) }
        self = result
    }
}
