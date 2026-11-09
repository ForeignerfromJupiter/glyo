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
    case missionControl, appExpose, launchpad, showDesktop, spaceLeft, spaceRight, lookUp, screenshot

    public var title: String {
        switch self {
        case .missionControl: "Mission Control"
        case .appExpose: "App Exposé"
        case .launchpad: "Launchpad"
        case .showDesktop: "Show Desktop"
        case .spaceLeft: "Space left"
        case .spaceRight: "Space right"
        case .lookUp: "Look Up"
        case .screenshot: "Screenshot"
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
    case zoom, volume, brightness, tabs, undoRedo, horizontalScroll

    public var title: String {
        switch self {
        case .zoom: "Zoom"
        case .volume: "Volume"
        case .brightness: "Brightness"
        case .tabs: "Switch tabs"
        case .undoRedo: "Undo / Redo"
        case .horizontalScroll: "Scroll horizontally"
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
