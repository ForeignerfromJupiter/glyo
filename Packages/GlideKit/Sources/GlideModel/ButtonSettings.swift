/// Something a button, gesture or chord can do (PRD F4).
public enum GlideAction: Codable, Equatable, Hashable, Sendable {
    case keyboardShortcut(KeyShortcut)
    case system(SystemAction)
    case media(MediaKey)
    case mouse(MouseAction)
    case openApp(path: String)
    case openURL(String)
    /// Runs an Apple Shortcut by name.
    case appleShortcut(name: String)
    case appleScript(source: String)
    case shellCommand(String)
    /// Logitech hardware actions (M4), performed over HID++ on the mouse that's in use.
    case logitech(LogitechAction)
    /// Opens the action ring around the pointer (M6). On Hold: move and release to choose. On Click: click a slot.
    case actionRing
    /// Presses an item in an app's menu bar, found by its titles (M6), e.g. Figma → Object → Group Selection.
    case menuCommand(MenuCommand)

    public var title: String {
        switch self {
        case let .keyboardShortcut(s): s.displayString
        case let .system(a): a.title
        case let .media(m): m.title
        case let .mouse(m): m.title
        case let .openApp(path): "Open " + (path.split(separator: "/").last.map { $0.replacingOccurrences(of: ".app", with: "") } ?? "app")
        case let .openURL(url): "Open \(url)"
        case let .appleShortcut(name): "Shortcut “\(name)”"
        case .appleScript: "AppleScript"
        case .shellCommand: "Shell command"
        case let .logitech(a): a.title
        case .actionRing: "Action ring"
        case let .menuCommand(c): c.path.last ?? "Menu command"
        }
    }
}

public struct KeyShortcut: Codable, Equatable, Hashable, Sendable {
    /// macOS virtual key code (kVK_*).
    public var keyCode: UInt16
    /// CGEventFlags raw value (only the modifier bits are used).
    public var modifiers: UInt64
    /// What the key shows (for example "Z"), captured when recorded.
    public var keyLabel: String

    public init(keyCode: UInt16, modifiers: UInt64, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public static let control: UInt64 = 0x40000
    public static let option: UInt64 = 0x80000
    public static let command: UInt64 = 0x100000
    public static let shift: UInt64 = 0x20000

    public var displayString: String {
        var s = ""
        if modifiers & Self.control != 0 { s += "⌃" }
        if modifiers & Self.option != 0 { s += "⌥" }
        if modifiers & Self.shift != 0 { s += "⇧" }
        if modifiers & Self.command != 0 { s += "⌘" }
        return s + keyLabel
    }
}

public enum SystemAction: String, Codable, CaseIterable, Hashable, Sendable {
    // New cases go at the end: saved settings store the raw names, and lists group them by `group`.
    case missionControl, appExpose, launchpad, showDesktop, spaceLeft, spaceRight, lookUp, screenshot, siri, spotlight
    case copy, paste, cut, undo, redo
    case newTab, closeTab, reopenTab, minimize, fullScreen, lastApp
    case screenshotTools, emoji, lockScreen

    /// Plain names, so nobody needs to know macOS jargon (Nov 12, 2026: "Exposé" and "Space" confused).
    public var title: String {
        switch self {
        case .missionControl: "Mission Control"
        case .appExpose: "This app's windows"
        case .launchpad: "All apps"
        case .showDesktop: "Show desktop"
        case .spaceLeft: "Desktop on the left"
        case .spaceRight: "Desktop on the right"
        case .lookUp: "Define"
        case .screenshot: "Screenshot area"
        case .siri: "Siri"
        case .spotlight: "Search Mac"
        case .copy: "Copy"
        case .paste: "Paste"
        case .cut: "Cut"
        case .undo: "Undo"
        case .redo: "Redo"
        case .newTab: "New tab"
        case .closeTab: "Close tab"
        case .reopenTab: "Reopen closed tab"
        case .minimize: "Minimize window"
        case .fullScreen: "Full screen"
        case .lastApp: "Last app"
        case .screenshotTools: "Screenshot or record"
        case .emoji: "Emoji"
        case .lockScreen: "Lock screen"
        }
    }

