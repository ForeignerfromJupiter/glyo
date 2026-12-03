import Foundation

/// A set of settings that applies only in one place: an app, a mouse or a display (PRD F7). It stores only what
/// it changes. Everything else falls through to the global settings, so changing one button for Figma leaves
/// Figma's scrolling exactly like everywhere else.
public struct Profile: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var match: ProfileMatch
    /// Glyo leaves every event alone while this profile applies (games, virtual machines).
    public var glyoOff: Bool
    public var overrides: ProfileOverrides
    /// This profile's own action ring. Nil = the global ring.
    public var ring: ActionRingConfig?

    public init(id: UUID = UUID(), name: String, match: ProfileMatch, glyoOff: Bool = false,
                overrides: ProfileOverrides = ProfileOverrides(), ring: ActionRingConfig? = nil) {
        self.id = id
        self.name = name
        self.match = match
        self.glyoOff = glyoOff
        self.overrides = overrides
        self.ring = ring
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        match = try c.decode(ProfileMatch.self, forKey: .match)
        // Files from before the rename (Glide, Nov 2026) call it "glideOff".
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        glyoOff = try c.decodeIfPresent(Bool.self, forKey: .glyoOff)
            ?? legacy.decodeIfPresent(Bool.self, forKey: .glideOff) ?? false
        overrides = try c.decodeIfPresent(ProfileOverrides.self, forKey: .overrides) ?? ProfileOverrides()
        ring = try c.decodeIfPresent(ActionRingConfig.self, forKey: .ring)
    }

    private enum LegacyKeys: String, CodingKey { case glideOff }

    /// True when the profile changes nothing at all (it can still turn Glyo off).
    public var changesNothing: Bool { !glyoOff && overrides.isEmpty && ring == nil }
}

/// Where a profile applies.
public struct ProfileMatch: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case app, device, display
    }

    public var kind: Kind
    /// App bundle IDs, `PointingDevice.id`s or display UUIDs. Any one of them matches.
    public var ids: [String]

    public init(kind: Kind, ids: [String]) {
        self.kind = kind
        self.ids = ids
    }

    public static func app(_ bundleIDs: String...) -> ProfileMatch { ProfileMatch(kind: .app, ids: bundleIDs) }
    public static func device(_ id: String) -> ProfileMatch { ProfileMatch(kind: .device, ids: [id]) }
    public static func display(_ uuid: String) -> ProfileMatch { ProfileMatch(kind: .display, ids: [uuid]) }

    public func matches(_ id: String?) -> Bool {
        guard let id else { return false }
        return ids.contains(id)
    }
}

/// Only the settings a profile changes. `nil` (or a missing button) means "same as the global settings".
public struct ProfileOverrides: Codable, Equatable, Sendable {
    public var scrolling: GlyoSettings.Scrolling?
    /// Per-button replacements, overlaid on the global buttons one button at a time. A binding with nothing
    /// set means "this button does only its normal job here", even if globally it has actions.
    public var buttons: [ButtonBinding]
    /// Replaces the global chords when set.
    public var chords: [ChordBinding]?
    /// Replaces what the thumb wheel does when set.
    public var thumbWheel: ThumbWheelOverride?

    public struct ThumbWheelOverride: Codable, Equatable, Hashable, Sendable {
        /// Nil = scroll sideways.
        public var layer: WheelLayer?
        public init(layer: WheelLayer?) { self.layer = layer }
    }

    public init(scrolling: GlyoSettings.Scrolling? = nil, buttons: [ButtonBinding] = [], chords: [ChordBinding]? = nil,
                thumbWheel: ThumbWheelOverride? = nil) {
        self.scrolling = scrolling
        self.buttons = buttons
        self.chords = chords
        self.thumbWheel = thumbWheel
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scrolling = try c.decodeIfPresent(GlyoSettings.Scrolling.self, forKey: .scrolling)
        buttons = try c.decodeIfPresent([ButtonBinding].self, forKey: .buttons) ?? []
        chords = try c.decodeIfPresent([ChordBinding].self, forKey: .chords)
        thumbWheel = try c.decodeIfPresent(ThumbWheelOverride.self, forKey: .thumbWheel)
    }

