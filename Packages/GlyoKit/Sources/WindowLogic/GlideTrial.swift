import GlyoModel

/// Two ways a page can glide to a stop, felt without knowing which is which.
public struct GlideTrial: Equatable, Sendable {
    public enum Side: String, CaseIterable, Sendable { case a = "A", b = "B" }

    private let aIsClassic: Bool
    public var side = Side.a { didSet { felt.insert(side) } }
    private var felt: Set<Side> = [.a]
    /// What was kept, and what it turned out to be. Nil: still trying.
    public private(set) var result: String?

    public init(aIsClassic: Bool = .random()) { self.aIsClassic = aIsClassic }

    public var feeling: GlideCurve { (side == .a) == aIsClassic ? .classic : .trackpad }
    public var canKeep: Bool { felt.count == 2 }

    /// True: what was kept is taken back, so both are there to feel again.
    public mutating func undone(_ change: SettingChange) -> Bool {
        guard result != nil, case .glide = change.after else { return false }
        result = nil
        return true
    }

    /// For every app, also where an app has scrolling of its own.
    public mutating func keep(in s: GlyoSettings) -> SettingChange {
        let curve = feeling, does = curve == .classic ? "drifts to a slow stop" : "slows down like a trackpad"
        result = "You kept \(side.rawValue). It \(does)" + (s.scrolling.glideCurve == curve ? ", and that’s what you had." : ".")
        let new = s.withGlideCurve(curve)
        return SettingChange(text: "The glide now \(does)", before: .glide(s.scrolling, s.profiles), after: .glide(new.scrolling, new.profiles))
    }

    /// Why A and B would feel the same now.
    public static func obstacle(_ s: GlyoSettings, isSmooth: Bool) -> String? {
        if !isSmooth { return "A and B differ in how the page glides, and Glyo doesn’t smooth this mouse’s wheel." }
        return s.scrolling.tuning.momentum ? nil : "A and B differ in how the page glides, and your page stops at once. Turn on Glide first."
    }
}

/// The glide that's being tried right now, and which window is trying it.
public struct GlideOnTrial: Equatable, Sendable {
    public enum Place: Sendable { case settings, window }
    public private(set) var curve: GlideCurve?
    public private(set) var place: Place?

    public init() {}

    /// Nil ends it, but only for the window that began it.
    public mutating func feel(_ new: GlideCurve?, in from: Place) {
        guard new != nil || place == from else { return }
        curve = new
        place = new == nil ? nil : from
    }
}