    /// One line on what it does, for lists and the ring editor.
    public var detail: String {
        switch self {
        case .missionControl: "See every open window and desktop at once"
        case .appExpose: "Spread out just the windows of the app you're in"
        case .launchpad: "Show all your apps"
        case .showDesktop: "Move every window aside to see the desktop"
        case .spaceLeft: "Slide to the desktop on the left"
        case .spaceRight: "Slide to the desktop on the right"
        case .lookUp: "Dictionary and Wikipedia for the word under the pointer"
        case .screenshot: "Drag to capture part of the screen (⌘⇧4)"
        case .siri: "Ask Siri"
        case .spotlight: "Open Spotlight, or whatever ⌘Space opens for you"
        case .copy: "⌘C"
        case .paste: "⌘V"
        case .cut: "⌘X"
        case .undo: "⌘Z. Scroll on it in the ring to step through undo and redo"
        case .redo: "⌘⇧Z"
        case .newTab: "⌘T in browsers, Finder and most apps"
        case .closeTab: "⌘W: closes the tab, or the window if it has no tabs"
        case .reopenTab: "⌘⇧T: brings back the tab you just closed"
        case .minimize: "⌘M: send the window to the Dock"
        case .fullScreen: "Make the window fill the screen, or leave full screen"
        case .lastApp: "Jump back to the app you were in before"
        case .screenshotTools: "Screenshot and screen recording tools (⌘⇧5)"
        case .emoji: "The emoji and symbols picker where you're typing"
        case .lockScreen: "Lock the Mac straight away"
        }
    }

    /// Groups for menus.
    public enum Group: String, CaseIterable, Sendable {
        case editing = "Editing", windows = "Tabs and windows", desktop = "Desktop", tools = "Tools"
    }

    public var group: Group {
        switch self {
        case .copy, .paste, .cut, .undo, .redo: .editing
        case .newTab, .closeTab, .reopenTab, .minimize, .fullScreen, .lastApp: .windows
        case .missionControl, .appExpose, .launchpad, .showDesktop, .spaceLeft, .spaceRight: .desktop
        case .lookUp, .screenshot, .screenshotTools, .siri, .spotlight, .emoji, .lockScreen: .tools
        }
    }
}

public enum MediaKey: String, Codable, CaseIterable, Hashable, Sendable {
    case playPause, next, previous, volumeUp, volumeDown, mute, brightnessUp, brightnessDown

    public var title: String {
        switch self {
        case .playPause: "Play / Pause"
        case .next: "Next track"
        case .previous: "Previous track"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .mute: "Mute"
        case .brightnessUp: "Brightness up"
        case .brightnessDown: "Brightness down"
        }
    }
}

/// An app's menu item, by the titles leading to it ("Object", "Group Selection").
public struct MenuCommand: Codable, Equatable, Hashable, Sendable {
    /// Bundle ID of the app. Nil: whichever app is in front (for commands most apps share, like File → Save).
    public var app: String?
    /// The app's name, for showing.
    public var appName: String?
    public var path: [String]

    public init(app: String?, appName: String?, path: [String]) {
        self.app = app
        self.appName = appName
        self.path = path
    }

    /// "Figma: Object → Group Selection".
    public var description: String {
        (appName.map { $0 + ": " } ?? "") + path.joined(separator: " → ")
    }
}

public enum MouseAction: String, Codable, CaseIterable, Hashable, Sendable {
    case middleClick, back, forward

    public var title: String {
        switch self {
        case .middleClick: "Middle click"
        case .back: "Back"
        case .forward: "Forward"
        }
    }
}

/// What turning the wheel does while a button is held (PRD F6).
public enum WheelLayer: String, Codable, CaseIterable, Hashable, Sendable {
    case zoom, volume, brightness, tabs, undoRedo, horizontalScroll, seek, pageRows

    /// Layers Glide picks by itself (on video sites), never offered in a picker.
    public static var pickable: [WheelLayer] { allCases.filter { $0 != .pageRows } }

    public var title: String {
        switch self {
        case .zoom: "Zoom"
        case .volume: "Volume"
        case .brightness: "Brightness"
        case .tabs: "Switch tabs"
        case .undoRedo: "Undo / Redo"
        case .horizontalScroll: "Scroll horizontally"
        case .seek: "Seek video (← →)"
        case .pageRows: "Page rows (‹ ›)"
        }
    }

    /// Small number for the RT table (0 = none).
    public var code: UInt8 {
        switch self {
        case .zoom: 1
        case .volume: 2
        case .brightness: 3
        case .tabs: 4
        case .undoRedo: 5
        case .horizontalScroll: 6
        case .seek: 7
        case .pageRows: 8
        }
    }

    public init?(code: UInt8) {
        guard let match = Self.allCases.first(where: { $0.code == code }) else { return nil }
        self = match
    }
}

/// One button's triggers (PRD F4, F5, F6). A nil action means "do what the button normally does".
public struct ButtonBinding: Codable, Equatable, Hashable, Sendable {
    /// CGMouseButton number: 2 = middle, 3 = back, 4 = forward, 5+ = extra buttons.
    public var button: Int
    public var click: GlideAction?
    public var doubleClick: GlideAction?
    public var hold: GlideAction?
    /// Click-and-drag gestures. When any is set, dragging with this button triggers them instead.
    public var dragUp: GlideAction?
    public var dragDown: GlideAction?
    public var dragLeft: GlideAction?
    public var dragRight: GlideAction?
    /// Hold this button and move the mouse to scroll freely in 2D, with momentum on release.
    public var dragToPan: Bool
    /// Hold this button and turn the wheel.
    public var wheelLayer: WheelLayer?