    public var isEmpty: Bool { scrolling == nil && buttons.isEmpty && chords == nil && thumbWheel == nil }

    public func binding(for button: Int) -> ButtonBinding? {
        buttons.first { $0.button == button }
    }

    /// Sets (or, with nil, removes) this profile's version of one button.
    public mutating func setBinding(_ binding: ButtonBinding?, for button: Int) {
        buttons.removeAll { $0.button == button }
        if let binding { buttons.append(binding); buttons.sort { $0.button < $1.button } }
    }
}

/// One place on the action ring: an action, or a group ("More") that opens a second ring with a Back button.
public enum RingSlot: Codable, Equatable, Hashable, Sendable {
    case action(GlyoAction)
    case group(RingGroup)
    /// A group that fills itself when the ring opens (what's under the pointer, windows, the clipboard...).
    case smart(SmartGroup)

    public var action: GlyoAction? {
        if case let .action(a) = self { return a }
        return nil
    }

    public var group: RingGroup? {
        if case let .group(g) = self { return g }
        return nil
    }

    public var title: String {
        switch self {
        case let .action(a): a.title
        case let .group(g): g.name
        case let .smart(s): s.title
        }
    }

    // A plain action is stored as the action itself; a group as {"group": {...}}; a smart group as {"smart": "windows"}.
    private enum Keys: String, CodingKey { case group, smart }

    public init(from decoder: Decoder) throws {
        if let c = try? decoder.container(keyedBy: Keys.self), let g = try c.decodeIfPresent(RingGroup.self, forKey: .group) {
            self = .group(g)
        } else if let c = try? decoder.container(keyedBy: Keys.self), let s = try c.decodeIfPresent(SmartGroup.self, forKey: .smart) {
            self = .smart(s)
        } else {
            self = .action(try GlyoAction(from: decoder))
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case let .action(a): try a.encode(to: encoder)
        case let .group(g):
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(g, forKey: .group)
        case let .smart(s):
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(s, forKey: .smart)
        }
    }
}

/// Ring groups whose actions come from what's happening right now (M6).
public enum SmartGroup: String, Codable, CaseIterable, Hashable, Sendable {
    /// Selected text or the link under the pointer: Copy, Search, Translate, Look Up, Ask AI, Speak...
    case underPointer
    /// Tile, maximize, centre or move the window under the pointer.
    case windows
    /// The last few things you copied (kept in memory only).
    case clipboard
    /// Running apps, with their icons.
    case apps
    /// Play, skip and volume, with the track that's playing.
    case nowPlaying

    public var title: String {
        switch self {
        case .underPointer: "Smart"
        case .windows: "Windows"
        case .clipboard: "Clipboard"
        case .apps: "Apps"
        case .nowPlaying: "Now Playing"
        }
    }
}

/// A second ring of actions, opened from a slot (the ring's "More").
public struct RingGroup: Codable, Equatable, Hashable, Sendable {
    public var name: String
    public var slots: [GlyoAction?]

    public init(name: String = "More", slots: [GlyoAction?]) {
        self.name = name
        self.slots = Array(slots.prefix(ActionRingConfig.slotRange.upperBound))
        while self.slots.count < ActionRingConfig.slotRange.lowerBound { self.slots.append(nil) }
    }
}

/// The action ring (moved into M6 from v2): actions floating around the pointer.
public struct ActionRingConfig: Codable, Equatable, Hashable, Sendable {
    public enum Size: String, Codable, CaseIterable, Sendable {
        case small, medium, large

        /// Distance from the pointer to the middle of each action, in points.
        public var radius: Double {
            switch self {
            case .small: 84
            case .medium: 108
            case .large: 136
            }
        }
    }

    public static let slotRange = 4...8

