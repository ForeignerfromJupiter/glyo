import AppKit
import SwiftUI

/// Shows a SwiftUI view in a regular window, reusing the window if it's already open.
@MainActor
final class WindowPresenter<Content: View>: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let title: String
    private let size: NSSize
    private let makeContent: () -> Content

    init(title: String, size: NSSize, content: @escaping () -> Content) {
        self.title = title
        self.size = size
        self.makeContent = content
    }

    var isVisible: Bool { window?.isVisible ?? false }
    /// Called when the window closes, however it was closed.
    var onClose: (() -> Void)?

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = title
            window.titlebarAppearsTransparent = true
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: makeContent())
            window.setContentSize(size)
            window.center()
            window.delegate = self
            self.window = window
        }
        // Called from the menu bar menu, which is still closing at this point. macOS ignores an activation
        // request made while a menu is tracking, so the window used to need a second click to come forward.
        // Wait for the menu to finish, then activate and bring the window forward regardless.
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window else { return }
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        // Release the SwiftUI tree so a closed window costs no memory (PRD: under 60 MB).
        window?.contentViewController = nil
        window = nil
        onClose?()
    }
}
