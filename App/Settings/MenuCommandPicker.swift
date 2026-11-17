import AppKit
import ApplicationServices
import GlideModel
import SwiftUI

/// Picks any app's menu item as an action (M6). The app's real menus are read live through Accessibility,
/// so whatever the app offers (Figma's Group Selection, Xcode's Run) can go on a button or the ring.
struct MenuCommandPicker: View {
    @Binding var action: GlideAction?
    @Environment(\.dismiss) private var dismiss

    @State private var apps: [NSRunningApplication] = []
    @State private var appID: String?
    @State private var anyApp = false
    @State private var tree: [MenuNode] = []
    @State private var search = ""
    @State private var picked: [String]?
    @State private var loading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("App menu command").font(.title3.weight(.semibold))
            Text("Pick any item from an app's menus. Glide presses it for you, so there's no shortcut to remember.")
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Picker("App", selection: $appID) {
                    ForEach(apps, id: \.bundleIdentifier) { app in
                        Label {
                            Text(app.localizedName ?? "App")
                        } icon: {
                            if let icon = app.icon { Image(nsImage: icon) }
                        }
                        .tag(app.bundleIdentifier)
                    }
                }
                .frame(maxWidth: 280)
                TextField("Search menus", text: $search)
                    .textFieldStyle(.roundedBorder)
            }
            Toggle("Use it in whichever app is in front (for shared commands like File → Save)", isOn: $anyApp)
                .toggleStyle(SoftSwitch())

            List(selection: Binding(get: { picked.map { $0.joined(separator: "\u{1F}") } }, set: { picked = $0?.split(separator: "\u{1F}").map(String.init) })) {
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if filtered.isEmpty {
                    Text(tree.isEmpty ? "This app's menus can't be read. It may need to be in front once." : "No menu item matches “\(search)”.")
                        .foregroundStyle(.secondary)
                } else {
                    OutlineGroup(filtered, children: \.childrenOrNil) { node in
                        HStack {
                            Text(node.title)
                            Spacer()
                            if let key = node.shortcut { Text(key).font(.callout.monospaced()).foregroundStyle(.secondary) }
                        }
                        .foregroundStyle(node.enabled ? .primary : .secondary)
                        .tag(node.childrenOrNil == nil ? node.path.joined(separator: "\u{1F}") : "")
                    }
                }
            }
            .frame(minHeight: 320)

            HStack {
                if let picked { Text(picked.joined(separator: " → ")).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Use This Command") {
                    guard let picked, !picked.isEmpty else { return }
                    let app = apps.first { $0.bundleIdentifier == appID }
                    action = .menuCommand(MenuCommand(app: anyApp ? nil : appID, appName: anyApp ? nil : app?.localizedName, path: picked))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(picked?.isEmpty ?? true)
            }
        }
        .padding(20)
        .frame(width: 640, height: 600)
        .onAppear(perform: loadApps)
        .onChange(of: appID) { _, _ in loadTree() }
    }

    /// Search keeps a branch when any item inside it matches.
    private var filtered: [MenuNode] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return tree }
        return tree.compactMap { $0.filtered(q) }
    }

    private func loadApps() {
        let me = Bundle.main.bundleIdentifier
        apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != me }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
        if case let .menuCommand(c)? = action {
            appID = c.app ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            anyApp = c.app == nil
            picked = c.path
        } else {
            appID = apps.first { $0.bundleIdentifier == "com.figma.Desktop" }?.bundleIdentifier ?? apps.first?.bundleIdentifier
        }
    }

    private func loadTree() {
        guard let app = apps.first(where: { $0.bundleIdentifier == appID }) else { tree = []; return }
        loading = true
        let pid = app.processIdentifier
        // Reading a big app's menus takes a moment; do it off the main thread.
        DispatchQueue.global(qos: .userInitiated).async {
            let nodes = MenuNode.read(pid: pid)
            DispatchQueue.main.async {
                tree = nodes
                loading = false
            }
        }
    }
}

/// One item in an app's menus, read through Accessibility.
struct MenuNode: Identifiable, Sendable {
    let path: [String]
    let shortcut: String?
    let enabled: Bool
    let children: [MenuNode]

    var id: String { path.joined(separator: "\u{1F}") }
    var title: String { path.last ?? "" }
    var childrenOrNil: [MenuNode]? { children.isEmpty ? nil : children }

    func filtered(_ query: String) -> MenuNode? {
        if title.localizedCaseInsensitiveContains(query) { return self }
        let kept = children.compactMap { $0.filtered(query) }
        return kept.isEmpty ? nil : MenuNode(path: path, shortcut: shortcut, enabled: enabled, children: kept)
    }

    static func read(pid: pid_t) -> [MenuNode] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.0)
        guard let bar = value(app, kAXMenuBarAttribute) else { return [] }
        // Skip the Apple menu: it's the same in every app.
        return children(bar as! AXUIElement).dropFirst().compactMap { node($0, path: [], depth: 0) }
    }

    private static func node(_ element: AXUIElement, path: [String], depth: Int) -> MenuNode? {
        guard let title = value(element, kAXTitleAttribute) as? String, !title.isEmpty else { return nil }
        let p = path + [title]
        var kids: [MenuNode] = []
        if depth < 3, let menu = children(element).first {
            kids = children(menu).compactMap { node($0, path: p, depth: depth + 1) }
        }
        let enabled = (value(element, kAXEnabledAttribute) as? Bool) ?? true
        var key: String?
        if let char = value(element, kAXMenuItemCmdCharAttribute) as? String, !char.isEmpty {
            let mods = (value(element, kAXMenuItemCmdModifiersAttribute) as? Int) ?? 0
            // Accessibility's modifier bits: 1 shift, 2 option, 4 control, 8 no command.
            key = (mods & 4 != 0 ? "⌃" : "") + (mods & 2 != 0 ? "⌥" : "") + (mods & 1 != 0 ? "⇧" : "") + (mods & 8 == 0 ? "⌘" : "") + char
        }
        return MenuNode(path: p, shortcut: key, enabled: enabled, children: kids)
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        (value(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &v) == .success ? v : nil
    }
}
