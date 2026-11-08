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

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = title
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: makeContent())
            window.setContentSize(size)
            window.center()
            window.delegate = self
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        // Release the SwiftUI tree so a closed window costs no memory (PRD: under 60 MB).
        window?.contentViewController = nil
        window = nil
    }
}
