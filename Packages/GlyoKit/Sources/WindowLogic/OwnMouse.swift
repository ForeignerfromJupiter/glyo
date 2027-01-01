import GlyoModel
import Profiles

/// The mouse in the picture can have settings of its own, and those win over every app and over one app. Then what a page
/// shows and changes for all mice isn't what this one does. `ProfileResolver` alone knows what wins; this asks it.
extension Scope {
    /// What this mouse does in the place that's picked.
    public func real(on deviceID: String) -> GlyoSettings {
        let found = resolved(settings, on: deviceID)
        var s = found.settings
        s.ring = found.ring
        return s
    }

    /// Glyo does nothing there, for this mouse and any other. A mouse that's off itself is `MouseSwitch`'s.
    public func isOff(on deviceID: String) -> Bool { resolved(settings, on: deviceID).glyoOff }

    private func resolved(_ s: GlyoSettings, on deviceID: String) -> ResolvedSettings {
        var place = ProfileContext(device: deviceID)
        switch target {
        case .every: break
        case let .mouse(id, _): place.device = id
        case .profile:
            let id = profile?.match.ids.first
            switch kind { case .app: place.app = id; case .display: place.display = id; default: place.device = id ?? deviceID }
        }
        return ProfileResolver.resolve(s, place)
    }

    /// What this page shows of it isn't what the mouse does, or changing it here doesn't reach the mouse.
    public func isKept(_ thing: Thing, by deviceID: String) -> Bool {
        kind != .device && (!Self.same(thing, seen, real(on: deviceID)) || !reaches(thing, deviceID))
    }

    private static func same(_ thing: Thing, _ a: GlyoSettings, _ b: GlyoSettings) -> Bool {
        switch thing {
        case .scrolling: a.scrolling == b.scrolling
        case .thumbWheel: a.thumbWheel == b.thumbWheel
        case .ring: a.ring == b.ring
        case let .button(n): a.binding(for: n) == b.binding(for: n) && jobs(a.chords, with: n) == jobs(b.chords, with: n)
        }
    }

    /// Sets something else here, on paper, and looks whether the mouse would do it.
    private func reaches(_ thing: Thing, _ deviceID: String) -> Bool {
        let now = real(on: deviceID), odd = GlyoAction.shellCommand("\0")
        func lands(_ change: (inout GlyoSettings, inout Profile) -> Void) -> Bool {
            var s = settings, own = profile ?? Profile(name: "", match: .app())
            change(&s, &own)
            if !isEvery, let i = s.profiles.firstIndex(where: { $0.id == own.id }) { s.profiles[i] = own }
            var seen = resolved(s, on: deviceID).settings
            seen.ring = resolved(s, on: deviceID).ring
            return !Self.same(thing, seen, now)
        }
        let every = isEvery
        switch thing {
        case .scrolling:
            var new = now.scrolling
            new.tuning.speed += 1
            return lands { if every { $0.scrolling = new } else { $1.overrides.scrolling = new } }
        case .thumbWheel:
            let new = WheelLayer.allCases.first { $0 != now.thumbWheel }
            return lands { if every { $0.thumbWheel = new } else { $1.overrides.thumbWheel = .init(layer: new) } }
        case .ring:
            var new = now.ring
            new.slots = [.action(odd)]
            return lands { if every { $0.ring = new } else { $1.ring = new } }
        case let .button(n):
            let new = ButtonBinding(button: n, click: odd), pair = [ChordBinding(n, n + 1, action: odd)]
            guard lands({ if every { $0.buttons = $0.buttons.filter { $0.button != n } + [new] } else { $1.overrides.setBinding(new, for: n) } }) else { return false }
            // Pressed with another button it has no job anywhere, so nothing is missing.
            return Self.jobs(now.chords + seen.chords, with: n).isEmpty || lands { if every { $0.chords = pair } else { $1.overrides.chords = pair } }
        }
    }

    /// - Parameter button: its name, where the page is about more than one.
    /// - Returns: nil when this mouse does what the page says, and follows what's changed there.
    public func mouseNote(_ thing: Thing, by deviceID: String, named mouse: String, button: String? = nil) -> Note? {
        guard isKept(thing, by: deviceID) else { return nil }
        let what = switch thing {
        case .scrolling: "its own scrolling"
        case .thumbWheel: "its own job for turning this wheel"
        case .ring: "its own ring"
        case .button: "its own jobs for \(button ?? "this button")"
        }
        let text = reaches(thing, deviceID) ? "This is what your other mice do. Change it here, and it works on this one too."
            : "What you change here works \(kind == .app ? "in \(name) " : "")on your other mice, not on this one."
        return Note(title: "The \(mouse) has \(what)", text: text)
    }
}
