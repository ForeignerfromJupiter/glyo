import Foundation
import GlyoModel
import Profiles

/// A mouse that isn't connected now, and what Glyo keeps for it. It may only sleep or be switched off, so nothing here
/// ever goes by itself.
///
/// Glyo knows a mouse by the port its cable or receiver is in, and by its Bluetooth address (`DeviceAssembler.groupingKey`).
/// So the one in your hand can have things saved under another ID.
public struct AwayMouse: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// "Its speed and its sensor. Glyo is off for it."
    public let detail: String
    /// One like it is connected. It may be the same one, in another port or on another Bluetooth channel.
    public let mayBeConnected: Bool

    /// A mouse Glyo sees now, also one that sleeps, or a receiver.
    public struct Connected: Equatable, Sendable {
        let id: String
        /// "MX Master 3S", if Glyo knows it.
        let model: String?
        /// It's on a receiver Glyo hasn't read to the end, or can't. More mice may be on that one.
        let isReading: Bool
        public init(id: String, model: String? = nil, isReading: Bool = false) { (self.id, self.model, self.isReading) = (id, model, isReading) }
    }

    /// What an ID says about a mouse that isn't there.
    public struct About: Sendable {
        let name: String?
        /// You showed Glyo the buttons of this model in setup.
        let isTaught: Bool
        public init(name: String?, isTaught: Bool) { (self.name, self.isTaught) = (name, isTaught) }
    }

    /// Every mouse with something of its own that isn't connected, by name.
    public static func all(in s: GlyoSettings, connected: [Connected], about: (String) -> About) -> [AwayMouse] {
        let places = s.profiles.filter { $0.match.kind == .device }, here = connected.map { (mouse: $0, place: MousePlace($0.id)) }
        let ids = Set(s.devices.keys).union(MouseSwitch.chosenOff(in: s)).union(places.flatMap(\.match.ids)).subtracting(connected.map(\.id))
        return ids.compactMap { id -> AwayMouse? in
            let place = MousePlace(id)
            guard !here.contains(where: { $0.mouse.isReading && $0.place.port == place.port }) else { return nil }
            let saved = words(id, in: s)
            guard !saved.isEmpty else { return nil }
            let about = about(id), own = places.first { $0.match.ids == [id] }?.name
            let name = s.devices[id]?.nickname ?? (own.flatMap { $0.isEmpty ? nil : $0 }) ?? about.name ?? noName
            let isLikeOneHere = here.contains {
                (about.name != nil && $0.mouse.model == about.name)
                    || (place.kind != nil && $0.place.kind == place.kind && $0.place.port != place.port && ($0.mouse.isReading || $0.place.slot == place.slot))
            }
            return AwayMouse(id: id, name: name, detail: saved + (about.isTaught ? ". What you taught Glyo about its buttons stays" : ""), mayBeConnected: isLikeOneHere)
        }
        .sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }

    /// What the list shows while it's open. A mouse you forget keeps its row, so nothing moves under the pointer.
    /// - Parameter shown: what was there when it opened.
    public static func rows(_ shown: [AwayMouse], now: [AwayMouse], in s: GlyoSettings) -> [(mouse: AwayMouse, isForgotten: Bool)] {
        let kept = shown.compactMap { old -> (mouse: AwayMouse, isForgotten: Bool)? in
            if let same = now.first(where: { $0.id == old.id }) { return (same, false) }
            // Still saved: it's connected again.
            return KeptForMouse(old.id, in: s).isNothing ? (old, true) : nil
        }
        return kept + now.filter { new in !shown.contains { $0.id == new.id } }.map { ($0, false) }
    }

    public static func title(_ all: [AwayMouse]) -> String {
        !all.isEmpty && all.allSatisfy(\.mayBeConnected) ? "Saved for another port" : "Mice that aren’t connected"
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

/// The parts of a mouse's ID: "USB-046d-c53f-02100000-slot1".
private struct MousePlace {
    /// How it's connected, and the numbers of the mouse or its receiver: "USB-046d-c53f". Nil for an ID of another kind.
    var kind: String?
    /// The same with the port or the address: where the mouse or its receiver is.
    var port: String
    var slot: String?

    init(_ id: String) {
        port = id
        if let at = id.range(of: "-slot[0-9]+$", options: .regularExpression) { (port, slot) = (String(id[..<at.lowerBound]), String(id[at])) }
        if let at = port.range(of: "-[0-9a-f]{4}-[0-9a-f]{4}-", options: .regularExpression) { kind = String(port[..<at.upperBound]) }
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
    /// You answered "Do This Later" when Glyo offered to set it up.
    var isForLater: Bool
    /// Its changes of its own. 1.0.5 could keep one for two mice: then it stays for the other.
    var places: [Place]

    init(_ id: String, in s: GlyoSettings) {
        device = s.devices[id]
        isOff = s.offMice.contains(id)
        isForLater = s.setupDeclined.contains(id)
        places = s.profiles.enumerated().compactMap { at, p in p.match.kind == .device && p.match.ids.contains(id) ? Place(id: p.id, profile: p, at: at) : nil }
    }

    var isNothing: Bool { device == nil && !isOff && places.isEmpty }

    func without(_ id: String) -> KeptForMouse {
        var next = self
        next.device = nil
        next.isOff = false
        next.isForLater = false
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
        if isForLater { s.setupDeclined.insert(id) } else { s.setupDeclined.remove(id) }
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
        s.devices[id] == device && s.offMice.contains(id) == isOff && s.setupDeclined.contains(id) == isForLater && places.allSatisfy { place in s.profiles.first { $0.id == place.id } == place.profile }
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
