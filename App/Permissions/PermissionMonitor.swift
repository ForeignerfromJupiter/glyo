import AppKit
import ApplicationServices
import IOKit.hid
import Observation

/// Watches the two permissions Glyo needs and notices changes live, with no restart (PRD F10).
@MainActor
@Observable
final class PermissionMonitor {
    enum Permission: CaseIterable, Identifiable {
        case accessibility
        case inputMonitoring
        var id: Self { self }
    }

    private(set) var accessibility = false
    private(set) var inputMonitoring = false
    var allGranted: Bool { accessibility && inputMonitoring }

    /// Called whenever either permission changes.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var ticksSinceCheck = 0

    init() {
        refresh()
    }

    func startMonitoring() {
        guard timer == nil else { return }
        // Every second while something is missing, so the guide notices a new grant at once. Once both are
        // granted, every 15 s is plenty to notice one being taken away (each check is a call to macOS's
        // privacy service, which used to run 60 times a minute for nothing).
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.ticksSinceCheck += 1
                guard !self.allGranted || self.ticksSinceCheck >= 15 else { return }
                self.refresh()
            }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
        ticksSinceCheck = 0
        let ax = AXIsProcessTrusted()
        let im = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        guard ax != accessibility || im != inputMonitoring else { return }
        accessibility = ax
        inputMonitoring = im
        onChange?()
    }

    func isGranted(_ permission: Permission) -> Bool {
        switch permission {
        case .accessibility: accessibility
        case .inputMonitoring: inputMonitoring
        }
    }

    /// Permissions Glyo has already formally asked macOS for in this session.
    private(set) var requested: Set<Permission> = []

    /// First click: formally ask macOS. That adds Glyo to the list in System Settings and shows
    /// the system's own prompt, which has its own "Open System Settings" button. We deliberately
    /// don't open Settings in the same moment: doing so can hide or cancel that prompt, and then
    /// Glyo never gets added to the list.
    /// Later clicks: open the right pane in System Settings.
    func request(_ permission: Permission) {
        guard !requested.contains(permission) else {
            openSettings(for: permission)
            return
        }
        requested.insert(permission)
        NSApp.activate()
        switch permission {
        case .accessibility:
            // The string value of kAXTrustedCheckOptionPrompt. The global constant isn't concurrency-safe in Swift 6.
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        case .inputMonitoring:
            // Two official ways to ask, plus a brief listen-only tap: each is enough to register Glyo
            // with macOS on some versions, so together they make sure Glyo shows up in the list.
            _ = CGRequestListenEventAccess()
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
            registerWithListenOnlyTap()
        }
        refresh()
    }

    func openSettings(for permission: Permission) {
        switch permission {
        case .accessibility: open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .inputMonitoring: open("x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
        }
    }

    /// Fallback for the guide: shows Glyo in Finder so it can be dragged into the list
    /// (or picked with the + button).
    func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    /// Creating (and immediately discarding) a listen-only key tap is what macOS treats as
    /// "this app wants Input Monitoring". It never receives an event.
    private func registerWithListenOnlyTap() {
        let mask = CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue)
        if let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: ListenOnlyProbe.callback, userInfo: nil
        ) {
            CFMachPortInvalidate(tap)
        }
    }

    private func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }
}

/// Outside the main actor on purpose (see `TapSession.callback`).
private enum ListenOnlyProbe {
    static let callback: CGEventTapCallBack = { _, _, event, _ in Unmanaged.passUnretained(event) }
}
