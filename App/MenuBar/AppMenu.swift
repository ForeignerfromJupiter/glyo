import AppKit

/// Glyo has no menu of its own at the top of the screen, but macOS still asks it for the keys every window has: closing and
/// minimising, and Cut, Copy and Paste in a field. Nobody sees it. Cmd-Q isn't there, because it would stop Glyo and not
/// only close its window; quitting is in the menu bar menu.
@MainActor
enum AppMenu {
    static func make(target: AnyObject, settings: Selector) -> NSMenu {
        let main = NSMenu()
        let open = NSMenuItem(title: "Settings…", action: settings, keyEquivalent: ",")
        open.target = target
        add("Glyo", [open, NSMenuItem(title: "Hide Glyo", action: #selector(NSApplication.hide), keyEquivalent: "h")], to: main)
        add("Edit", [NSMenuItem(title: "Cut", action: #selector(NSText.cut), keyEquivalent: "x"),
                     NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
                     NSMenuItem(title: "Paste", action: #selector(NSText.paste), keyEquivalent: "v"),
                     NSMenuItem(title: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")], to: main)
        add("Window", [NSMenuItem(title: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w"),
                       NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m")], to: main)
        return main
    }

    private static func add(_ title: String, _ rows: [NSMenuItem], to main: NSMenu) {
        let menu = NSMenu(title: title), item = NSMenuItem()
        rows.forEach(menu.addItem)
        item.submenu = menu
        main.addItem(item)
    }
}
