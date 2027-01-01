#if DEBUG
import AppKit

private extension NSApplication {
    /// What VoiceOver sets in an app when it starts reading it.
    func setAccessibilityEnhanced() {
        let set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        if responds(to: set) { perform(set, with: NSNumber(value: true), with: "AXEnhancedUserInterface") }
    }
}

/// Developer-only, for `DevWindow`: what VoiceOver finds in the window, in its order, which is also the order of Tab. Read
/// from inside the app, so it needs no permission and works on a locked screen. Tab itself doesn't: nothing has the keyboard
/// while no window is in front.
@MainActor
enum DevTree {
    private struct Element {
        let depth: Int, role: String, name: String, value: String, isOn: Bool, frame: CGRect
        var line: String {
            String(repeating: "  ", count: depth) + role + (name.isEmpty ? "" : " \"\(name)\"") + (value.isEmpty ? "" : " = \(value)") + (isOn ? "" : " (off)")
        }
    }

    private static func ask(_ element: AnyObject, _ name: String) -> Any? {
        let selector = NSSelectorFromString(name)
        guard element.responds(to: selector) else { return nil }
        return element.perform(selector)?.takeUnretainedValue()
    }

    private static func all(_ window: NSWindow?) -> [Element] {
        guard let window, let top = window.contentView else { return [] }
        // SwiftUI only makes its elements once something like VoiceOver is listening.
        NSApp.setAccessibilityEnhanced()
        var found: [Element] = []
        func visit(_ any: Any, _ depth: Int) {
            guard depth < 60 else { return }
            // SwiftUI's elements answer these without saying they follow NSAccessibilityProtocol.
            let e = any as AnyObject
            func text(_ name: String) -> String? { ask(e, name).map { "\($0)" }.flatMap { $0.isEmpty ? nil : $0 } }
            let role = text("accessibilityRole") ?? "?"
            let name = text("accessibilityLabel") ?? text("accessibilityTitle") ?? ""
            let isPlain = ["AXGroup", "AXUnknown", "?", "AXScrollArea", "AXHostingView"].contains(role) && name.isEmpty
            if !isPlain {
                found.append(.init(depth: depth, role: role, name: name, value: text("accessibilityValueDescription") ?? text("accessibilityValue") ?? "", isOn: e.isAccessibilityEnabled?() ?? true, frame: e.accessibilityFrame?() ?? .zero))
            }
            for child in ask(e, "accessibilityChildren") as? [Any] ?? [] { visit(child, isPlain ? depth : depth + 1) }
        }
        visit(top, 0)
        return found
    }

    static func write(_ window: NSWindow?, to file: URL, _ say: (String) -> Void) {
        let list = all(window)
        try? list.map(\.line).joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        let acts: Set = ["AXButton", "AXSlider", "AXTextField", "AXCheckBox", "AXPopUpButton", "AXMenuButton", "AXRadioButton", "AXLink", "AXImage"]
        let silent = list.filter { acts.contains($0.role) && $0.name.isEmpty }
        if list.isEmpty, let top = window?.contentView { say("top \(type(of: top)), children \(top.accessibilityChildren()?.count ?? -1), subviews \(top.subviews.map { "\(type(of: $0))".prefix(40) })") }
        say("\(file.deletingPathExtension().lastPathComponent): \(list.count) elements, \(list.count { $0.role == "AXButton" }) buttons, \(silent.count) without a name\(silent.map { " \($0.role) at \(Int($0.frame.minX)),\(Int($0.frame.minY))" }.joined(separator: ";"))")
    }
}
#endif
