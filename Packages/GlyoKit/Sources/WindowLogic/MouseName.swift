import Foundation
import GlyoModel

/// A name of your own for a mouse. Only Glyo shows it; the mouse keeps its own.
public enum MouseName {
    /// - Parameter own: the name the mouse came with. That one, or none, takes yours away.
    public static func change(to text: String, of deviceID: String, named own: String, in s: GlyoSettings) -> SettingChange? {
        let text = text.trimmingCharacters(in: .whitespaces), new = text.isEmpty || text == own ? nil : text
        let change = SettingChange(text: "This mouse is called \(new ?? own) \(new == nil ? "again" : "now")",
                                   before: .name(deviceID, s.deviceSettings(for: deviceID).nickname), after: .name(deviceID, new))
        return change.isNothing ? nil : change
    }
}
