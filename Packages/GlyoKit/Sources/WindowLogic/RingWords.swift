import Foundation
import GlyoModel

/// Everything the page of the ring says, and what each choice changes. A plain value, like `WheelWords`.
public struct RingWords: PageWords, Equatable, Sendable {
    public var settings: GlyoSettings
    /// Of the mouse that's shown: the buttons that could open it.
    public var parts: [MousePart]
    /// The bubble whose own bubbles are on the page.
    public var group: Int?
    /// The app, display or mouse whose ring it is. Nil: everyone's.
    public var scope: Scope?

    public init(in scope: Scope, parts: [MousePart], group: Int? = nil) {
        self.init(settings: scope.seen, parts: parts, group: group)
        self.scope = scope.isEvery ? nil : scope
    }

    public init(settings: GlyoSettings, parts: [MousePart], group: Int? = nil) {
        self.settings = settings
        self.parts = parts
        self.group = group
    }

    private var ring: ActionRingConfig { settings.ring }
    private var buttons: ButtonWords { ButtonWords(settings: settings, parts: parts) }

    // MARK: What opens it

    public enum Way: CaseIterable, Sendable { case press, hold }

    public struct Opener: Equatable, Sendable {
        public var way: Way
        public var button: Int
        var place: JobPlace { way == .press ? .press(button) : .hold(button) }
    }

    /// The thumb's buttons first: they're the ones that are free, and the ones you can press while you look at the screen.
    private var numbers: [Int] {
        let order: [MousePart.Kind] = [.back, .forward, .thumbButton, .rightBack, .rightForward, .sideButtons, .otherButtons, .wheel, .behindWheel]
        return order.flatMap { kind in parts.filter { $0.kind == kind } }.flatMap(\.buttons).compactMap(\.number)
    }

    var openers: [Opener] {
        numbers.flatMap { n -> [Opener] in
            let b = settings.binding(for: n)
            return (b.click == .actionRing ? [Opener(way: .press, button: n)] : []) + (b.hold == .actionRing ? [Opener(way: .hold, button: n)] : [])
        }
    }

    public var opener: Opener? { openers.first }
    public var openerButtons: [Int] { openers.map(\.button) }
    /// The button that's shown close up.
    public var openerPart: MousePart? { opener.flatMap { o in parts.first { $0.buttons.contains { $0.number == o.button } } } }

    public var detail: String { opener == nil && otherWays == nil ? "It opens around the pointer. Pick a button and it’s ready." : "It opens around the pointer." }

    public var opens: Sentence {
        guard let opener else { return Sentence([.text("It opens with "), .word(.ringButton, "no button", byGlyo: false), .text(".")]) }
        return sentence("It opens when you ", opener, .ringWay, .ringButton)
    }

    public var alsoOpens: Sentence? { openers.count > 1 ? sentence("It also opens when you ", openers[1], .ringWay2, .ringButton2) : nil }

    private func sentence(_ start: String, _ o: Opener, _ way: WindowWord, _ button: WindowWord) -> Sentence {
        Sentence([.text(start), .word(way, o.way == .press ? "press" : "hold", byGlyo: true), .text(" "), .word(button, buttons.name(o.button), byGlyo: true), .text(".")])
    }

    /// Every other way, in plain words: those are changed on the button's own page.
    public var otherWays: String? {
        func name(_ n: Int) -> String { buttons.name(n) }
        var ways = openers.dropFirst(2).map { "\($0.way == .press ? "press" : "hold") \(name($0.button))" }
        for n in numbers {
            let b = settings.binding(for: n)
            if b.doubleClick == .actionRing { ways.append("press \(name(n)) twice") }
            if !b.dragToPan { ways += MoveDirection.allCases.filter { b[keyPath: $0.path] == .actionRing }.map { "move \($0.rawValue) with \(name(n))" } }
        }
        for chord in settings.chords where chord.action == .actionRing {
            let both = numbers.filter(chord.buttons.contains)
            if both.count == 2 { ways.append("press \(name(both[0])) with \(name(both[1]))") }
        }
        guard let last = ways.last else { return nil }
        return "It \(opener == nil ? "does open" : "also opens") when you \(ways.count == 1 ? last : ways.dropLast().joined(separator: ", ") + " or " + last)."
    }

    /// "Figma uses [the same ring as every app]."
    public var uses: Sentence? {
        scope.map { Sentence([.text("\($0.keeperName) uses "), bit(.ringOwn, byGlyo: $0.ownsRing), .text(".")]) }
    }

