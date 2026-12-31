import AppKit
import DeviceKit
import GlyoModel
import SwiftUI

/// Opens the main window, and listens to the keys, clicks and scrolling that belong to all of it.
@MainActor
final class WindowController: NSObject, NSWindowDelegate {
    let model: WindowModel
    private(set) var window: NSWindow?
    private var monitor: Any?

    init(model: WindowModel) {
        self.model = model
        super.init()
        model.takesPresses = { [weak self] in self?.holdsBackJobs == true }
    }

    func show() {
        if window == nil { make() }
        // Called from the menu too, which is still closing then: macOS ignores an activation while a menu tracks.
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window else { return }
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
    }

    #if DEBUG
    /// For pictures while someone works on this Mac: opens behind every other window and takes nothing from them.
    func showBehind() {
        if window == nil { make() }
        window?.orderBack(nil)
    }
    #endif

    private func make() {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: WindowSize.window),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Glyo"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // An empty toolbar gives the three window buttons the room of the design.
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        let view = NSHostingView(rootView: WindowView(model: model))
        view.sizingOptions = []
        view.safeAreaRegions = []
        window.contentView = view
        window.setContentSize(WindowSize.window)
        window.center()
        window.delegate = self
        self.window = window
        prepare()
        model.live.watch()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] event in
            // AppKit calls this on the main thread. The event itself can't cross, so only the answer does.
            nonisolated(unsafe) let event = event
            let isTaken = MainActor.assumeIsolated { self?.handles(event) ?? false }
            return isTaken ? nil : event
        }
    }

    /// Draws every connected mouse before it's needed, so the first move and the first switch are as quick as the rest.
    private func prepare() {
        let theme = WindowTheme(dark: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
        for mouse in model.mice.prefix(3) where mouse.id != model.device?.id {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil else { return }
                _ = MousePictures.make(self.model.geometry(of: mouse), theme: theme)
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        model.closeList()
        model.live.unwatch()
        // A closed window costs no memory.
        window?.contentView = nil
        window = nil
        MousePictures.forget()
    }

    /// Glyo's window is in front and the pointer is over it: a press on the mouse only shows itself, its job stays off.
    /// Asked on the main thread, after the event tap.
    var holdsBackJobs: Bool {
        guard let window, window.isKeyWindow, NSApp.isActive else { return false }
        return NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber
    }

    // MARK: Keys, clicks and scrolling

    /// True when the event did its work here and goes no further.
    private func handles(_ event: NSEvent) -> Bool {
        guard let window, event.window === window else { return false }
        switch event.type {
        case .scrollWheel:
            model.scrolled(event)
        case .leftMouseDown, .rightMouseDown:
            // A click beside an open list closes it and still does its own work. The word itself opens and closes by its own click.
            guard model.openWord != nil else { break }
            let p = CGPoint(x: event.locationInWindow.x, y: window.frame.height - event.locationInWindow.y)
            if model.listFrame?.contains(p) != true, model.wordFrame?.contains(p) != true { model.closeList() }
        case .keyDown:
            return key(event)
        default: break
        }
        return false
    }

    private func key(_ event: NSEvent) -> Bool {
        guard !model.isRecordingKeys, event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return false }
        // In a field, only Esc is ours.
        if window?.firstResponder is NSText, event.keyCode != 53 { return false }
        let listIsOpen = model.openWord != nil
        switch Int(event.keyCode) {
        case 53: return model.escape()
        case 125 where listIsOpen && !model.sliderHasFocus: model.moveInList(1)
        case 126 where listIsOpen && !model.sliderHasFocus: model.moveInList(-1)
        case 36, 76: guard listIsOpen, model.litOption != nil else { return false }; model.chooseLit()
        case 123 where model.open != nil && !model.sliderHasFocus: model.previous()
        case 124 where model.open != nil && !model.sliderHasFocus: model.next()
        default: return false
        }
        return true
    }
}