    /// 4 to 8 slots, clockwise from the top. An empty slot shows as a gap.
    public var slots: [RingSlot?]
    public var size: Size
    /// With text selected or a link under the pointer, the ring opens straight on those actions (Back returns).
    public var contextFirst: Bool

    public init(slots: [RingSlot?], size: Size = .medium, contextFirst: Bool = true) {
        self.slots = Array(slots.prefix(Self.slotRange.upperBound))
        while self.slots.count < Self.slotRange.lowerBound { self.slots.append(nil) }
        self.size = size
        self.contextFirst = contextFirst
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(slots: try c.decode([RingSlot?].self, forKey: .slots),
                  size: try c.decodeIfPresent(Size.self, forKey: .size) ?? .medium,
                  contextFirst: try c.decodeIfPresent(Bool.self, forKey: .contextFirst) ?? true)
    }

    /// Convenience: a ring of plain actions.
    public init(actions: [GlyoAction?], size: Size = .medium) {
        self.init(slots: actions.map { $0.map(RingSlot.action) }, size: size)
    }

    /// Every action on the ring, including inside groups.
    public var allActions: [GlyoAction] {
        slots.flatMap { slot -> [GlyoAction] in
            switch slot {
            case let .action(a)?: [a]
            case let .group(g)?: g.slots.compactMap { $0 }
            case .smart?, nil: []
            }
        }
    }

    /// The starting ring (revised again Nov 12, 2026, after Ashik's test): three of your apps at the top (each fans
    /// out its windows and "New window"), tab actions on the right, and a "More" fan. Every bubble either takes
    /// you somewhere or does something you can see. The app slots start empty; the app fills them from the
    /// default browser and the Dock (`seedingApps`).
    public static let `default` = ActionRingConfig(slots: [
        nil,
        nil,
        .action(.system(.newTab)),
        .action(.system(.reopenTab)),
        .action(.system(.closeTab)),
        .action(.system(.showDesktop)),
        .group(RingGroup(name: "More", slots: [
            .system(.emoji), .system(.lastApp), .media(.playPause), .system(.missionControl), .system(.lockScreen),
        ])),
        nil,
    ])

    /// Where the starting ring keeps its apps: the top, then top-right, then top-left.
    public static let appSlots = [0, 1, 7]

    /// The starting ring with its empty app slots filled (apps given as paths, best first). Any other ring,
    /// including one already filled or edited, comes back unchanged.
    /// Every app on the ring, on a bubble or inside a group, in ring order.
    public var appPaths: [String] {
        slots.flatMap { slot -> [String] in
            switch slot {
            case let .action(.openApp(path))?: [path]
            case let .group(group)?: group.slots.compactMap { if case let .openApp(path)? = $0 { path } else { nil } }
            default: []
            }
        }
    }

    /// Where `addingApp` put an app.
    public enum AppPlacement: Equatable, Sendable {
        case bubble(Int)
        /// Inside the group on this bubble (named, so Settings can say "added to Apps").
        case group(slot: Int, name: String)
        case alreadyThere
        case full
    }

    /// Puts an app on the ring (Settings → Action Ring → Add App): the first empty bubble; else a new bubble
    /// while the ring has fewer than 8; else an "Apps" group with room; else the first group with room.
    /// Nothing else moves, so the ring keeps the layout your hand knows.
    public func addingApp(_ path: String) -> (ring: ActionRingConfig, placement: AppPlacement) {
        guard !appPaths.contains(path) else { return (self, .alreadyThere) }
        var ring = self
        let app = GlyoAction.openApp(path: path)
        if let empty = ring.slots.firstIndex(where: { $0 == nil }) {
            ring.slots[empty] = .action(app)
            return (ring, .bubble(empty))
        }
        if ring.slots.count < Self.slotRange.upperBound {
            ring.slots.append(.action(app))
            return (ring, .bubble(ring.slots.count - 1))
        }
        let groups = ring.slots.indices.compactMap { i -> (Int, RingGroup)? in
            if case let .group(g)? = ring.slots[i] { (i, g) } else { nil }
        }
        let roomy = groups.filter { $0.1.slots.contains(nil) || $0.1.slots.count < Self.slotRange.upperBound }
        guard let (slot, group) = roomy.first(where: { $0.1.name == "Apps" }) ?? roomy.first else { return (self, .full) }
        var g = group
        if let gap = g.slots.firstIndex(where: { $0 == nil }) { g.slots[gap] = app } else { g.slots.append(app) }
        ring.slots[slot] = .group(g)
        return (ring, .group(slot: slot, name: g.name))
    }

