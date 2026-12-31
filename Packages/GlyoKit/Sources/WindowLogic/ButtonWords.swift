import GlyoModel

/// A place for one job: which button, and how you use it.
public enum JobPlace: Hashable, Sendable {
    case press(Int), twice(Int), hold(Int)
    case move(Int, MoveDirection)
    /// Two buttons pressed together. The first is the one whose page it's on.
    case with(Int, Int)

    public var button: Int {
        switch self { case let .press(n), let .twice(n), let .hold(n), let .move(n, _), let .with(n, _): n }
    }
}

public enum MoveDirection: String, CaseIterable, Sendable {
    // In reading order round the middle of the page.
    case up, left, right, down

    var path: WritableKeyPath<ButtonBinding, GlyoAction?> & Sendable {
        switch self { case .up: \.dragUp; case .left: \.dragLeft; case .right: \.dragRight; case .down: \.dragDown }
    }
    /// What today's settings start with.
    var usual: GlyoAction {
        switch self { case .up: .system(.missionControl); case .left: .system(.spaceLeft); case .right: .system(.spaceRight); case .down: .system(.appExpose) }
    }
}

/// Everything the page of a button says, and what each choice changes. A plain value, like `WheelWords`.
public struct ButtonWords: Equatable, Sendable {
    public var settings: GlyoSettings
    /// Of the mouse that's shown: they give the buttons their names, and say which others there are to press together.
    public var parts: [MousePart]

    public init(settings: GlyoSettings, parts: [MousePart]) {
        self.settings = settings
        self.parts = parts
    }

    /// A line of the button's page.
    public struct Row: Equatable, Sendable {
        public var way: ButtonJob.Way
        public var how: String
        public var what: String
        public var byGlyo: Bool
        public var action: GlyoAction?
        /// What "Change" picks a job for. Nil: moving and scrolling have pages of their own.
        public var place: JobPlace?

        public init(way: ButtonJob.Way, how: String, what: String, byGlyo: Bool, action: GlyoAction?, place: JobPlace?) {
            (self.way, self.how, self.what, self.byGlyo, self.action, self.place) = (way, how, what, byGlyo, action, place)
        }
    }

    // MARK: Names

    private func button(_ n: Int) -> (part: MousePart, button: MousePart.Button)? {
        for part in parts { if let b = part.buttons.first(where: { $0.number == n }) { return (part, b) } }
        return nil
    }

    /// On its own: "Forward", "Thumb button", "Side button 3".
    public func title(_ n: Int) -> String {
        button(n)?.button.name ?? Self.capital(ButtonJobs.buttonName(n))
    }

    /// In a sentence: "Forward", "the thumb button", "side button 3".
    public func name(_ n: Int) -> String {
        guard let (part, button) = button(n) else { return ButtonJobs.buttonName(n) }
        switch part.kind {
        case .forward, .back: return part.name
        case .rightForward: return "the right Forward"
        case .rightBack: return "the right Back"
        case .wheel: return "the wheel"
        case .thumbButton: return "the thumb button"
        case .behindWheel: return "the button behind the wheel"
        default: return button.name.replacingOccurrences(of: "Side button", with: "side button")
        }
    }

