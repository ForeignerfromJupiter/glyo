import DeviceDatabase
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

/// Who makes a mouse you taught Glyo. It's in the file you save for others.
public enum MouseMaker {
    /// What setup writes down when nobody said.
    private static let unknown = "Unknown"

    private static func own(_ entry: DeviceEntry?) -> String { entry.map { $0.brand == unknown ? "" : $0.brand } ?? "" }

    /// Empty: nobody said.
    public static func name(_ entry: DeviceEntry?, id: String, in s: GlyoSettings) -> String { s.deviceSettings(for: id).maker ?? own(entry) }

    /// An empty field, or the maker from setup, takes yours away.
    public static func change(to text: String, of id: String, _ entry: DeviceEntry?, in s: GlyoSettings) -> SettingChange? {
        let text = text.trimmingCharacters(in: .whitespaces), own = own(entry), new = text.isEmpty || text == own ? nil : text
        let change = SettingChange(text: new.map { "Its maker is \($0) now" } ?? (own.isEmpty ? "Its maker is gone" : "Its maker is \(own) again"),
                                   before: .maker(id, s.deviceSettings(for: id).maker), after: .maker(id, new))
        return change.isNothing ? nil : change
    }

    /// The mouse's file with the maker that's shown.
    public static func entry(_ entry: DeviceEntry, id: String, in s: GlyoSettings) -> DeviceEntry {
        var entry = entry
        if let maker = s.deviceSettings(for: id).maker { entry.brand = maker }
        return entry
    }
}
