import Foundation
import GlyoModel

/// Exporting and importing profiles as `.glyoprofile` files (PRD F7).
///
/// Importing is where a stranger's settings come in, so anything that runs code or opens things
/// (AppleScript, shell commands, apps, URLs, Apple Shortcuts) is reported, and stripped unless the user
/// says to keep it.
public enum ProfileTransfer {
    public static let fileExtension = "glyoprofile"
    /// The extension used before the app was renamed from Glide. Still opens.
    public static let legacyFileExtension = "glideprofile"
    public static let formatVersion = 1

    public struct File: Codable, Equatable, Sendable {
        /// Format of this file, so future versions can refuse or upgrade it.
        public var glyoProfiles: Int
        public var profiles: [Profile]

        public init(profiles: [Profile]) {
            glyoProfiles = ProfileTransfer.formatVersion
            self.profiles = profiles
        }

        private enum CodingKeys: String, CodingKey { case glyoProfiles, profiles }
        private enum LegacyKeys: String, CodingKey { case glideProfiles }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            profiles = try c.decode([Profile].self, forKey: .profiles)
            if let version = try c.decodeIfPresent(Int.self, forKey: .glyoProfiles) {
                glyoProfiles = version
            } else {
                // Files exported before the rename (Glide, Nov 2026).
                glyoProfiles = try decoder.container(keyedBy: LegacyKeys.self).decode(Int.self, forKey: .glideProfiles)
            }
        }
    }

    public enum ImportError: Error, Equatable, CustomStringConvertible {
        case notAProfileFile
        case newerVersion(Int)
        case empty

        public var description: String {
            switch self {
            case .notAProfileFile: "This file isn't a Glyo profile."
            case let .newerVersion(v): "This profile was made by a newer version of Glyo (format \(v))."
            case .empty: "This file has no profiles in it."
            }
        }
    }

    /// What an import would bring in, before it's applied.
    public struct Preview: Equatable, Sendable {
        public var profiles: [Profile]
        /// "Profile name: what it does" for every action that runs code or opens something.
        public var risky: [String]
    }

    public static func export(_ profiles: [Profile]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(File(profiles: profiles))
    }

    /// Reads a file. Profiles get fresh IDs. A name that another profile already has gets " 2", " 3" and so on; one
    /// that will be replaced gives its name free. Two for the same thing: only the first ever worked, so only that comes.
    public static func preview(_ data: Data, into existing: [Profile]) throws -> Preview {
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { throw ImportError.notAProfileFile }
        guard file.glyoProfiles <= formatVersion else { throw ImportError.newerVersion(file.glyoProfiles) }
        guard !file.profiles.isEmpty else { throw ImportError.empty }
        var profiles: [Profile] = []
        for profile in file.profiles {
            guard var profile = without(profiles, in: profile) else { continue }
            profile.id = UUID()
            profiles.append(profile)
        }
        var names = Set(existing.compactMap { without(profiles, in: $0)?.name })
        var risky: [String] = []
        for i in profiles.indices {
            profiles[i].name = uniqueName(profiles[i].name, taken: names)
            names.insert(profiles[i].name)
            risky += actions(in: profiles[i]).filter(isRisky).map { "\(profiles[i].name): \($0.title)" }
        }
        return Preview(profiles: profiles, risky: risky)
    }

    /// What's left of `profile` once the others cover their part: an app, a mouse or a display has only one. Nil: nothing.
    private static func without(_ others: [Profile], in profile: Profile) -> Profile? {
        let taken = others.filter { $0.match.kind == profile.match.kind }.flatMap(\.match.ids)
        var left = profile
        left.match.ids.removeAll(where: taken.contains)
        return left.match.ids.isEmpty && !profile.match.ids.isEmpty ? nil : left
    }

    /// The profiles that lose something to what's in the file.
    public static func replaced(by preview: Preview, in existing: [Profile]) -> [Profile] {
        existing.filter { without(preview.profiles, in: $0) != $0 }
    }

    /// All of them after loading. One that replaces another takes its seat in the list and its ID.
    /// Without `keepRisky`, risky actions are removed (the trigger does nothing extra).
    public static func merging(_ preview: Preview, keepRisky: Bool, into existing: [Profile]) -> [Profile] {
        profilesToAdd(preview, keepRisky: keepRisky).reduce(existing) { all, new in
            var out = all.map { without([new], in: $0) }, new = new
            if let seat = out.firstIndex(of: nil) {
                new.id = all[seat].id
                out[seat] = new
            } else {
                out.append(new)
            }
            return out.compactMap { $0 }
        }
    }

    static func profilesToAdd(_ preview: Preview, keepRisky: Bool) -> [Profile] {
        keepRisky ? preview.profiles : preview.profiles.map(strippingRisky)
    }

    public static func isRisky(_ action: GlyoAction) -> Bool {
        switch action {
        case .appleScript, .shellCommand, .openApp, .openURL, .appleShortcut: true
        default: false
        }
    }

    static func uniqueName(_ name: String, taken: Set<String>) -> String {
        guard taken.contains(name) else { return name }
        var n = 2
        while taken.contains("\(name) \(n)") { n += 1 }
        return "\(name) \(n)"
    }

    static func actions(in profile: Profile) -> [GlyoAction] {
        var result: [GlyoAction] = []
        for b in profile.overrides.buttons {
            result += [b.click, b.doubleClick, b.hold, b.dragUp, b.dragDown, b.dragLeft, b.dragRight].compactMap { $0 }
        }
        result += (profile.overrides.chords ?? []).map(\.action)
        result += profile.ring?.allActions ?? []
        return result
    }

    static func strippingRisky(_ profile: Profile) -> Profile {
        func clean(_ a: GlyoAction?) -> GlyoAction? { a.flatMap { isRisky($0) ? nil : $0 } }
        var p = profile
        p.overrides.buttons = p.overrides.buttons.map { b in
            var b = b
            b.click = clean(b.click); b.doubleClick = clean(b.doubleClick); b.hold = clean(b.hold)
            b.dragUp = clean(b.dragUp); b.dragDown = clean(b.dragDown); b.dragLeft = clean(b.dragLeft); b.dragRight = clean(b.dragRight)
            return b
        }
        p.overrides.chords = p.overrides.chords?.filter { !isRisky($0.action) }
        if let ring = p.ring {
            p.ring = ActionRingConfig(slots: ring.slots.map { slot -> RingSlot? in
                switch slot {
                case let .action(a)?: clean(a).map(RingSlot.action)
                case let .group(g)?: .group(RingGroup(name: g.name, slots: g.slots.map(clean)))
                case let .smart(s)?: .smart(s)
                case nil: nil
                }
            }, size: ring.size, contextFirst: ring.contextFirst)
        }
        return p
    }
}
