import AppKit
import Observation

/// Notices when Logi Options+ is running (PRD: "detect it and show one banner"). Both apps take over the
/// same buttons and wheel, so they'd fight. Detection uses public app information only.
@MainActor
@Observable
final class LogiOptionsDetector {
    /// Bundle IDs from the installed app (docs/hidpp-feature-notes.md §11). The agent is the part that
    /// talks to the mouse; the settings app is the window.
    static let bundleIDs: Set<String> = ["com.logi.cp-dev-mgr", "com.logi.optionsplus"]
    static let processNames: Set<String> = ["logioptionsplus_agent", "logioptionsplus"]

    private(set) var isRunning = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored var onChange: (() -> Void)?

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.check() }
            })
        }
        check()
    }

    #if DEBUG
    func pretendRunning() { isRunning = true }
    #endif

    func check() {
        let running = NSWorkspace.shared.runningApplications.contains { app in
            if let id = app.bundleIdentifier, Self.bundleIDs.contains(id) { return true }
            return app.executableURL.map { Self.processNames.contains($0.lastPathComponent) } ?? false
        }
        guard running != isRunning else { return }
        isRunning = running
        onChange?()
    }
}
