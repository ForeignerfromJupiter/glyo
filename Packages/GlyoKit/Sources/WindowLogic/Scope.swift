import Foundation
import GlyoModel
import Profiles

/// Where the window's pages look and write: every app, or one app, one display or one mouse with changes of its own.
///
/// A page never knows. It reads `seen`, makes its change as if it were for every app, and `placing` sends that change
/// to this place. What can't be different per place (videos, a mouse's own sensor) passes through as it is.
public struct Scope: Equatable, Sendable {
    public enum Target: Hashable, Sendable {
        case every
        case profile(UUID)
        /// One mouse, in every app. It gets a place of its own with the first change.
        case mouse(String, name: String)
    }

    public let settings: GlyoSettings
    public let target: Target
    /// Nil for every app, and for a mouse that has nothing of its own yet.
    public let profile: Profile?
    /// This mouse's place a moment ago, in the same drag: it's the same one when it comes back.
    private let was: Was?
    private struct Was: Equatable { let id: UUID, profile: Profile?, at: Int }

    public init(_ settings: GlyoSettings, _ target: Target) { self.init(settings, target, after: nil) }

    init(_ settings: GlyoSettings, _ target: Target, after earlier: SettingChange?) {
        self.settings = settings
        self.target = target
        if case let .profile(id, before, at)? = earlier?.before { was = Was(id: id, profile: before, at: at) } else { was = nil }
        profile = switch target {
        case .every: nil
        case let .profile(id): settings.profiles.first { $0.id == id }
        case let .mouse(id, _): settings.profiles.first { $0.match.kind == .device && $0.match.matches(id) }
        }
    }

    /// Nil: every app.
    public var kind: ProfileMatch.Kind? { if case .mouse = target { .device } else { profile?.match.kind } }
    public var isEvery: Bool { kind == nil }
    /// Glyo is off in this app or on this display. Whether it's off for one mouse, `MouseSwitch` says.
    public var isOff: Bool { kind != .device && profile?.glyoOff == true }
    /// The app it's about, for its icon.
    public var appID: String? { kind == .app ? profile?.match.ids.first : nil }

    /// The settings with this place's own laid over them.
    public var seen: GlyoSettings {
        guard let profile else { return settings }
        var s = settings
        ProfileResolver.apply(profile.overrides, to: &s)
        if let ring = profile.ring { s.ring = ring }
        return s
    }

    // MARK: In words

    /// A mouse may have got a name of your own since it was picked.
    public var name: String { if case let .mouse(id, name) = target { settings.deviceSettings(for: id).nickname ?? name } else { profile?.name ?? "" } }

    /// "in Figma", "on the G304".
    public var inPlace: String {
        switch kind {
        case nil: "in every app"
        case .app: "in \(name)"
        case .device: "on the \(name)"
        case .display: "on \(name)"
        }
    }

    public var onlyHere: String { "Only \(inPlace)" }

    public var sameAs: String {
        switch kind {
        case .device: "Same on every mouse"
        case .display: "Same on every display"
        default: "Same as in every app"
        }
    }

    private var everywhere: String { switch kind { case .device: "on every mouse"; case .display: "on every display"; default: "in every app" } }
    private var everywhereElse: String { switch kind { case .device: "On every other mouse"; case .display: "On every other display"; default: "In every other app" } }
    /// The one that keeps its own: "Figma", "the G304".
    private var keeper: String { kind == .device ? "the \(name)" : name }
    /// At the start of a sentence: "The G304".
    public var keeperName: String { ButtonWords.capital(keeper) }
    /// "app", as in "Can’t be different per app".
    public var per: String { switch kind { case .device: "mouse"; case .display: "display"; default: "app" } }

    // MARK: What's different here

    public var ownsScrolling: Bool { profile?.overrides.scrolling != nil }
    public var ownsThumbWheel: Bool { profile?.overrides.thumbWheel != nil }
    public var ownsRing: Bool { profile?.ring != nil }

