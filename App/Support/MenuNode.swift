import ApplicationServices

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
