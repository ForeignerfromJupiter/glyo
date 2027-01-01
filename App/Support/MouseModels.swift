import DeviceKit
import Foundation

/// What each mouse Glyo has seen is called: behind a receiver the ID doesn't say, and then a mouse that isn't connected would
/// only be "Logitech mouse". Kept beside the settings, not in them, so connecting a mouse never rewrites those.
@MainActor
enum MouseModels {
    private static let key = "MouseModels"

    static func name(_ id: String) -> String? { (UserDefaults.standard.dictionary(forKey: key) as? [String: String])?[id] }

    static func note(_ devices: [PointingDevice]) {
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:]
        let before = all
        for device in devices { if let name = device.entry?.name ?? (device.identification == .hidppOnly ? device.name : nil) { all[device.id] = name } }
        if all != before { UserDefaults.standard.set(all, forKey: key) }
    }
}