    /// Whether a word of a sentence is this place's own.
    public func owns(_ word: WindowWord, openers: [Int] = []) -> Bool {
        switch word {
        case .fastSpin, .flickEnd, .smallKey, .bigKey, .sidewaysKey: ownsScrolling
        case .ringWay, .ringButton: openers.first.map { owns(button: $0, .press) } ?? takesRingButton
        case .ringWay2, .ringButton2: openers.dropFirst().first.map { owns(button: $0, .press) } ?? false
        case .ringCount, .ringSize, .ringContext, .groupCount, .ringOwn: ownsRing
        default: false
        }
    }

    /// No button opens the ring here, because the one that does in every app has another job.
    private var takesRingButton: Bool {
        profile?.overrides.buttons.contains { let b = settings.binding(for: $0.button); return b.click == .actionRing || b.hold == .actionRing } ?? false
    }

    /// Only this can be different here. The rest is plain text while this place is picked.
    public func canChange(_ place: WindowPlace) -> Bool { isEvery || place == .everyApp || (place == .thisMouse && kind == .device) }

    /// Anything about this button.
    public func owns(button n: Int) -> Bool { owns(button: n, .press) || owns(button: n, .together) }

    /// What a button does alone is kept as a whole. What it does together with another one is kept apart from that.
    public func owns(button n: Int, _ way: ButtonJob.Way) -> Bool {
        guard let own = profile?.overrides else { return false }
        if way != .together { return own.binding(for: n) != nil }
        return own.chords.map { Self.jobs($0, with: n) != Self.jobs(settings.chords, with: n) } ?? false
    }

    static func jobs(_ chords: [ChordBinding], with n: Int) -> Set<ChordBinding> { Set(chords.filter { $0.buttons.contains(n) }) }

    /// "2 changes", on its button at the bottom.
    public var changes: Int {
        guard let profile else { return 0 }
        let own = profile.overrides
        let together = own.chords.map { Set($0) != Set(settings.chords) } ?? false
        return (ownsScrolling ? 1 : 0) + own.buttons.count + (together ? 1 : 0) + (ownsThumbWheel ? 1 : 0) + (ownsRing ? 1 : 0)
    }

    // MARK: Changing it

    /// The same change, in this place only.
    public func placing(_ change: SettingChange) -> SettingChange {
        guard !isEvery else { return change }
        var next = profile ?? empty
        switch change.after {
        case let .scrolling(v): next.overrides.scrolling = v == settings.scrolling ? nil : v
        case let .ring(v): next.ring = v == settings.ring ? nil : v
        case let .thumbWheel(layer, seeks):
            guard case .thumbWheel(layer, _) = change.before else {
                next.overrides.thumbWheel = layer == settings.thumbWheel ? nil : .init(layer: layer)
                break
            }
            // Only the video part, which is the same everywhere. The page showed this place's own job beside it.
            var video = change
            video.before = .thumbWheel(settings.thumbWheel, seeks: settings.mediaSeek)
            video.after = .thumbWheel(settings.thumbWheel, seeks: seeks)
            return video
        case let .buttons(v):
            let was = seen
            var now = was
            v.write(to: &now)
            for n in v.bindings.keys {
                let b = now.binding(for: n)
                next.overrides.setBinding(b == settings.binding(for: n) ? nil : b, for: n)
            }
            if now.chords != was.chords { next.overrides.chords = now.chords == settings.chords ? nil : now.chords }
        case .device, .video, .pointer, .name, .maker, .logitech, .profile, .profiles, .glide, .offMice, .look, .mouse: return change
        }
        return putting(next, text: "\(change.text), \(inPlace)")
    }

    private var empty: Profile {
        guard case let .mouse(id, name) = target else { return Profile(name: "", match: .app()) }
        return was?.profile ?? Profile(id: was?.id ?? UUID(), name: name, match: .device(id))
    }

    /// A place for one mouse goes again when nothing is left in it, so it comes and goes with what's different.
    private func putting(_ next: Profile?, text: String) -> SettingChange {
        let id = (profile ?? next)?.id ?? UUID(), at = settings.profiles.firstIndex { $0.id == id } ?? was?.at ?? settings.profiles.count
        var next = next
        if case .mouse = target, next?.changesNothing == true { next = nil }
        return SettingChange(text: text, before: .profile(id, profile, at: at), after: .profile(id, next, at: at))
    }

    public enum Thing: Equatable, Sendable { case scrolling, button(Int), thumbWheel, ring }