    // MARK: The other sentences

    public var shape: Sentence {
        Sentence([.text("The ring has "), bit(.ringCount, byGlyo: true), .text(" and is "), bit(.ringSize, byGlyo: true), .text(".")])
    }

    public var start: Sentence { Sentence([.text("On a link or marked text, it starts with "), bit(.ringContext, byGlyo: true), .text(".")]) }

    public var groupSize: Sentence? { openGroup == nil ? nil : Sentence([.text("It holds "), bit(.groupCount, byGlyo: true), .text(".")]) }

    private var openGroup: RingGroup? { group.flatMap { ring.slots.indices.contains($0) ? ring.slots[$0]?.group : nil } }

    // MARK: Choices

    public func options(for word: WindowWord) -> [Option] {
        switch word {
        case .ringWay, .ringWay2:
            guard let o = opener(word) else { return [] }
            return Way.allCases.map { Option($0 == .press ? "Press" : "Hold", $0 == o.way ? "" : cost(Opener(way: $0, button: o.button)), isOn: $0 == o.way) }
        case .ringButton, .ringButton2:
            let now = opener(word), way = now?.way ?? .hold
            return [Option("No button", now == nil ? "" : "The ring keeps its bubbles", isOn: now == nil)] + numbers.map { n in
                Option("\(way == .hold ? "Hold" : "Press") \(buttons.name(n))", n == now?.button ? "" : cost(Opener(way: way, button: n)), isOn: n == now?.button)
            }
        case .ringCount: return counts(ring.slots.map { $0.map(Self.name) })
        case .groupCount: return openGroup.map { counts($0.slots.map { $0.map(Self.name) }) } ?? []
        case .ringOwn:
            guard let scope else { return [] }
            return [Option("The same ring as every \(scope.per)", scope.ownsRing ? "Its own goes" : "", isOn: !scope.ownsRing),
                    Option("Its own ring", scope.ownsRing ? "" : "Starts as a copy", isOn: scope.ownsRing)]
        case .ringSize: return ActionRingConfig.Size.allCases.map { Option(ButtonWords.capital($0.rawValue), isOn: $0 == ring.size) }
        case .ringContext:
            return [Option("Copy and search", "Copy, Search, Translate and Define first, then your bubbles", isOn: ring.contextFirst),
                    Option("Your bubbles", "The same ring as everywhere else", isOn: !ring.contextFirst)]
        default: return []
        }
    }

    private func opener(_ word: WindowWord) -> Opener? {
        let all = openers
        return word == .ringWay2 || word == .ringButton2 ? (all.count > 1 ? all[1] : nil) : all.first
    }

    /// 4 to 8, each with the bubbles that would go.
    private func counts(_ names: [String?]) -> [Option] {
        ActionRingConfig.slotRange.map { n in
            let gone = names.dropFirst(n).compactMap { $0 }
            let without = gone.isEmpty ? "" : "Without \(gone.count == 1 ? gone[0] : gone.dropLast().joined(separator: ", ") + " and " + gone.last!)"
            return Option("\(n) bubbles", without, isOn: n == names.count)
        }
    }

    /// What the button does then, or doesn't any more, so nothing is lost by surprise.
    private func cost(_ o: Opener) -> String {
        let b = settings.binding(for: o.button)
        if let job = o.way == .press ? b.click : b.hold, job != .actionRing, !(o.way == .press && job == .logitech(.toggleWheelMode)) { return "Takes the place of \(ButtonJobs.name(job))" }
        if o.way == .press {
            return switch buttons.natural(o.button) {
            case "Goes back": "It doesn’t go back any more"
            case "Goes forward": "It doesn’t go forward any more"
            case "Middle click": "It isn’t a middle click any more"
            case "Switches clicks and free spin": "It doesn’t switch the wheel any more"
            default: ""
            }
        }
        if let click = b.click, click != .actionRing, click != .logitech(.toggleWheelMode) { return "A short press stays \(ButtonJobs.name(click))" }
        var held = ButtonWords(settings: settings, parts: parts)
        held.settings.set(ButtonBinding(button: o.button, hold: .actionRing))
        let again = b.click == .actionRing
        return switch held.natural(o.button) {
        case "Goes back": again ? "A short press goes back again" : "A short press still goes back"
        case "Goes forward": again ? "A short press goes forward again" : "A short press still goes forward"
        case "Middle click": again ? "A short press is a middle click again" : "A short press is still a middle click"
        case "Switches clicks and free spin": again ? "A short press switches the wheel again" : "A short press still switches the wheel"
        case "Nothing": "A short press does nothing then"
        default: "A short press works as the mouse came"
        }
    }

