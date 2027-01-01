import AppKit
import GlyoModel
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
        case action(GlyoAction)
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

extension RingItem {
    /// A bubble for a saved action.
    static func from(_ action: GlyoAction) -> RingItem {
        RingItem(title: title(for: action), icon: icon(for: action), kind: .action(action))
    }

    /// Apps show their own name ("Brave Browser"), not "Open Brave Browser".
    static func title(for action: GlyoAction) -> String {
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
            return RingItem(title: g.name, icon: .symbol("ellipsis"),
                            kind: .group(title: g.name, items: g.slots.map { $0.map(from) }))
        case let .smart(s):
            return RingItem(title: s.title, icon: .symbol(SmartRing.symbol(s)), kind: .smart(s))
        }
    }

    static func icon(for action: GlyoAction) -> Icon {
        switch action {
        case let .keyboardShortcut(s): .text(s.displayString)
        case let .openApp(path): .image(NSWorkspace.shared.icon(forFile: path))
        default: .symbol(action.symbol)
        }
    }
}