    /// "Same as Every App Again". Nil when it is already.
    public func sameAgain(_ thing: Thing, button name: String? = nil) -> SettingChange? {
        guard var next = profile else { return nil }
        let what: String
        switch thing {
        case .scrolling:
            next.overrides.scrolling = nil
            what = "Scrolling"
        case let .button(n):
            next.overrides.setBinding(nil, for: n)
            if let own = next.overrides.chords {
                let new = own.filter { !$0.buttons.contains(n) } + settings.chords.filter { $0.buttons.contains(n) }
                next.overrides.chords = Set(new) == Set(settings.chords) ? nil : new
            }
            what = ButtonWords.capital(name ?? ButtonJobs.buttonName(n))
        case .thumbWheel:
            next.overrides.thumbWheel = nil
            what = "The thumb wheel"
        case .ring:
            next.ring = nil
            what = "The ring"
        }
        guard next != profile else { return nil }
        return putting(next, text: "\(what) is the same \(kind == .app ? "as " : "")\(everywhere) again")
    }

    /// The ring's first choice: "the same ring as every app", or "its own ring", which begins as a copy.
    public func ownRing(_ own: Bool) -> SettingChange? {
        guard !isEvery, own != ownsRing else { return nil }
        if !own { return sameAgain(.ring) }
        var next = profile ?? empty
        next.ring = settings.ring
        return putting(next, text: "\(keeperName) now has its own ring")
    }

    public func turningOff(_ off: Bool) -> SettingChange? {
        guard var next = profile, next.glyoOff != off else { return nil }
        next.glyoOff = off
        return putting(next, text: "Glyo is \(off ? "off" : "on again") \(inPlace)")
    }

    /// Nil when there's nothing to forget. A mouse that 1.0.5 turned off in its profile stays off: that's no change of how it works.
    public func forgetting() -> SettingChange? {
        guard let profile else { return nil }
        let same = "\(keeperName) is the same as every \(per) again"
        guard kind == .device, profile.glyoOff else { return putting(nil, text: same) }
        let left = Profile(id: profile.id, name: profile.name, match: profile.match, glyoOff: true)
        return left == profile ? nil : putting(left, text: same + ", and still off")
    }

    /// Nil when it's there already.
    public static func adding(_ match: ProfileMatch, name: String, to s: GlyoSettings) -> (change: SettingChange, id: UUID)? {
        guard let id = match.ids.first, !id.isEmpty, !s.profiles.contains(where: { $0.match.kind == match.kind && $0.match.matches(id) }) else { return nil }
        let new = Profile(name: name, match: match)
        return (SettingChange(text: "\(name) can be different now", before: .profile(new.id, nil, at: s.profiles.count), after: .profile(new.id, new, at: s.profiles.count)), new.id)
    }

    // MARK: What a page says about it

    public struct Note: Equatable, Sendable {
        public var title: String
        public var text: String

        public init(title: String, text: String) { (self.title, self.text) = (title, text) }
    }

    public var sameAgainTitle: String { switch kind { case .device: "Same on Every Mouse Again"; case .display: "Same on Every Display Again"; default: "Same as Every App Again" } }

    private func own(_ what: String, _ elsewhere: String, keeps: String) -> Note {
        Note(title: "\(ButtonWords.capital(inPlace)), \(what) is its own", text: "\(everywhereElse) \(elsewhere). If you change it there, \(keeper) keeps \(keeps).")
    }

