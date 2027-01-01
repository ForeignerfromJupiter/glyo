import GlyoModel

/// What a part does now, as the window says it: up to two lines, and a circle that's filled when Glyo does any of it.
public struct PartSummary: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var text: String
        /// False: as the mouse came.
        public var byGlyo: Bool

        public init(_ text: String, byGlyo: Bool) {
            self.text = text
            self.byGlyo = byGlyo
        }

        public static func glyo(_ text: String) -> Line { Line(text, byGlyo: true) }
        public static func came(_ text: String) -> Line { Line(text, byGlyo: false) }
    }

    /// What stands in the circle.
    public enum Picture: Equatable, Sendable {
        case feel(ScrollPreset)
        case symbol(String)
        case action(GlyoAction)
        case ring
    }

    public var lines: [Line]
    public var picture: Picture

    public init(_ lines: [Line], picture: Picture) {
        self.lines = lines
        self.picture = picture
    }

    public var isFilled: Bool { lines.contains(where: \.byGlyo) }

    /// For VoiceOver. A sentence can go over two lines.
    public var spoken: String { lines.dropFirst().reduce(lines.first?.text ?? "") { $0 + ($0.hasSuffix(",") ? " " : ", ") + $1.text } }

    /// The name over the lines.
    public static func title(of part: MousePart) -> String {
        part.kind == .sideButtons || part.kind == .otherButtons
            ? "\(part.buttons.count) \(part.kind == .sideButtons ? "side" : "other") button\(part.buttons.count == 1 ? "" : "s")" : part.name
    }

    /// - Parameter glyoOn: false while Glyo is paused or off for this mouse: it says the same, but nothing is Glyo's work.
    public static func make(_ part: MousePart, settings: GlyoSettings, deviceID: String, glyoOn: Bool) -> PartSummary {
        var result = make(part, settings: settings, deviceID: deviceID)
        if !glyoOn { result.lines = result.lines.map { .came($0.text) } }
        return result
    }

    private static func make(_ part: MousePart, settings s: GlyoSettings, deviceID: String) -> PartSummary {
        let device = s.deviceSettings(for: deviceID)
        switch part.kind {
        case .wheel:
            var lines: [Line] = [device.smoothScrolling ? .glyo(feel(s.scrolling.preset)) : .came("Scrolls in jumps")]
            let jobs = part.buttons.first?.number.map { ButtonJobs.make($0, settings: s) } ?? []
            if jobs.count > 1 { lines.append(.glyo("And \(jobs.count) jobs")) } else if let job = jobs.first { lines.append(.glyo(job.short)) }
            if lines.count < 2, device.reverseVertical { lines.append(.glyo("The opposite way")) }
            return PartSummary(lines, picture: device.smoothScrolling ? .feel(s.scrolling.preset) : .symbol("arrow.up.and.down"))

        case .thumbWheel:
            let resting = part.buttons.first?.number.flatMap { s.binding(for: $0).wheelLayer }
            var lines: [Line] = [s.thumbWheel.map { .glyo(turning($0)) } ?? .came("Scrolls sideways")]
            if s.thumbWheel == nil, s.mediaSeek { lines.append(.glyo("In videos: skips")) }
            if lines.count < 2, let resting { lines.append(.glyo("Thumb on it: \(ButtonJobs.scrolling(resting))")) }
            return PartSummary(lines, picture: .symbol("arrow.left.and.right"))

        case .pointer:
            var lines: [Line] = switch s.pointer(for: deviceID).acceleration {
            case nil: [.came("Mac’s own speed")]
            case .on: [.glyo("Steady")]
            case .off: [.glyo("Exact")]
            }
            if let dpi = device.logitech?.dpi { lines.append(.glyo("Sensor: \(dpi) DPI")) }
            return PartSummary(lines, picture: .symbol("cursorarrow"))

        case .sideButtons, .otherButtons:
            let numbers = part.buttons.compactMap(\.number)
            let busy = numbers.count { !ButtonJobs.make($0, settings: s).isEmpty }
            let locked = part.buttons.count - numbers.count
            var lines: [Line] = [busy == 0 ? .came("None has a job yet") : .glyo(busy == 1 ? "1 has a job" : "\(busy) have a job")]
            if locked > 0 { lines.append(.came("\(locked) can’t be changed")) }
            return PartSummary(lines, picture: .symbol("circle.grid.3x3.fill"))

        default:
            guard let number = part.buttons.first?.number else {
                return PartSummary([.came("Works inside the mouse,"), .came("so Glyo can’t change it")], picture: .symbol("lock"))
            }
            let jobs = ButtonJobs.make(number, settings: s)
            let press = jobs.first { $0.way == .press }, others = jobs.filter { $0.way != .press }
            var lines: [Line] = [press.map { .glyo($0.what) } ?? .came(natural(part.kind))]
            if others.count == 1 { lines.append(.glyo(others[0].short)) } else if others.count > 1 { lines.append(.glyo("And \(others.count) more jobs")) }
            let action = press.flatMap(\.action) ?? others.first.flatMap(\.action)
            let gestures = s.binding(for: number).hasGestures || s.binding(for: number).dragToPan
            let picture: Picture = if part.kind == .thumbButton, gestures || jobs.isEmpty {
                .symbol("hand.draw")
            } else if let action {
                action == .actionRing ? .ring : .action(action)
            } else {
                .symbol(jobs.isEmpty ? naturalSymbol(part.kind) : "arrow.up.and.down")
            }
            return PartSummary(lines, picture: picture)
        }
    }

    public static func feel(_ preset: ScrollPreset) -> String {
        preset == .noGlide ? "Scrolling without glide" : "\(preset.displayName) scrolling"
    }

    /// What turning the thumb wheel does, when it has a job.
    public static func turning(_ layer: WheelLayer) -> String {
        switch layer {
        case .zoom: "Zooms"
        case .volume: "Changes the volume"
        case .brightness: "Changes the brightness"
        case .tabs: "Switches tabs"
        case .undoRedo: "Undoes and redoes"
        case .horizontalScroll, .pageRows: "Scrolls sideways"
        case .seek: "Skips in a video"
        }
    }

    /// What the button does without Glyo.
    static func natural(_ kind: MousePart.Kind) -> String {
        switch kind {
        case .forward, .rightForward: "Goes forward"
        case .back, .rightBack: "Goes back"
        case .behindWheel: "Switches how the wheel turns"
        default: "As the mouse came"
        }
    }

    private static func naturalSymbol(_ kind: MousePart.Kind) -> String {
        switch kind {
        case .forward, .rightForward: "chevron.forward"
        case .back, .rightBack: "chevron.backward"
        case .behindWheel: "arrow.triangle.2.circlepath"
        default: "hand.tap"
        }
    }
}

