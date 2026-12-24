import Foundation
import os
import ServiceManagement

/// Open at Login (PRD F10), through SMAppService. macOS lists it under System Settings → General → Login Items.
@MainActor
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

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