    static func capital(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    // MARK: The page of a button

    /// Press first, always, then every other way that has a job.
    public func rows(_ n: Int) -> [Row] {
        let b = settings.binding(for: n)
        func row(_ way: ButtonJob.Way, _ how: String, _ action: GlyoAction, _ place: JobPlace) -> Row {
            Row(way: way, how: how, what: ButtonJobs.name(action), byGlyo: true, action: action, place: place)
        }
        var rows = [b.click.map { row(.press, "Press", $0, .press(n)) } ?? Row(way: .press, how: "Press", what: natural(n), byGlyo: false, action: nil, place: .press(n))]
        if let a = b.doubleClick { rows.append(row(.twice, "Press twice", a, .twice(n))) }
        if let a = b.hold { rows.append(row(.hold, "Hold", a, .hold(n))) }
        if b.dragToPan || b.hasGestures {
            let job = ButtonJobs.make(n, settings: settings).first { $0.way == .move }
            rows.append(Row(way: .move, how: "Press and move", what: Self.capital(job?.what ?? ""), byGlyo: true, action: job?.action, place: nil))
        }
        if let layer = b.wheelLayer {
            rows.append(Row(way: .scroll, how: "Press and scroll", what: PartSummary.turning(layer), byGlyo: true, action: nil, place: nil))
        }
        for chord in settings.chords where chord.buttons.contains(n) {
            guard let other = chord.buttons.first(where: { $0 != n }) else { continue }
            rows.append(row(.together, "With \(title(other))", chord.action, .with(n, other)))
        }
        return rows
    }

    /// The ways that have no job yet.
    public func free(_ n: Int) -> [ButtonJob.Way] {
        let b = settings.binding(for: n)
        var free: [ButtonJob.Way] = []
        if b.doubleClick == nil { free.append(.twice) }
        if b.hold == nil { free.append(.hold) }
        if !b.dragToPan, !b.hasGestures { free.append(.move) }
        if b.wheelLayer == nil { free.append(.scroll) }
        if !partners(of: n).isEmpty { free.append(.together) }
        return free
    }

    /// Other buttons of this mouse it has no job with yet.
    public func partners(of n: Int) -> [MousePart.Button] {
        let taken = Set(settings.chords.filter { $0.buttons.contains(n) }.flatMap(\.buttons))
        return parts.filter { $0.kind != .thumbWheel }.flatMap(\.buttons).filter { b in b.number.map { $0 != n && !taken.contains($0) } ?? false }
    }

    /// Glyo gets this button only by taking it from the mouse, which then forgets its own job for it.
    private func isTaken(_ n: Int) -> Bool { [VirtualButton.gesture, VirtualButton.modeShift].contains(n) }

    /// What a press does without a job.
    public func natural(_ n: Int) -> String {
        if isTaken(n), hasJobs(n) { return n == VirtualButton.modeShift ? "Switches clicks and free spin" : "Nothing" }
        guard let kind = button(n)?.part.kind else { return "As the mouse came" }
        switch (kind, n) {
        case (.wheel, _): return "Middle click"
        case (.behindWheel, _): return n == VirtualButton.modeShift ? "Switches clicks and free spin" : "As the mouse came"
        case (.forward, _), (.rightForward, _), (_, 4): return "Goes forward"
        case (.back, _), (.rightBack, _), (_, 3): return "Goes back"
        default: return "As the mouse came"
        }
    }

    private func hasJobs(_ n: Int) -> Bool { !settings.binding(for: n).isEmpty || settings.chords.contains { $0.buttons.contains(n) } }

    // MARK: Picking a job

    public func action(at place: JobPlace) -> GlyoAction? {
        let b = settings.binding(for: place.button)
        switch place {
        case .press: return b.click
        case .twice: return b.doubleClick
        case .hold: return b.hold
        case let .move(_, d): return b[keyPath: d.path]
        case let .with(n, other): return settings.chords.first { $0.buttons == [n, other] }?.action
        }
    }

    /// "Press Forward to…".
    public func question(_ place: JobPlace) -> String {
        let name = name(place.button)
        switch place {
        case .press: return "Press \(name) to…"
        case .twice: return "Press \(name) twice to…"
        case .hold: return "Hold \(name) to…"
        case let .move(_, d): return "Move \(d.rawValue) to…"
        case let .with(_, other): return "Press it with \(self.name(other)) to…"
        }
    }

    /// The last line of the list: back to how it was without this job. Nil when there's none.
    public func withoutTitle(_ place: JobPlace) -> String? {
        guard let action = action(at: place) else { return nil }
        guard case let .press(n) = place else { return "Take this job away" }
        if n == VirtualButton.modeShift, action == .logitech(.toggleWheelMode) { return nil }
        switch natural(n) {
        case "Goes forward": return "Back to normal (Forward)"
        case "Goes back": return "Back to normal (Back)"
        case let normal: return normal == "Nothing" ? "Take this job away" : "Back to normal (\(normal.prefix(1).lowercased() + normal.dropFirst()))"
        }
    }

    /// What someone does with the button, as the start of a sentence: "Holding Forward".
    private func doing(_ place: JobPlace) -> String {
        let name = name(place.button)
        switch place {
        case let .press(n): return n == 2 ? "Pressing the wheel" : Self.capital(name)
        case .twice: return "Pressing \(name) twice"
        case .hold: return "Holding \(name)"
        case let .move(_, d): return "Moving \(d.rawValue) with \(name)"
        case let .with(_, other): return "Pressing \(name) with \(self.name(other))"
        }
    }

    /// Gives this place a job, or with nil takes it away. Nil when that changes nothing.
    public func setting(_ action: GlyoAction?, at place: JobPlace) -> SettingChange? {
        let text: String = if let action {
            "\(doing(place)) now \(ButtonJobs.does(action))"
        } else if case let .press(n) = place {
            switch natural(n) {
            case "Nothing": "\(doing(place)) does nothing on a press now"
            case "As the mouse came": "\(doing(place)) works as the mouse came again"
            case "Middle click": "\(doing(place)) is a middle click again"
            case let normal: "\(doing(place)) \(normal.prefix(1).lowercased() + normal.dropFirst()) again"
            }
        } else {
            "\(doing(place)) has no job now"
        }
        return change(text, buttons: { b in
            switch place {
            case .press: b.click = action
            case .twice: b.doubleClick = action
            case .hold: b.hold = action
            case let .move(_, d):
                b[keyPath: d.path] = action
                b.dragToPan = false
            case .with: break
            }
        }, on: place.button, chords: { chords in
            guard case let .with(n, other) = place else { return }
            let i = chords.firstIndex { $0.buttons == [n, other] }
            if let i, let action { chords[i].action = action } else if let i { chords.remove(at: i) } else if let action { chords.append(ChordBinding(n, other, action: action)) }
        })
    }

    // MARK: Pressing and moving

    public struct Move: Equatable, Sendable {
        public var direction: MoveDirection
        public var action: GlyoAction?
        public var how: String { "Move \(direction.rawValue)" }
        public var what: String { action.map(ButtonJobs.name) ?? "No job yet" }
    }

    public func moves(_ n: Int) -> [Move] { MoveDirection.allCases.map { Move(direction: $0, action: settings.binding(for: n)[keyPath: $0.path]) } }
    public func dragsThePage(_ n: Int) -> Bool { settings.binding(for: n).dragToPan }

    /// Every direction gets a job. Directions that have one keep it.
    public func fourJobs(_ n: Int) -> SettingChange? {
        guard dragsThePage(n) || !settings.binding(for: n).hasGestures else { return nil }
        return change("Moving with \(name(n)) now has four jobs", buttons: { b in
            b.dragToPan = false
            for d in MoveDirection.allCases { b[keyPath: d.path] = d.usual }
        }, on: n)
    }

    public func draggingThePage(_ n: Int) -> SettingChange? {
        guard !dragsThePage(n) else { return nil }
        return change("Moving with \(name(n)) now drags the page", buttons: { b in
            for d in MoveDirection.allCases { b[keyPath: d.path] = nil }
            b.dragToPan = true
        }, on: n)
    }

    public func noMoves(_ n: Int) -> SettingChange? {
        change("Moving with \(name(n)) has no job now", buttons: { b in
            for d in MoveDirection.allCases { b[keyPath: d.path] = nil }
            b.dragToPan = false
        }, on: n)
    }

    // MARK: Pressing and scrolling

    public static let layers: [WheelLayer] = [.zoom, .volume, .brightness, .tabs, .undoRedo, .horizontalScroll, .seek]

    public func scrollOptions(_ n: Int) -> [Option] {
        let now = settings.binding(for: n).wheelLayer
        return Self.layers.map { Option(PartSummary.turning($0), isOn: $0 == now) }
    }

    public func scrolling(_ layer: WheelLayer?, with n: Int) -> SettingChange? {
        let text = n == VirtualButton.thumbTouch ? "Resting your thumb while you scroll" : "Holding \(name(n)) while you scroll"
        let does = layer.map { PartSummary.turning($0) }.map { $0.prefix(1).lowercased() + $0.dropFirst() }
        return change(does.map { "\(text) now \($0)" } ?? "\(text) has no job now", buttons: { $0.wheelLayer = layer }, on: n)
    }

    // MARK: Everything back

    /// "Make Forward a normal Forward button again".
    public func normalTitle(_ n: Int) -> String {
        switch button(n)?.part.kind {
        case .forward, .rightForward: "Make \(name(n)) a normal Forward button again"
        case .back, .rightBack: "Make \(name(n)) a normal Back button again"
        case .wheel: "Make pressing the wheel a normal middle click again"
        default: "Make \(name(n)) work as the mouse came again"
        }
    }

    public func normalAgain(_ n: Int) -> SettingChange? {
        let text = switch button(n)?.part.kind {
        case .forward, .rightForward: "\(Self.capital(name(n))) is a normal Forward button again"
        case .back, .rightBack: "\(Self.capital(name(n))) is a normal Back button again"
        case .wheel: "Pressing the wheel is a normal middle click again"
        default: "\(Self.capital(name(n))) works as the mouse came again"
        }
        return change(text, buttons: { $0 = ButtonBinding(button: n) }, on: n, chords: { $0.removeAll { $0.buttons.contains(n) } })
    }

    // MARK: Making a change

    /// Changes one button, and what it does together with others. Nil when nothing is different after it.
    func change(_ text: String, buttons edit: (inout ButtonBinding) -> Void, on n: Int, chords editChords: (inout [ChordBinding]) -> Void = { _ in }) -> SettingChange? {
        var next = settings
        var b = next.binding(for: n)
        edit(&b)
        next.set(b)
        editChords(&next.chords)
        // The button itself, and any it's pressed together with.
        var numbers: Set<Int> = [n]
        for chord in settings.chords + next.chords where chord.buttons.contains(n) { numbers.formUnion(chord.buttons) }
        if numbers.contains(VirtualButton.modeShift) { next.keepWheelSwitch() }
        let change = SettingChange(text: text, before: .buttons(.init(numbers, in: settings)), after: .buttons(.init(numbers, in: next)))
        return change.isNothing ? nil : change
    }
}

extension GlyoSettings {
    /// Buttons without a job aren't kept, and the rest stay in order.
    mutating func set(_ b: ButtonBinding) {
        buttons.removeAll { $0.button == b.button }
        if !b.isEmpty { buttons.append(b) }
        buttons.sort { $0.button < $1.button }
    }

    /// With any job, Glyo takes the button behind the wheel from the mouse, which then doesn't switch the wheel itself any more.
    /// So a press keeps switching, unless it has another job. With nothing else to do, the mouse gets its button back.
    mutating func keepWheelSwitch() {
        var b = binding(for: VirtualButton.modeShift)
        let together = chords.contains { $0.buttons.contains(b.button) }, press = b.click
        b.click = nil
        if b.isEmpty, !together, press == .logitech(.toggleWheelMode) { return set(b) }
        guard press == nil, !b.isEmpty || together else { return }
        b.click = .logitech(.toggleWheelMode)
        set(b)
    }
}
