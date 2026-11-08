import AppKit
import ApplicationServices
import IOKit.hid
import Observation

/// Watches the two permissions Glide needs and notices changes live, with no restart (PRD F10).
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

    init() {
        refresh()
    }

    func startMonitoring() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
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

    /// Adds Glide to the list in System Settings (macOS asks once), then opens the right pane.
    func request(_ permission: Permission) {
        switch permission {
        case .accessibility:
            // The string value of kAXTrustedCheckOptionPrompt. The global constant isn't concurrency-safe in Swift 6.
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .inputMonitoring:
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
            open("x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
        }
    }

    private func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }
}
