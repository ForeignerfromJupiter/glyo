import AppKit
import CoreGraphics
import GestureEmulation
import GlideModel
import os

/// Performs actions on the main thread (PRD F4). The RT thread only sends action numbers. Everything
/// slow (launching apps, running scripts) happens here or in a child process, never on the RT thread.
@MainActor
public final class ActionPerformer {
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glide", category: "actions")

    /// Logitech hardware actions go to DeviceKit, which talks to the mouse (set by the app).
    public var onLogitechAction: ((LogitechAction) -> Void)?

    public init() {}

    public func perform(_ action: GlideAction) {
        switch action {
        case let .keyboardShortcut(shortcut):
            Self.press(keyCode: shortcut.keyCode, flags: CGEventFlags(rawValue: shortcut.modifiers))
        case let .system(system):
            perform(system)
        case let .media(key):
            Self.press(media: key)
        case let .mouse(mouse):
            perform(mouse)
        case let .openApp(path):
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: NSWorkspace.OpenConfiguration()) { [log] _, error in
                if let error { log.error("Open app failed: \(error.localizedDescription, privacy: .public)") }
            }
        case let .openURL(string):
            if let url = URL(string: string) { NSWorkspace.shared.open(url) }
        case let .appleShortcut(name):
            run("/usr/bin/shortcuts", ["run", name])
        case let .appleScript(source):
            // osascript runs it in its own process, so a slow script never blocks Glide.
            run("/usr/bin/osascript", ["-e", source])
        case let .shellCommand(command):
            run("/bin/zsh", ["-c", command])
        case let .logitech(action):
            onLogitechAction?(action)
        }
    }

    /// One wheel step of a discrete wheel layer (PRD F6). `direction` is +1 or -1.
    public func performWheelLayer(_ layer: WheelLayer, direction: Int) {
        let up = direction > 0
        switch layer {
        case .volume: Self.press(media: up ? .volumeUp : .volumeDown)
        case .brightness: Self.press(media: up ? .brightnessUp : .brightnessDown)
        case .tabs: Self.press(keyCode: Key.tab, flags: up ? [.maskControl, .maskShift] : .maskControl)
        case .undoRedo: Self.press(keyCode: Key.z, flags: up ? .maskCommand : [.maskCommand, .maskShift])
        case .zoom, .horizontalScroll: break   // continuous: handled on the RT thread
        }
    }

    // MARK: System and mouse actions

    private func perform(_ action: SystemAction) {
        switch action {
        case .missionControl:
            if !DockActions.send(.missionControl) { openSystemApp("Mission Control") }
        case .appExpose:
            if !DockActions.send(.appExpose) { Self.press(keyCode: Key.downArrow, flags: [.maskControl, .maskSecondaryFn, .maskNumericPad]) }
        case .launchpad:
            if !DockActions.send(.launchpad) { openSystemApp("Launchpad") }
        case .showDesktop:
            if !DockActions.send(.showDesktop) { Self.press(keyCode: Key.f11, flags: .maskSecondaryFn) }
        case .spaceLeft:
            // Uses the "Move left a space" shortcut (System Settings → Keyboard → Shortcuts → Mission Control).
            Self.press(keyCode: Key.leftArrow, flags: [.maskControl, .maskSecondaryFn, .maskNumericPad])
        case .spaceRight:
            Self.press(keyCode: Key.rightArrow, flags: [.maskControl, .maskSecondaryFn, .maskNumericPad])
        case .lookUp:
            Self.press(keyCode: Key.d, flags: [.maskControl, .maskCommand])
        case .screenshot:
            Self.press(keyCode: Key.five, flags: [.maskCommand, .maskShift])
        }
    }

    private func perform(_ action: MouseAction) {
        switch action {
        case .middleClick:
            Self.click(button: 2)
        case .back:
            Self.press(keyCode: Key.leftBracket, flags: .maskCommand)
        case .forward:
            Self.press(keyCode: Key.rightBracket, flags: .maskCommand)
        }
    }

    private func openSystemApp(_ name: String) {
        for folder in ["/System/Applications", "/Applications"] {
            let url = URL(fileURLWithPath: "\(folder)/\(name).app")
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                return
            }
        }
    }

    private func run(_ executable: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            // Never log the command itself: it may contain personal paths or text.
            log.error("Running an action failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Posting events

    enum Key {
        static let z: UInt16 = 0x06, d: UInt16 = 0x02, five: UInt16 = 0x17, tab: UInt16 = 0x30
        static let leftBracket: UInt16 = 0x21, rightBracket: UInt16 = 0x1E, f11: UInt16 = 0x67
        static let leftArrow: UInt16 = 0x7B, rightArrow: UInt16 = 0x7C, downArrow: UInt16 = 0x7D
    }

    /// Presses and releases a key with modifiers. Posted at the HID level, so apps and system
    /// shortcuts see it like a real key press. Glide's own tap doesn't listen to keys.
    static func press(keyCode: UInt16, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { continue }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: ScrollGestureEvents.glideEventSourceUserData)
            event.post(tap: .cghidEventTap)
        }
    }

    /// Media and brightness keys are "system defined" events (NX_KEYTYPE_* codes).
    static func press(media key: MediaKey) {
        let code: Int = switch key {
        case .volumeUp: 0
        case .volumeDown: 1
        case .brightnessUp: 2
        case .brightnessDown: 3
        case .mute: 7
        case .playPause: 16
        case .next: 17
        case .previous: 18
        }
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: (code << 16) | (state << 8), data2: -1
            )
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    /// A click of any mouse button at the pointer, posted after Glide's tap, so Glide doesn't see it again.
    static func click(button: Int) {
        let location = CGEvent(source: nil)?.location ?? .zero
        let mouseButton = CGMouseButton(rawValue: UInt32(button)) ?? .center
        for type in [CGEventType.otherMouseDown, .otherMouseUp] {
            guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: location, mouseButton: mouseButton) else { continue }
            event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
            event.setIntegerValueField(.eventSourceUserData, value: ScrollGestureEvents.glideEventSourceUserData)
            event.post(tap: .cgSessionEventTap)
        }
    }
}