    /// Nil while the button does the same as everywhere.
    public func ownNote(button n: Int, parts: [MousePart]) -> Note? {
        let alone = owns(button: n, .press), together = owns(button: n, .together), isShared = !Self.jobs(seen.chords + settings.chords, with: n).isEmpty
        let same = "the same \(kind == .app ? "as " : "")\(everywhere)"
        if !alone, !together {
            // All pairs are one list, so one that differs keeps the rest as they are.
            guard profile?.overrides.chords != nil, isShared else { return nil }
            return Note(title: "\(ButtonWords.capital(inPlace)), two buttons together stay as they are",
                        text: "They do \(same) now. If you change it there, \(keeper) keeps what’s above, because another pair is different there.")
        }
        var rows = ButtonWords(settings: settings, parts: parts).rows(n)
        if !alone {
            let pairs = rows.filter { $0.way == .together }
            let does = pairs.isEmpty ? "it has no such job" : "it’s " + pairs.map { "\($0.what) \(Self.small($0.how))" }.joined(separator: ", and ")
            return Note(title: "\(ButtonWords.capital(inPlace)), what this button does together with another one is its own",
                        text: "\(everywhereElse) \(does). If you change it there, \(keeper) keeps it. What it does alone is \(same).")
        }
        if !together { rows.removeAll { $0.way == .together } }
        let press = rows[0], others = rows.dropFirst()
        let first = if press.byGlyo {
            press.action == .actionRing || press.action == .logitech(.toggleWheelMode) ? "it \(Self.small(press.what))" : "it’s \(press.what)"
        } else {
            switch press.what {
            case "Nothing": "a press does nothing"
            case "Middle click": "it’s a middle click"
            case "As the mouse came": "it works as the mouse came"
            default: "it \(Self.small(press.what))"
            }
        }
        let more = switch others.count {
        case 0: ""
        case 1: ", and \(Self.small(others.first!.how)) for \(others.first!.what)"
        default: ", and \(others.count) more jobs"
        }
        if !together, isShared {
            return Note(title: "\(ButtonWords.capital(inPlace)), what this button does alone is its own",
                        text: "\(everywhereElse) \(first)\(more). If you change it there, \(keeper) keeps it. Together with another button it’s \(same).")
        }
        return own("this whole button", first + more, keeps: "the jobs above")
    }

    public var scrollingNote: Note? {
        guard ownsScrolling else { return nil }
        let s = settings.scrolling, kind = s.preset == .noGlide ? "without glide" : s.preset.displayName
        return own("scrolling", "it’s \(kind)\(s.matchesPreset ? "" : ", with your own changes")", keeps: "what’s above")
    }

    public var thumbNote: Note? {
        guard ownsThumbWheel else { return nil }
        return own("turning it", "it \(Self.small(PartSummary.turning(settings.thumbWheel ?? .horizontalScroll)))", keeps: "the job above")
    }

    /// The same for a thumb that rests on the small wheel.
    public func restingNote(button n: Int) -> Note? {
        guard owns(button: n, .scroll) else { return nil }
        let layer = settings.binding(for: n).wheelLayer
        return own("resting on it", layer.map { "it \(Self.small(PartSummary.turning($0)))" } ?? "it has no job", keeps: "the job above")
    }

    private static func small(_ text: String) -> String { text.prefix(1).lowercased() + text.dropFirst() }
}

/// Which places stand in the bottom line. Up to five all do, without their names once there are more than two. From six
/// on, four do and the rest are behind "2 more". The picked one always stands there.
public struct PlaceRow: Equatable, Sendable {
    public var shown: [Int]
    public var hidden: [Int]
    /// False: only the picked one says its name.
    public var namesAll: Bool

    init(shown: [Int], hidden: [Int], namesAll: Bool) {
        self.shown = shown
        self.hidden = hidden
        self.namesAll = namesAll
    }

    public init(count: Int, picked: Int?) {
        let all = Array(0..<count)
        guard count > 5 else { self.init(shown: all, hidden: [], namesAll: count < 3); return }
        var shown = Array(all.prefix(4))
        if let picked, picked > 3 { shown[3] = picked }
        self.init(shown: shown, hidden: all.filter { !shown.contains($0) }, namesAll: false)
    }
}

/// What's said about a place beside its name.
public struct PlaceUse: Equatable, Sendable {
    var isOff: Bool, changes: Int
    public private(set) var isNow: Bool

    /// - Parameter isNow: it's the app in front, so its settings work right now.
    public init(isOff: Bool, changes: Int, isNow: Bool) {
        self.isOff = isOff
        self.changes = changes
        self.isNow = isNow
    }

    private var count: String { "\(changes) change\(changes == 1 ? "" : "s")" }

    /// In the bottom line.
    public var chip: String? {
        let all = [isNow ? "in use now" : nil, isOff ? "off" : changes == 0 ? nil : count].compactMap { $0 }
        return all.isEmpty ? nil : all.joined(separator: ", ")
    }
    /// The same with little room: one thing.
    public var tightChip: String? { isOff ? "off" : isNow ? "in use now" : chip }

