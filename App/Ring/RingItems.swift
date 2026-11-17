import AppKit
import GlideModel
import SwiftUI

/// One bubble on the live ring. Built from the saved ring when it opens, so smart groups (what's under the
/// pointer, the clipboard, windows) can add bubbles that only exist right now.
struct RingItem: Identifiable {
    enum Icon {
        case symbol(String)
        /// Short text, for keyboard shortcuts ("⌘C").
        case text(String)
        case image(NSImage)
    }

    enum Kind {
        case action(GlideAction)
        /// Opens another ring, with Back in the middle.
        case group(title: String, items: [RingItem?])
        /// Something only the live ring can do (paste a clipboard entry, tile a window).
        case run(@MainActor () -> Void)
        /// A smart group, filled when it's opened (so nothing slow happens just to show the ring).
        case smart(SmartGroup)
    }

    let id = UUID()
    var title: String
    var subtitle: String?
    var icon: Icon
    var tint: RingTint
    var kind: Kind

    var isGroup: Bool {
        switch kind {
        case .group, .smart: true
        default: false
        }
    }

    /// An app on the ring: letting go on it opens the app, resting on it fans out its windows.
    var appPath: String? {
        if case let .action(.openApp(path)) = kind { path } else { nil }
    }

    /// Resting on it (or moving on past it) opens a fan of more bubbles.
    var opensFan: Bool { isGroup || appPath != nil }
}

/// Bubble colours by kind of action, so the ring reads at a glance.
enum RingTint {
    case system, media, shortcut, app, web, script, window, clipboard, context, device, more, empty

    var colors: [Color] {
        switch self {
        case .system: [Color(red: 0.36, green: 0.62, blue: 1.0), Color(red: 0.16, green: 0.38, blue: 0.95)]
        case .media: [Color(red: 1.0, green: 0.42, blue: 0.55), Color(red: 0.88, green: 0.18, blue: 0.40)]
        case .shortcut: [Color(white: 0.42), Color(white: 0.22)]
        case .app: [Color(white: 0.96), Color(white: 0.86)]
        case .web: [Color(red: 0.30, green: 0.78, blue: 0.95), Color(red: 0.10, green: 0.55, blue: 0.85)]
        case .script: [Color(red: 1.0, green: 0.70, blue: 0.30), Color(red: 0.95, green: 0.48, blue: 0.10)]
        case .window: [Color(red: 0.30, green: 0.85, blue: 0.75), Color(red: 0.08, green: 0.62, blue: 0.56)]
        case .clipboard: [Color(red: 1.0, green: 0.84, blue: 0.30), Color(red: 0.93, green: 0.65, blue: 0.08)]
        case .context: [Color(red: 0.72, green: 0.52, blue: 1.0), Color(red: 0.50, green: 0.30, blue: 0.92)]
        case .device: [Color(red: 0.45, green: 0.85, blue: 0.45), Color(red: 0.20, green: 0.65, blue: 0.30)]
        case .more: [Color(red: 0.55, green: 0.55, blue: 0.70), Color(red: 0.35, green: 0.35, blue: 0.50)]
        case .empty: [Color.primary.opacity(0.06), Color.primary.opacity(0.03)]
        }
    }

    /// Glyph colour on the bubble.
    var glyph: Color { self == .app ? Color(white: 0.2) : .white }
}

extension RingItem {
    /// A bubble for a saved action.
    static func from(_ action: GlideAction) -> RingItem {
        RingItem(title: title(for: action), icon: icon(for: action), tint: tint(for: action), kind: .action(action))
    }

    /// Apps show their own name ("Brave Browser"), not "Open Brave Browser".
    static func title(for action: GlideAction) -> String {
        if case let .openApp(path) = action { return appName(path) }
        return action.title
    }

    static func appName(_ path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// Bubbles for a saved slot (an action or a "More" group).
    static func from(_ slot: RingSlot) -> RingItem {
        switch slot {
        case let .action(a):
            return from(a)
        case let .group(g):
            return RingItem(title: g.name, icon: .symbol("ellipsis"), tint: .more,
                            kind: .group(title: g.name, items: g.slots.map { $0.map(from) }))
        case let .smart(s):
            return RingItem(title: s.title, icon: .symbol(SmartRing.symbol(s)), tint: .context, kind: .smart(s))
        }
    }

    static func icon(for action: GlideAction) -> Icon {
        switch action {
        case let .keyboardShortcut(s): .text(s.displayString)
        case let .openApp(path): .image(NSWorkspace.shared.icon(forFile: path))
        default: .symbol(action.symbol)
        }
    }

    static func tint(for action: GlideAction) -> RingTint {
        switch action {
        case .keyboardShortcut: .shortcut
        case let .system(a):
            switch a.group {
            case .editing: .shortcut
            case .windows: .window
            case .desktop, .tools: .system
            }
        case .media: .media
        case .mouse: .system
        case .openApp: .app
        case .openURL: .web
        case .appleShortcut, .appleScript, .shellCommand: .script
        case .logitech: .device
        case .actionRing: .more
        case .menuCommand: .shortcut
        }
    }
}