    /// Takes an app off the ring, wherever it is. A bubble becomes empty; inside a group, the gap closes.
    public func removingApp(_ path: String) -> ActionRingConfig {
        var ring = self
        for i in ring.slots.indices {
            switch ring.slots[i] {
            case .action(.openApp(path))?:
                ring.slots[i] = nil
            case var .group(g)?:
                g.slots.removeAll { $0 == .openApp(path: path) }
                while g.slots.count < Self.slotRange.lowerBound { g.slots.append(nil) }
                ring.slots[i] = .group(g)
            default:
                break
            }
        }
        return ring
    }

    public func seedingApps(_ paths: [String]) -> ActionRingConfig {
        guard slots == Self.default.slots else { return self }
        var seeded = self
        for (slot, path) in zip(Self.appSlots, paths) { seeded.slots[slot] = .action(.openApp(path: path)) }
        return seeded
    }

    /// Earlier starting rings. A saved ring that still equals one of them (never edited) moves to `default`.
    public static let earlierDefaults: [ActionRingConfig] = {
        let copy = GlyoAction.keyboardShortcut(KeyShortcut(keyCode: 0x08, modifiers: 1 << 20, keyLabel: "C"))
        let paste = GlyoAction.keyboardShortcut(KeyShortcut(keyCode: 0x09, modifiers: 1 << 20, keyLabel: "V"))
        return [
            // Copy, Paste, Undo... (Nov 12, 2026, replaced the same day: "what am I copying?")
            ActionRingConfig(slots: [
                .action(.system(.copy)), .action(.system(.paste)), .action(.system(.undo)), .action(.system(.screenshot)),
                .action(.system(.missionControl)), .smart(.windows), .smart(.clipboard),
                .group(RingGroup(name: "More", slots: [
                    .media(.playPause), .system(.closeTab), .system(.newTab), .system(.reopenTab),
                    .system(.emoji), .system(.showDesktop), .system(.lastApp), .system(.lockScreen),
                ])),
            ]),
            ActionRingConfig(slots: [
                .action(.system(.missionControl)), .action(copy), .action(.system(.appExpose)), .action(paste),
                .action(.media(.playPause)), .action(.system(.spotlight)), .action(.system(.siri)),
                .group(RingGroup(name: "More", slots: [
                    .system(.screenshot), .system(.showDesktop), .system(.launchpad), .system(.lookUp),
                    .media(.mute), .system(.spaceLeft), .system(.spaceRight),
                ])),
            ]),
            ActionRingConfig(slots: [
                .action(.system(.missionControl)), .action(copy), .smart(.windows), .action(paste),
                .smart(.nowPlaying), .smart(.clipboard), .action(.system(.spotlight)),
                .group(RingGroup(name: "More", slots: [
                    .system(.siri), .system(.appExpose),
                    .system(.screenshot), .system(.showDesktop), .system(.launchpad), .system(.lookUp),
                    .system(.spaceLeft), .system(.spaceRight),
                ])),
            ]),
        ]
    }()

    /// This ring, or the current default if it's an untouched earlier default (size and options kept).
    public var upgradingEarlierDefault: ActionRingConfig {
        guard Self.earlierDefaults.contains(where: { $0.slots == slots }) else { return self }
        var upgraded = self
        upgraded.slots = Self.default.slots
        return upgraded
    }
}