    public init(button: Int, click: GlideAction? = nil, doubleClick: GlideAction? = nil, hold: GlideAction? = nil,
                dragUp: GlideAction? = nil, dragDown: GlideAction? = nil, dragLeft: GlideAction? = nil, dragRight: GlideAction? = nil,
                dragToPan: Bool = false, wheelLayer: WheelLayer? = nil) {
        self.button = button
        self.click = click
        self.doubleClick = doubleClick
        self.hold = hold
        self.dragUp = dragUp
        self.dragDown = dragDown
        self.dragLeft = dragLeft
        self.dragRight = dragRight
        self.dragToPan = dragToPan
        self.wheelLayer = wheelLayer
    }

    public var hasGestures: Bool { dragUp != nil || dragDown != nil || dragLeft != nil || dragRight != nil }
    public var isEmpty: Bool { click == nil && doubleClick == nil && hold == nil && !hasGestures && !dragToPan && wheelLayer == nil }
}

/// Two buttons pressed together (PRD F4).
public struct ChordBinding: Codable, Equatable, Hashable, Sendable {
    public var buttons: Set<Int>
    public var action: GlideAction

    public init(_ a: Int, _ b: Int, action: GlideAction) {
        buttons = [a, b]
        self.action = action
    }
}

/// Hold a key while scrolling (PRD F2 modifier layers).
public enum ScrollModifierKey: String, Codable, CaseIterable, Hashable, Sendable {
    case option, control, command, shift

    public var flag: UInt64 {
        switch self {
        case .option: KeyShortcut.option
        case .control: KeyShortcut.control
        case .command: KeyShortcut.command
        case .shift: KeyShortcut.shift
        }
    }

    public var symbol: String {
        switch self {
        case .option: "⌥ Option"
        case .control: "⌃ Control"
        case .command: "⌘ Command"
        case .shift: "⇧ Shift"
        }
    }
}

public struct ScrollModifiers: Codable, Equatable, Hashable, Sendable {
    /// Much smaller steps while held.
    public var precision: ScrollModifierKey?
    /// Much bigger steps while held.
    public var turbo: ScrollModifierKey?
    /// The vertical wheel scrolls horizontally while held.
    public var horizontal: ScrollModifierKey?

    public init(precision: ScrollModifierKey? = nil, turbo: ScrollModifierKey? = nil, horizontal: ScrollModifierKey? = nil) {
        self.precision = precision
        self.turbo = turbo
        self.horizontal = horizontal
    }
}

/// One button's triggers as the RT thread sees them: action numbers (0 = none), not actions.
/// The main thread keeps the table that turns numbers back into actions.
public struct ButtonTriggers: Equatable, Sendable {
    public var click: UInt16 = 0
    public var doubleClick: UInt16 = 0
    public var hold: UInt16 = 0
    public var dragUp: UInt16 = 0
    public var dragDown: UInt16 = 0
    public var dragLeft: UInt16 = 0
    public var dragRight: UInt16 = 0
    public var dragToPan = false
    /// `WheelLayer.code`, 0 = none.
    public var wheelLayer: UInt8 = 0
    /// Part of a chord. Glide has to see the press to notice the second button, and a plain click is
    /// replayed on release.
    public var chordMember = false
    /// Moving while pressed never turns this press into an ordinary drag: release still clicks.
    /// Set for back, forward and extra buttons (apps have no use for dragging with them, and a hand
    /// moving the mouse while it clicks would otherwise send a real Back) and for any button that opens
    /// the action ring.
    public var keepsClickWhenMoved = false

    public init() {}

    @inlinable public var hasGestures: Bool { (dragUp | dragDown | dragLeft | dragRight) != 0 }
    @inlinable public var isBound: Bool {
        if (click | doubleClick | hold) != 0 { return true }
        if hasGestures { return true }
        if dragToPan { return true }
        if chordMember { return true }
        return wheelLayer != 0
    }
}


/// Things only a Logitech mouse can do, sent to it over HID++.
public enum LogitechAction: String, Codable, CaseIterable, Hashable, Sendable {
    /// Switch the wheel between ratchet and free-spin (what the SmartShift button normally does).
    case toggleWheelMode
    /// Step to the next DPI value (wraps around).
    case nextDPI

    public var title: String {
        switch self {
        case .toggleWheelMode: "Switch ratchet / free-spin"
        case .nextDPI: "Next DPI step"
        }
    }
}