    /// In the list of the other places.
    public var inList: String {
        let what = isOff ? "Glyo is off there" : changes == 0 ? "Nothing different yet" : count
        return isNow ? "In use now. \(what)" : what
    }

    public func spoken(_ name: String) -> String { [name, chip].compactMap { $0 }.joined(separator: ", ") }
}

extension PartSummary {
    /// What this mouse does with a part in this place. Filled means it's different there; hollow is the same as everywhere.
    public static func make(_ part: MousePart, in scope: Scope, deviceID: String, glyoOn: Bool) -> PartSummary {
        let real = scope.real(on: deviceID), isOn = glyoOn && !scope.isOff(on: deviceID)
        var result = make(part, settings: real, deviceID: deviceID, glyoOn: isOn)
        guard let kind = scope.kind else { return result }
        func owns(_ thing: Scope.Thing, _ way: ButtonJob.Way? = nil) -> Bool {
            let own = switch thing {
            case .scrolling: scope.ownsScrolling
            case .thumbWheel: scope.ownsThumbWheel
            case .ring: scope.ownsRing
            case let .button(n): way.map { scope.owns(button: n, $0) } ?? scope.owns(button: n)
            }
            // What the mouse keeps for itself isn't this place's work.
            return own && !scope.isKept(thing, by: deviceID)
        }
        func ownsAny() -> Bool { part.buttons.contains { $0.number.map { owns(.button($0)) } ?? false } }
        func mark(_ own: (Int, Line) -> Bool) {
            result.lines = result.lines.enumerated().map { Line($1.text, byGlyo: isOn && own($0, $1)) }
        }
        /// A line about several jobs is this place's own when one of them is.
        func jobs(_ n: Int, without press: Bool) -> Bool {
            let others = ButtonJobs.make(n, settings: real).filter { !press || $0.way != .press }
            return others.contains { owns(.button(n), $0.way) }
        }
        let number = part.buttons.first?.number
        switch part.kind {
        case .wheel: mark { i, line in i == 0 ? owns(.scrolling) : line.text != "The opposite way" && number.map { jobs($0, without: false) } ?? false }
        case .thumbWheel: mark { i, line in i == 0 ? owns(.thumbWheel) : line.text.hasPrefix("Thumb on it") && number.map { owns(.button($0), .scroll) } ?? false }
        case .pointer:
            // Always one mouse's own, so there it's as it is.
            guard kind != .device else { break }
            mark { _, _ in false }
            result.lines = [result.lines[0], .came("Can’t be different per \(scope.per)")]
        case .sideButtons, .otherButtons: mark { _, _ in ownsAny() }
        default:
            guard let number else { break }
            mark { i, _ in i == 0 ? owns(.button(number), .press) : jobs(number, without: true) }
            if result.lines.count == 1, !result.isFilled, isOn, owns(.button(number), .together),
               let other = Scope.jobs(scope.settings.chords, with: number).first?.buttons.first(where: { $0 != number }) {
                // The difference is a job that isn't there.
                result.lines.append(.glyo("Nothing with \(ButtonJobs.buttonName(other))"))
            }
            if part.kind == .behindWheel, kind != .device, result.lines.count == 1, !ownsAny(), result.lines[0].text == natural(.behindWheel) {
                result.lines.append(.came("Can’t be different per \(scope.per)"))
            }
        }
        return result
    }
}

extension RingSummary {
    public static func make(in scope: Scope, parts: [MousePart], deviceID: String, glyoOn: Bool) -> PartSummary {
        let isOn = glyoOn && !scope.isOff(on: deviceID)
        var result = make(settings: scope.real(on: deviceID), parts: parts, glyoOn: isOn)
        guard !scope.isEvery else { return result }
        let opens = result.lines[1].text == "No button opens it" ? "No button opens it here" : result.lines[1].text
        result.lines = [.init(result.lines[0].text, byGlyo: isOn && scope.ownsRing && !scope.isKept(.ring, by: deviceID)), .came(opens)]
        return result
    }
}
