import Foundation

/// Mission Control, App Exposé, Launchpad and Show Desktop through the Dock's private notification call.
///
/// `CoreDockSendNotification` and the notification names are facts also used by LinearMouse's DockKit
/// (MIT, credited in THIRD_PARTY_NOTICES.md). Glide looks the function up at runtime, so if Apple removes
/// it, the call returns false and the caller uses a public fallback (opening the app, or a key shortcut).
public enum DockActions {
    public enum Notification: String, Sendable {
        case missionControl = "com.apple.expose.awake"
        case appExpose = "com.apple.expose.front.awake"
        case launchpad = "com.apple.launchpad.toggle"
        case showDesktop = "com.apple.showdesktop.awake"
    }

    private typealias SendNotification = @convention(c) (CFString, Int32) -> Int32

    private static let function: SendNotification? = {
        guard let handle = dlopen(nil, RTLD_NOW),
              let symbol = dlsym(handle, "CoreDockSendNotification") else { return nil }
        return unsafeBitCast(symbol, to: SendNotification.self)
    }()

    /// Returns false if the private call isn't available on this macOS version.
    @discardableResult
    public static func send(_ notification: Notification) -> Bool {
        guard let function else { return false }
        return function(notification.rawValue as CFString, 0) == 0
    }
}
