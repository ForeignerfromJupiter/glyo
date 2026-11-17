import AppKit
import Profiles

/// The connected displays, with the stable IDs display profiles match on (M6).
enum DisplayList {
    struct Display: Identifiable, Equatable {
        /// Stable across reboots and reconnects (CGDisplayCreateUUIDFromDisplayID).
        let id: String
        let name: String
        let info: ProfileCompiler.DisplayInfo
    }

    @MainActor
    static func current() -> [Display] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let displayID = CGDirectDisplayID(number.uint32Value)
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
                  let text = CFUUIDCreateString(nil, uuid) as String? else { return nil }
            let b = CGDisplayBounds(displayID)
            return Display(id: text, name: screen.localizedName,
                           info: .init(uuid: text, x: b.origin.x, y: b.origin.y, width: b.width, height: b.height))
        }
    }
}