/// The ring has its own place in the window, without a spot on the mouse.
public enum RingSummary {
    public static func make(settings s: GlyoSettings, parts: [MousePart], glyoOn: Bool) -> PartSummary {
        let openers = parts.flatMap(\.buttons).filter { button in
            button.number.map { n in ButtonJobs.make(n, settings: s).contains { $0.action == .actionRing } } ?? false
        }
        let count = s.ring.slots.count
        let opens = switch openers.count {
        case 0: "No button opens it"
        case 1: "Opens with \(openers[0].name.replacingOccurrences(of: "Side button", with: "side button"))"
        default: "Opens with \(openers.count) buttons"
        }
        let on = glyoOn && !openers.isEmpty
        return PartSummary([.init("\(count) shortcuts around the pointer", byGlyo: on), .init(opens, byGlyo: on)], picture: .ring)
    }
}

/// One job of a button: how you do it, and what happens.
public struct ButtonJob: Equatable, Sendable {
    public enum Way: Equatable, Sendable { case press, twice, hold, move, scroll, together }

    public var way: Way
    /// "Press", "Hold", "With Back".
    public var how: String
    public var what: String
    public var action: GlyoAction?

    /// "Hold: Show desktop".
    public var short: String { "\(way == .move || way == .scroll ? String(how.split(separator: " ").last ?? "").capitalized : how): \(what)" }
}

public enum ButtonJobs {
    /// Everything Glyo does with a button, in the order the window lists it.
    public static func make(_ number: Int, settings s: GlyoSettings) -> [ButtonJob] {
        let b = s.binding(for: number)
        var jobs: [ButtonJob] = []
        if let a = b.click { jobs.append(.init(way: .press, how: "Press", what: name(a), action: a)) }
        if let a = b.doubleClick { jobs.append(.init(way: .twice, how: "Press twice", what: name(a), action: a)) }
        if let a = b.hold { jobs.append(.init(way: .hold, how: "Hold", what: name(a), action: a)) }
        if b.dragToPan {
            jobs.append(.init(way: .move, how: "Press and move", what: "drags the page", action: nil))
        } else if b.hasGestures {
            let ways = [b.dragUp, b.dragDown, b.dragLeft, b.dragRight].compactMap { $0 }
            let what = b.dragLeft == .system(.spaceLeft) && b.dragRight == .system(.spaceRight) ? "switch desktops"
                : ways.count == 1 ? name(ways[0]) : "\(ways.count) jobs"
            jobs.append(.init(way: .move, how: "Press and move", what: what, action: ways[0]))
        }
        if let layer = b.wheelLayer { jobs.append(.init(way: .scroll, how: "Press and scroll", what: scrolling(layer), action: nil)) }
        for chord in s.chords where chord.buttons.contains(number) {
            let other = chord.buttons.first { $0 != number }.map(buttonName) ?? "another button"
            jobs.append(.init(way: .together, how: "With \(other)", what: name(chord.action), action: chord.action))
        }
        return jobs
    }

    /// What an action does, as a job.
    public static func name(_ action: GlyoAction) -> String {
        switch action {
        case .actionRing: "Opens the ring"
        case .logitech(.toggleWheelMode): "Switches clicks and free spin"
        case .logitech(.nextDPI): "Next sensor speed"
        default: action.title
        }
    }

    static func scrolling(_ layer: WheelLayer) -> String {
        switch layer {
        case .zoom: "zoom"
        case .volume: "volume"
        case .brightness: "brightness"
        case .tabs: "tabs"
        case .undoRedo: "undo and redo"
        case .horizontalScroll, .pageRows: "sideways"
        case .seek: "skip in a video"
        }
    }

    public static func buttonName(_ number: Int) -> String {
        switch number {
        case 2: "the wheel"
        case 3: "Back"
        case 4: "Forward"
        case VirtualButton.gesture: "the thumb button"
        case VirtualButton.modeShift: "the button behind the wheel"
        default: "button \(number + 1)"
        }
    }
}
