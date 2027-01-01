import AppKit
import DeviceKit
import GlyoModel
import SwiftUI
import WindowLogic

/// Opens the main window, and listens to the keys, clicks and scrolling that belong to all of it.
@MainActor
final class WindowController: NSObject, NSWindowDelegate {
    let model: WindowModel
    /// The same one every time. While it's closed it's empty.
    private(set) var window: NSWindow?
    private(set) var isOpen = false
    private var monitor: Any?
    private var isLooking = false
    /// Waits for the window to be let go.
    private var drop: Timer?

    init(model: WindowModel) {
        self.model = model
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        model.takesPresses = { [weak self] in self?.holdsBackJobs == true }
    }

    /// What leads here. Without a place it's the whole mouse, or wherever you are if it's open already.
    enum Place: Equatable { case asItIs, home, setup(String) }

    /// What the window is doing, for whoever wants to open it without being asked.
    var use: OpensByItself.Window { !isOpen ? .closed : model.isHome && !model.hasList ? .free : .inUse }
    var isInFront: Bool { NSApp.isActive && window?.isKeyWindow == true }

    /// - Parameter takesKeyboard: false when it opens by itself and someone has just been typing in another app.
    func show(_ place: Place = .asItIs, takesKeyboard: Bool = true) {
        let isNew = !isOpen
        open(at: place)
        // Called from the menu too, which is still closing then: macOS ignores an activation while a menu tracks.
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window else { return }
            if window.isMiniaturized { window.deminiaturize(nil) }
            if takesKeyboard {
                NSApp.activate()
                window.makeKeyAndOrderFront(nil)
            }
            window.orderFrontRegardless()
            if isNew { self?.freesKeyboard() }
        }
    }

    #if DEBUG
    /// For pictures while someone works on this Mac: opens behind every other window and takes nothing from them.
    func showBehind() {
        open(at: .asItIs)
        window?.orderBack(nil)
    }
    #endif

    private func open(at place: Place) {
        guard !isOpen else { return model.go(to: place) }
        isOpen = true
        let window = window ?? make()
        self.window = window
        // Before the first picture, so it opens on the right page.
        model.showsMouse()
        if place == .asItIs { model.offerSetup() } else { model.go(to: place) }
        let view = NSHostingView(rootView: WindowView(model: model))
        view.sizingOptions = []
        view.safeAreaRegions = []
        window.contentView = view
        fits()
        freesKeyboard()
        looks(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] event in
            // AppKit calls this on the main thread. The event itself can't cross, so only the answer does.
            nonisolated(unsafe) let event = event
            let isTaken = MainActor.assumeIsolated { self?.handles(event) ?? false }
            return isTaken ? nil : event
        }
    }

    /// AppKit gives the first field the keyboard, once the view is in and again when the window comes up. Buttons that type
    /// would fill in the name of a new mouse.
    private func freesKeyboard() {
        DispatchQueue.main.async { [weak self] in if self?.window?.firstResponder is NSText { self?.window?.makeFirstResponder(nil) } }
    }

    private func make() -> NSWindow {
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
        window.setContentSize(WindowSize.window)
        window.center()
        window.delegate = self
        return window
    }

    /// The window is as big as always, and smaller only where that doesn't fit between the menu bar and the Dock.
    private func fits() {
        guard isOpen, let window, let main = NSScreen.main else { return }
        func room(_ screen: NSScreen) -> WindowRoom.Screen {
            var visible = screen.visibleFrame
            #if DEBUG
            if let size = standInScreen { visible = CGRect(x: visible.minX, y: visible.maxY - size.height, width: size.width, height: size.height) }
            #endif
            return WindowRoom.Screen(frame: screen.frame, visible: visible)
        }
        let frame = WindowRoom.frame(window.frame, among: NSScreen.screens.map(room), main: room(main), whole: WindowSize.window)
        if model.room != frame.size { model.room = frame.size }
        if window.frame != frame { window.setFrame(frame, display: true) }
    }

    #if DEBUG
    /// A smaller display than the one that's there, for pictures. Nil: the real one.
    var standInScreen: CGSize? { didSet { fits() } }
    #endif

    /// It moved to another display. One can also go, or the Dock and the size of the text can change.
    func windowDidChangeScreen(_ notification: Notification) { fitsOnceLetGo() }

    /// While it's being dragged it keeps its size: changing that between two displays would make it jump from one to the other.
    /// macOS says nothing when it's let go, so this looks until the button is up.
    private func fitsOnceLetGo() {
        drop?.invalidate()
        drop = nil
        guard NSEvent.pressedMouseButtons & 1 != 0 else { return fits() }
        let timer = Timer(timeInterval: 0.1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.fitsOnceLetGo() }
        }
        RunLoop.main.add(timer, forMode: .common)
        drop = timer
    }

    func windowWillClose(_ notification: Notification) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        model.closeList()
        model.forgetChange()
        model.endSetup(decline: false)
        model.endTrial()
        model.leave()
        looks(false)
        // A closed window costs next to no memory.
        isOpen = false
        window?.contentView = nil
        MousePictures.forget()
        AppIcon.forget()
        LookPictures.forget()
        // What drawing left behind goes back to the Mac once SwiftUI has let go of its views.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }
    }

    /// The mouse is only listened to while someone can see the window: not minimised, and not behind others.
    func windowDidChangeOcclusionState(_ notification: Notification) {
        if isOpen, let window { looks(window.occlusionState.contains(.visible)) }
    }

    @objc private func screensChanged() { fitsOnceLetGo() }

    private func looks(_ on: Bool) {
        guard on != isLooking else { return }
        isLooking = on
        if on { model.live.watch() } else { model.live.unwatch() }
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
            guard model.hasList else { break }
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
        // In a field, only Esc is ours, and what belongs to the open list of a word.
        if window?.firstResponder is NSText, event.keyCode != 53, model.openWord == nil || ![125, 126, 36, 76].contains(event.keyCode) { return false }
        let listIsOpen = model.hasList
        switch Int(event.keyCode) {
        // From the whole mouse there's only out. A key that's still held down from leaving a page doesn't close the window too.
        case 53: if !model.escape(), !event.isARepeat { window?.performClose(nil) }
        case 125 where listIsOpen && !model.sliderHasFocus: model.moveInList(1)
        case 126 where listIsOpen && !model.sliderHasFocus: model.moveInList(-1)
        case 36, 76: guard listIsOpen, model.litOption != nil else { return false }; model.chooseLit()
        case 123 where model.neighbour(-1) != nil && !model.sliderHasFocus: model.previous()
        case 124 where model.neighbour(1) != nil && !model.sliderHasFocus: model.next()
        default: return false
        }
        return true
    }
}
