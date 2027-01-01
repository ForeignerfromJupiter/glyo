import GlyoModel
import Profiles

/// What a file brings along, before it's loaded: the question, what could do harm, and the change itself.
public struct LoadedPlaces: Equatable, Sendable {
    private let preview: ProfileTransfer.Preview

    public init(_ preview: ProfileTransfer.Preview) { self.preview = preview }

    private var places: String {
        let names = preview.profiles.map(\.name)
        return names.count > 3 ? "\(names.count) places" : names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names.last!
    }

    public var question: String { "Load what’s different in \(places)?" }
    /// "Figma: Run a command". They run code or open things on this Mac.
    public var risky: [String] { preview.risky }

    public func change(keepRisky: Bool, in s: GlyoSettings) -> SettingChange {
        SettingChange(text: "Loaded what’s different in \(places)", before: .profiles(s.profiles),
                      after: .profiles(s.profiles + ProfileTransfer.profilesToAdd(preview, keepRisky: keepRisky)))
    }
}
