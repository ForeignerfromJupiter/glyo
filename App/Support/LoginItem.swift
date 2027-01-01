import AppKit
import os
import ServiceManagement

/// Open at Login (PRD F10), through SMAppService. macOS lists it under System Settings → General → Login Items.
@MainActor
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// macOS opened Glyo at login, nobody did it by hand. Only known while the app finishes launching.
    static var isOpeningNow: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    static func setEnabled(_ on: Bool) {
        do {
            if on {
                // Turned off in System Settings before: macOS wants the person to allow it there. `register` can throw then.
                defer { if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() } }
                try SMAppService.mainApp.register()
            } else { try SMAppService.mainApp.unregister() }
        } catch {
            Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "app")
                .error("Open at Login change failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