    public func choosing(_ word: WindowWord, option i: Int) -> SettingChange? {
        let options = options(for: word)
        guard options.indices.contains(i), !options[i].isOn else { return nil }
        switch word {
        case .ringOwn: return scope?.ownRing(i == 1)
        case .ringWay, .ringWay2:
            guard let now = opener(word) else { return nil }
            return moving(from: now, to: Opener(way: Way.allCases[i], button: now.button))
        case .ringButton, .ringButton2:
            let now = opener(word)
            return moving(from: now, to: i == 0 ? nil : Opener(way: now?.way ?? .hold, button: numbers[i - 1]))
        case .ringCount:
            let n = ActionRingConfig.slotRange.lowerBound + i
            return change("The ring now has \(n) bubbles") { $0.slots = Self.resized($0.slots, to: n) }
        case .groupCount:
            guard let group, var g = openGroup else { return nil }
            g.slots = Self.resized(g.slots, to: ActionRingConfig.slotRange.lowerBound + i)
            return change("\(g.name) now holds \(g.slots.count) bubbles") { $0.slots[group] = .group(g) }
        case .ringSize:
            let size = ActionRingConfig.Size.allCases[i]
            return change("The ring is now \(size.rawValue)") { $0.size = size }
        case .ringContext: return change("On a link or marked text, the ring now starts with \(i == 0 ? "copy and search" : "your bubbles")") { $0.contextFirst = i == 0 }
        default: return nil
        }
    }

    private static func resized<T>(_ slots: [T?], to n: Int) -> [T?] { Array(slots.prefix(n)) + Array(repeating: nil, count: max(n - slots.count, 0)) }

    private func moving(from: Opener?, to: Opener?) -> SettingChange? {
        var next = settings
        func set(_ o: Opener, _ action: GlyoAction?) {
            var b = next.binding(for: o.button)
            if o.way == .press { b.click = action } else { b.hold = action }
            next.set(b)
        }
        if let from { set(from, nil) }
        if let to { set(to, .actionRing) }
        let touched = Set([from?.button, to?.button].compactMap { $0 })
        if touched.contains(VirtualButton.modeShift) { next.keepWheelSwitch() }
        let text: String = if let to {
            "\(buttons.doing(to.place)) now opens the ring"
        } else if let from, RingWords(settings: next, parts: parts).openers.isEmpty == false {
            "\(buttons.doing(from.place)) doesn’t open the ring any more"
        } else {
            "No button opens the ring now"
        }
        let change = SettingChange(text: text, before: .buttons(.init(touched, in: settings)), after: .buttons(.init(touched, in: next)))
        return change.isNothing ? nil : change
    }

    // MARK: Bubbles

    /// A bubble, or one of the bubbles it holds.
    public struct Place: Hashable, Sendable {
        public var slot: Int
        public var inside: Int?
        public init(_ slot: Int, inside: Int? = nil) { (self.slot, self.inside) = (slot, inside) }
    }

    /// The five things a bubble can be.
    public enum Kind: CaseIterable, Sendable {
        case app, action, group, smart, nothing

        public init(_ slot: RingSlot?) {
            switch slot {
            case .action(.openApp)?: self = .app
            case .action?: self = .action
            case .group?: self = .group
            case .smart?: self = .smart
            case nil: self = .nothing
            }
        }

        public var title: String {
            switch self {
            case .app: "Opens an app"
            case .action: "Does something"
            case .group: "Holds more bubbles"
            case .smart: "Fills itself"
            case .nothing: "Nothing"
            }
        }

        public var detail: String {
            switch self {
            case .app: "Rest on it to see its windows"
            case .action: "Copy, new tab, volume and more"
            case .group: "A small group that fans out"
            case .smart: "Windows, copies, apps or music"
            case .nothing: "Leaves an empty place in the ring"
            }
        }
    }

    public static func name(_ slot: RingSlot) -> String {
        if case let .action(a) = slot { name(a) } else { slot.title }
    }

    public static func name(_ action: GlyoAction) -> String {
        if case let .openApp(path) = action { path.isEmpty ? "An app" : ButtonJobs.appName(path) } else { JobCatalog.title(action) }
    }

