import AppKit

/// What a recorded key is called when it types nothing to show.
enum PressedKey {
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
