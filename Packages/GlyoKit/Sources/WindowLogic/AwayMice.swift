import Foundation
import GlyoModel
import Profiles

/// A mouse that isn't connected now, and what Glyo keeps for it. It may only sleep or be switched off, so nothing here
/// ever goes by itself.
public struct AwayMouse: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// "Its speed and its sensor. Glyo is off for it."
    public let detail: String

    /// Every mouse with something of its own that isn't connected, by name.
    /// - Parameters:
    ///   - connected: the mice Glyo sees now, also the ones that sleep.
    ///   - model: what a mouse without a name of its own is called, found by its ID.
    public static func all(in s: GlyoSettings, connected: Set<String>, model: (String) -> String?) -> [AwayMouse] {
        let places = s.profiles.filter { $0.match.kind == .device }
        let ids = Set(s.devices.keys).union(MouseSwitch.chosenOff(in: s)).union(places.flatMap(\.match.ids)).subtracting(connected)
        return ids.compactMap { id -> AwayMouse? in
            let saved = KeptForMouse(id, in: s)
            guard !saved.isNothing else { return nil }
            let own = places.first { $0.match.ids == [id] }?.name
            let name = s.devices[id]?.nickname ?? (own.flatMap { $0.isEmpty ? nil : $0 }) ?? model(id) ?? noName
            return AwayMouse(id: id, name: name, detail: words(id, in: s))
        }
        .sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }

    private static let noName = "A mouse without a name"
    /// In the middle of a sentence.
    public var called: String { name == Self.noName ? "a mouse without a name" : "the \(name)" }

    private static func words(_ id: String, in s: GlyoSettings) -> String {
        let device = s.deviceSettings(for: id), inside = device.logitech ?? LogitechSettings()
        var all: [String] = []
        if device.nickname != nil || device.maker != nil { all.append("name") }
        if inside.dpi != nil || inside.reportRateMs != nil { all.append("sensor") }
        if device.pointer != nil { all.append("pointer speed") }
        var wheel = inside
        (wheel.dpi, wheel.reportRateMs) = (nil, nil)
        if !wheel.isEmpty || !device.smoothScrolling || device.reverseVertical || device.reverseHorizontal { all.append("wheel") }
        for profile in s.profiles where profile.match.kind == .device && profile.match.ids.contains(id) {
            let own = profile.overrides
            if own.scrolling != nil, !all.contains("scrolling") { all.append("scrolling") }
            if !own.buttons.isEmpty || own.chords != nil, !all.contains("buttons") { all.append("buttons") }
            if own.thumbWheel != nil, !all.contains("thumb wheel") { all.append("thumb wheel") }
            if profile.ring != nil, !all.contains("ring") { all.append("ring") }
        }
        let its = all.count < 2 ? all.first : all.dropLast().joined(separator: ", ") + " and " + all.last!
        let off = MouseSwitch.chosenOff(in: s).contains(id) ? "Glyo is off for it" : nil
        return [its.map { "Its \($0)" }, off].compactMap { $0 }.joined(separator: ". ")
    }
}

/// Everything that's only for one mouse, to take away and to bring back.
struct KeptForMouse: Equatable, Sendable {
    struct Place: Equatable, Sendable {
        let id: UUID
        /// Nil: there is none.
        var profile: Profile?
        /// Where it stood in the list.
        let at: Int
    }

    var device: DeviceScrollSettings?
    var isOff: Bool
    /// Its changes of its own. 1.0.5 could keep one for two mice: then it stays for the other.
    var places: [Place]

    init(_ id: String, in s: GlyoSettings) {
        device = s.devices[id]
        isOff = s.offMice.contains(id)
        places = s.profiles.enumerated().compactMap { at, p in p.match.kind == .device && p.match.ids.contains(id) ? Place(id: p.id, profile: p, at: at) : nil }
    }

    var isNothing: Bool { device == nil && !isOff && places.isEmpty }

    func without(_ id: String) -> KeptForMouse {
        var next = self
        next.device = nil
        next.isOff = false
        for i in places.indices {
            var rest = places[i].profile
            rest?.match.ids.removeAll { $0 == id }
            next.places[i].profile = rest?.match.ids.isEmpty == true ? nil : rest
        }
        return next
    }

    func write(_ id: String, to s: inout GlyoSettings) {
        s.devices[id] = device
        if isOff { s.offMice.insert(id) } else { s.offMice.remove(id) }
        for place in places {
            if let i = s.profiles.firstIndex(where: { $0.id == place.id }) {
                if let p = place.profile { s.profiles[i] = p } else { s.profiles.remove(at: i) }
            } else if let p = place.profile {
                s.profiles.insert(p, at: min(place.at, s.profiles.count))
            }
        }
    }

    /// Nobody changed any of it since.
    func isIn(_ s: GlyoSettings, _ id: String) -> Bool {
        s.devices[id] == device && s.offMice.contains(id) == isOff && places.allSatisfy { place in s.profiles.first { $0.id == place.id } == place.profile }
    }
}

extension SettingChange {
    /// Nil when there's nothing to forget.
    public static func forgetting(_ mouse: AwayMouse, in s: GlyoSettings) -> SettingChange? {
        let kept = KeptForMouse(mouse.id, in: s)
        guard !kept.isNothing else { return nil }
        return SettingChange(text: "Forgot \(mouse.called)", before: .mouse(mouse.id, kept), after: .mouse(mouse.id, kept.without(mouse.id)))
    }
}