    public static func fills(_ group: SmartGroup) -> Option {
        switch group {
        case .underPointer: Option("What’s under the pointer", "Copy, Search, Translate and Define, for marked text or a link", isOn: false)
        case .windows: Option("This app’s windows", "Halves, full size, the next display, for the window under the pointer", isOn: false)
        case .clipboard: Option("Your last copies", "Pick one to paste it. Glyo never saves them", isOn: false)
        case .apps: Option("Open apps", "To switch to one", isOn: false)
        case .nowPlaying: Option("What’s playing", "Play, skip and volume, with the track", isOn: false)
        }
    }

    public func fillOptions(at i: Int) -> [Option] {
        SmartGroup.allCases.map { group in
            var option = Self.fills(group)
            option.isOn = slot(Place(i)) == .smart(group)
            return option
        }
    }

    public func slot(_ place: Place) -> RingSlot? {
        guard ring.slots.indices.contains(place.slot), let slot = ring.slots[place.slot] else { return nil }
        guard let inside = place.inside else { return slot }
        guard let g = slot.group, g.slots.indices.contains(inside) else { return nil }
        return g.slots[inside].map { .action($0) }
    }

    private func change(_ text: String, _ edit: (inout ActionRingConfig) -> Void) -> SettingChange? {
        var next = ring
        edit(&next)
        return next == ring ? nil : SettingChange(text: text, before: .ring(ring), after: .ring(next))
    }

    /// Gives a bubble something else to do. Nil: nothing.
    public func setting(_ new: RingSlot?, at place: Place) -> SettingChange? {
        guard ring.slots.indices.contains(place.slot) else { return nil }
        if let inside = place.inside {
            guard var g = ring.slots[place.slot]?.group, g.slots.indices.contains(inside) else { return nil }
            g.slots[inside] = new?.action
            return change("A bubble in \(g.name) \(new?.action.map { "now \(ButtonJobs.does($0))" } ?? "is empty now")") { $0.slots[place.slot] = .group(g) }
        }
        let text = switch new {
        case let .action(a)?: "That bubble now \(ButtonJobs.does(a))"
        case .group?: "That bubble now holds more bubbles"
        case .smart(.underPointer)?: "That bubble now fits what’s under the pointer"
        case .smart(.windows)?: "That bubble now moves windows"
        case .smart(.clipboard)?: "That bubble now shows your last copies"
        case .smart(.apps)?: "That bubble now shows your open apps"
        case .smart(.nowPlaying)?: "That bubble now shows what’s playing"
        case nil: "\(ring.slots[place.slot].map(Self.name) ?? "It") is off the ring"
        }
        return change(text) { $0.slots[place.slot] = new }
    }

    /// The action it had goes in first. One that filled itself starts empty.
    public func holdingMore(at i: Int) -> SettingChange? {
        guard ring.slots.indices.contains(i), ring.slots[i]?.group == nil else { return nil }
        return setting(.group(RingGroup(slots: [ring.slots[i]?.action])), at: Place(i))
    }

    public func naming(_ name: String, at i: Int) -> SettingChange? {
        guard ring.slots.indices.contains(i), var g = ring.slots[i]?.group else { return nil }
        let name = name.trimmingCharacters(in: .whitespaces)
        g.name = name.isEmpty ? "More" : name
        return change("That group is called \(g.name) now") { $0.slots[i] = .group(g) }
    }

    public func swapping(_ a: Int, _ b: Int) -> SettingChange? {
        guard ring.slots.indices.contains(a), ring.slots.indices.contains(b), a != b else { return nil }
        let names = [ring.slots[a], ring.slots[b]].compactMap { $0.map(Self.name) }
        return change(names.count == 2 ? "\(names[0]) and \(names[1]) changed places" : "\(names.first ?? "") has a new place") { $0.slots.swapAt(a, b) }
    }

    /// An app on the first free place. The note says why when there's none.
    public func adding(app path: String) -> (change: SettingChange?, note: String?) {
        let (next, placement) = ring.addingApp(path), name = Self.name(.openApp(path: path))
        return switch placement {
        case .bubble: (change("\(name) is on the ring now") { $0 = next }, nil)
        case let .group(_, group): (change("The ring is full, so \(name) went into \(group)") { $0 = next }, nil)
        case .alreadyThere: (nil, "\(name) is on the ring already.")
        case .full: (nil, "The ring is full. Empty a bubble, or let one hold more bubbles, then add \(name).")
        }
    }

    public func resetting(to start: ActionRingConfig) -> SettingChange? { change("The ring is as it came again") { $0 = start } }
}
