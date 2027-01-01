import Foundation

/// How the pointer looks: an arrow of Glyo's, its size, and what's drawn around it. One for the whole Mac: the
/// pointer on screen belongs to every mouse and every app. All of it is off until somebody picks something.
public struct PointerLook: Codable, Equatable, Sendable {
    /// Nil: the Mac's own pointers.
    public var arrow: PointerArrow?
    /// Only for Glyo's arrows. The Mac's own take theirs from System Settings.
    public var size: PointerSize
    public var effects: Set<PointerEffect>
    public var spotlight: SpotlightSize

    public init(arrow: PointerArrow? = nil, size: PointerSize = .usual, effects: Set<PointerEffect> = [], spotlight: SpotlightSize = .medium) {
        (self.arrow, self.size, self.effects, self.spotlight) = (arrow, size, effects, spotlight)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        arrow = try c.decodeIfPresent(PointerArrow.self, forKey: .arrow)
        size = try c.decodeIfPresent(PointerSize.self, forKey: .size) ?? .usual
        effects = try c.decodeIfPresent(Set<PointerEffect>.self, forKey: .effects) ?? []
        spotlight = try c.decodeIfPresent(SpotlightSize.self, forKey: .spotlight) ?? .medium
        // A file written by hand can have both.
        if effects.isSuperset(of: PointerEffect.fillsTheScreen) { effects.remove(.lines) }
    }

    /// The Mac's own pointer with nothing around it.
    public var isPlain: Bool { arrow == nil && effects.isEmpty }

    /// The light of Glow is part of the arrow's own picture. Around the Mac's own arrow it's drawn apart.
    public var glowsInPicture: Bool { arrow != nil && effects.contains(.glow) }

    /// What's drawn over the screen, apart from the pointer's own picture.
    public var drawn: Set<PointerEffect> { arrow == nil ? effects : effects.subtracting([.glow]) }

    /// Turns one on or off. They all go together, but only one of the two that fill the screen can be on.
    public func toggling(_ effect: PointerEffect) -> PointerLook {
        var look = self
        if look.effects.remove(effect) != nil { return look }
        if PointerEffect.fillsTheScreen.contains(effect) { look.effects.subtract(PointerEffect.fillsTheScreen) }
        look.effects.insert(effect)
        return look
    }
}

public enum PointerArrow: String, Codable, CaseIterable, Sendable {
    case ink, paper, fold, pebble, glass, signal
}

public enum PointerSize: String, Codable, CaseIterable, Sendable {
    case usual, large, extraLarge

    /// Times the usual size. Box and tip grow, the pictures stay.
    public var scale: Double { switch self { case .usual: 1; case .large: 1.6; case .extraLarge: 2.4 } }
}

public enum PointerEffect: String, Codable, CaseIterable, Sendable {
    case thread, clicks, scroll, glow, spotlight, lines

    static let fillsTheScreen: Set<PointerEffect> = [.spotlight, .lines]
}

public enum SpotlightSize: String, Codable, CaseIterable, Sendable {
    case small, medium, wide

    public var radius: Double { switch self { case .small: 110; case .medium: 160; case .wide: 230 } }
}
