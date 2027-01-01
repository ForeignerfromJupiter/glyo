import GlyoModel
import Profiles

/// What a file brings along, before it's loaded: the question, what could do harm, and the change itself.
public struct LoadedPlaces: Equatable, Sendable {
    private let preview: ProfileTransfer.Preview

    public init(_ preview: ProfileTransfer.Preview) { self.preview = preview }

    private static func names(_ profiles: [Profile]) -> String {
        let names = profiles.map(\.name)
        return names.count > 3 ? "\(names.count) places" : names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names.last!
    }

    private var places: String { Self.names(preview.profiles) }

    public var question: String { "Load what’s different in \(places)?" }
    /// What happens to what's there now.
    public func replacing(in s: GlyoSettings) -> String {
        let old = ProfileTransfer.replaced(by: preview, in: s.profiles)
        if old.isEmpty { return "It’s added to what you have. Undo takes it out again." }
        return "What’s different in \(Self.names(old)) now will be replaced\(old.count < preview.profiles.count ? ", and the rest is added" : ""). Undo brings it back."
    }
    /// "Figma: Run a command". They run code or open things on this Mac.
    public var risky: [String] { preview.risky }

    public func change(keepRisky: Bool, in s: GlyoSettings) -> SettingChange {
        SettingChange(text: "Loaded what’s different in \(places)", before: .profiles(s.profiles),
                      after: .profiles(ProfileTransfer.merging(preview, keepRisky: keepRisky, into: s.profiles)))
    }
}
