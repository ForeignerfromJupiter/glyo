import DeviceKit
import Foundation
import GlyoModel

/// A line of the window with words in it you can click.
public struct Sentence: Equatable, Sendable {
    public enum Bit: Equatable, Sendable {
        case text(String)
        /// - Parameter byGlyo: false when it's as the mouse came.
        case word(WindowWord, String, byGlyo: Bool)
    }

    public var bits: [Bit]
    public init(_ bits: [Bit]) { self.bits = bits }

    public func holds(_ word: WindowWord) -> Bool { bits.contains { if case .word(word, _, _) = $0 { true } else { false } } }

    /// For tests: `[word]` is Glyo's work, `(word)` is as the mouse came.
    var plain: String {
        bits.map { bit in switch bit {
        case let .text(t): t
        case let .word(_, t, byGlyo): byGlyo ? "[\(t)]" : "(\(t))"
        } }.joined()
    }

    /// The sentence as someone would read it out.
    public var spoken: String {
        bits.map { bit in switch bit {
        case let .text(t): t
        case let .word(_, t, _): t
        } }.joined()
    }
}

/// One line in a list of choices.
public struct Option: Equatable, Sendable {
    public var title: String
    /// What you'll notice. Empty when the title says it all.
    public var detail: String
    public var isOn: Bool

    init(_ title: String, _ detail: String = "", isOn: Bool) {
        self.title = title
        self.detail = detail
        self.isOn = isOn
    }
}

/// Everything the wheel's two pages say, and what each choice changes. A plain value made from the settings and what the
/// mouse itself reports, so every sentence is true for this mouse right now.
public struct WheelWords: PageWords, Equatable, Sendable {
    public typealias Word = WindowWord

    public struct Group: Equatable, Sendable {
        public var title: String
        public var place: WindowPlace
        public var sentences: [Sentence]
    }

    public var settings: GlyoSettings
    public var deviceID: String
    public var mouseName: String
    /// What the mouse says about its wheel. Nil: it has no free spin.
    public var wheel: LogitechDeviceState.Wheel?
    /// How many small steps the mouse can report per click. Nil: only whole clicks.
    public var stepsPerClick: Int?
    /// The number of the button that switches the wheel inside the mouse, if it has one.
    public var switchButton: Int?
    /// This mouse's buttons, as they're called in a sentence.
    public var buttonNames: [Int: String]
    /// Other connected mice that do scroll smoothly.
    public var otherSmoothMice: [String]

    public init(settings: GlyoSettings, deviceID: String, mouseName: String, wheel: LogitechDeviceState.Wheel?, stepsPerClick: Int?,
                switchButton: Int?, buttonNames: [Int: String], otherSmoothMice: [String]) {
        self.settings = settings
        self.deviceID = deviceID
        self.mouseName = mouseName
        self.wheel = wheel
        self.stepsPerClick = stepsPerClick
        self.switchButton = switchButton
        self.buttonNames = buttonNames
        self.otherSmoothMice = otherSmoothMice
    }

    private var scrolling: GlyoSettings.Scrolling { settings.scrolling }
    private var device: DeviceScrollSettings { settings.deviceSettings(for: deviceID) }
    private var logitech: LogitechSettings { settings.logitech(for: deviceID) }

    // MARK: The feel

    public var isSmooth: Bool { device.smoothScrolling }
    /// On, and long enough to notice.
    public var glides: Bool { scrolling.parameters.momentumEnabled }
    public var speedPercent: Int { Self.percent(scrolling.tuning.speed, ScrollTuning.speedRange) }
    public var glidePercent: Int { Self.percent(scrolling.tuning.glide, ScrollTuning.glideRange) }

    public static func percent(_ value: Double, _ range: ClosedRange<Double>) -> Int {
        Int(((value - range.lowerBound) / (range.upperBound - range.lowerBound) * 100).rounded())
    }

    /// "Natural, with your own speed." Nil while everything is as the feel comes.
    public var ownTuning: String? {
        let mine = scrolling.tuning, plain = scrolling.preset.defaults
        var own: [String] = []
        if mine.speed != plain.speed { own.append("speed") }
        if mine.glide != plain.glide || mine.momentum != plain.momentum { own.append("glide") }
        if mine.acceleration != plain.acceleration { own.append("fast spins") }
        guard let last = own.last else { return nil }
        let list = own.count == 1 ? last : own.dropLast().joined(separator: ", ") + " and " + last
        return "\(scrolling.preset.displayName), with your own \(list)."
    }

    public var backToPlainTitle: String { "Back to Plain \(scrolling.preset == .noGlide ? "No Glide" : scrolling.preset.displayName)" }

    public func backToPlain() -> SettingChange {
        scrolling("Scrolling is now plain \(scrolling.preset.displayName)") { $0.choose($0.preset) }
    }

    public func choosing(feel preset: ScrollPreset) -> SettingChange? {
        if preset == scrolling.preset { return scrolling.matchesPreset ? nil : backToPlain() }
        return scrolling(preset == .noGlide ? "Scrolling now has no glide" : "Scrolling is now \(preset.displayName)") { $0.choose(preset) }
    }

    public func settingSpeed(_ value: Double) -> SettingChange? {
        tuning({ $0.speed = value }) { "Speed is now \(Self.percent($0.tuning.speed, ScrollTuning.speedRange))%" }
    }

    public func settingGlide(_ value: Double) -> SettingChange? {
        tuning({ $0.glide = value }) { $0.parameters.momentumEnabled ? "Glide is now \(Self.percent($0.tuning.glide, ScrollTuning.glideRange))%" : "The page now stops at once" }
    }

    public func settingAcceleration(_ value: Double) -> SettingChange? {
        tuning({ $0.acceleration = value }) { "A fast spin now goes \(Self.fastSpinWord($0.tuning.acceleration))" }
    }

    public func switchingGlide(on: Bool) -> SettingChange {
        scrolling(on ? "The page now glides" : "The page now stops at once") { on ? Self.glideOn(&$0) : ($0.tuning.momentum = false) }
    }

    public func makingItSmooth() -> SettingChange { device("The page now moves smoothly") { $0.smoothScrolling = true } }

    /// A glide of no length would still stop at once, so it gets the feel's own.
    private static func glideOn(_ s: inout GlyoSettings.Scrolling) {
        s.tuning.momentum = true
        if !s.parameters.momentumEnabled { s.tuning.glide = s.preset.defaults.glide > 0.05 ? s.preset.defaults.glide : ScrollPreset.natural.defaults.glide }
    }

    /// Instead of the feel, its sliders and the first group, while this mouse scrolls in jumps.
    public var jumpsNote: String {
        let others = otherSmoothMice.isEmpty ? "" : " It still works on the \(Self.list(otherSmoothMice))."
        return "Smooth scrolling is off for the \(mouseName), so the feel, speed, glide and special keys do nothing on it.\(others)"
    }

    private static func list(_ names: [String]) -> String {
        names.count < 2 ? names.first ?? "" : names.dropLast().joined(separator: ", ") + " and the " + names[names.count - 1]
    }

    // MARK: The sentences

    public var groups: [Group] {
        [Group(title: "How the page moves", place: .everyApp, sentences: isSmooth ? pageMoves : []),
         Group(title: "How the wheel turns", place: .thisMouse, sentences: wheelTurns),
         Group(title: "Over a video", place: .everyMouse, sentences: overVideo)]
    }

    private func word(_ word: Word) -> Sentence.Bit {
        let on = options(for: word).first(where: \.isOn)?.title ?? ""
        // The keys keep their capital: they're names.
        let isKey = [.smallKey, .bigKey, .sidewaysKey].contains(word) && on != "No key"
        return .word(word, isKey ? on : on.prefix(1).lowercased() + on.dropFirst(), byGlyo: isGlyosWork(word))
    }

    private func isGlyosWork(_ word: Word) -> Bool {
        switch word {
        case .fastSpin, .flickEnd: true
        case .smallKey: scrolling.modifiers.precision != nil
        case .bigKey: scrolling.modifiers.turbo != nil
        case .sidewaysKey: scrolling.modifiers.horizontal != nil
        case .turning: logitech.wheelMode != nil || logitech.smartShiftThreshold != nil || logitech.smartShiftTorque != nil
        case .direction: device.reverseVertical
        case .smoothness: isSmooth
        case .finerSteps: logitech.hiResWheel == true
        case .videoWheel, .videoSlide: settings.mediaVolume
        default: false
        }
    }

    private var pageMoves: [Sentence] {
        [Sentence([.text("When you spin fast, each click goes "), word(.fastSpin), .text(".")]),
         Sentence([.text("After a flick, the page "), word(.flickEnd), .text(".")]),
         Sentence([.text("While you scroll, "), word(.smallKey), .text(" makes small steps, "), word(.bigKey), .text(" makes big steps and "),
                   word(.sidewaysKey), .text(" goes sideways.")])]
    }

    private var wheelTurns: [Sentence] {
        var lines: [Sentence] = []
        if wheel != nil { lines.append(Sentence([.text("The wheel "), word(.turning), .text(switcher.map { ", until you press \($0)." } ?? ".")])) }
        lines.append(Sentence([.text("The page moves "), word(.direction), .text(" and "), word(.smoothness), .text(".")]))
        if stepsPerClick != nil {
            // Finer steps need smooth scrolling, so without it there's nothing to choose.
            lines.append(isSmooth ? Sentence([.text("Glyo reads the wheel "), word(.finerSteps), .text(".")]) : Sentence([.text("Glyo reads the wheel once per click.")]))
        }
        return lines
    }

    /// The line about turning, on the page of the button behind the wheel.
    public var turningHere: Sentence {
        Sentence([.text("The wheel "), word(.turning), .text(switchButton.map(isSwitch) == true ? ", until you press this button." : ".")])
    }

    /// Someone pressed the switch, so the wheel isn't as it was chosen here.
    public var switchedNote: String? {
        guard let wheel, let chosen = logitech.wheelMode, chosen != wheel.mode else { return nil }
        let now = switch wheel.mode {
        case .freeSpin: "Right now it’s set to spin free."
        case .ratchet: "Right now it’s set to click."
        case .smartShift: "Right now it clicks, and spins free on a flick."
        }
        return now + " You pressed the button."
    }

    /// How the wheel is when it's as it was chosen.
    public var wheelAsChosen: LogitechDeviceState.Wheel? {
        guard var new = wheel, let chosen = logitech.wheelMode else { return nil }
        new.freeSpinning = chosen == .freeSpin
        switch chosen {
        case .freeSpin: break
        case .ratchet: new.autoDisengage = 0xFF
        case .smartShift:
            let usual = new.autoDisengageDefault.flatMap { $0 < 0xFF ? $0 : nil } ?? LogitechWheelMath.defaultAutoDisengage
            new.autoDisengage = logitech.smartShiftThreshold ?? (new.autoDisengage < 0xFF ? new.autoDisengage : usual)
        }
        return new
    }

    private func isSwitch(_ n: Int) -> Bool {
        let press = settings.binding(for: n).click
        return press == nil || press == .logitech(.toggleWheelMode)
    }

    private var overVideo: [Sentence] {
        var lines = [Sentence([.text("With the pointer on a video, the wheel "), word(.videoWheel), .text(".")])]
        if settings.mediaVolume { lines.append(Sentence([.text("If a video slides under the pointer, "), word(.videoSlide), .text(".")])) }
        return lines
    }

    /// The button that turns "always clicks" into free spin and back, if one still does.
    private var switcher: String? {
        if let own = switchButton, isSwitch(own) { return buttonNames[own] ?? "the button behind it" }
        return settings.buttons.first { $0.click == .logitech(.toggleWheelMode) && buttonNames[$0.button] != nil }.flatMap { buttonNames[$0.button] }
    }

    // MARK: The lists

    private static let fastSpins: [(word: String, value: Double, upTo: Double)] = [
        ("as far as a slow one", 0, 0), ("a little further", 0.6, 0.8), ("further", 1, 1.3), ("much further", 1.6, 2.2), ("as far as it can", 3, 3),
    ]
    private static func fastSpinIndex(_ value: Double) -> Int { fastSpins.firstIndex { value <= $0.upTo + 0.0001 } ?? fastSpins.count - 1 }
    static func fastSpinWord(_ value: Double) -> String { fastSpins[fastSpinIndex(value)].word }

    private static func capital(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    private var turnMode: LogitechSettings.WheelMode { logitech.wheelMode ?? wheel?.mode ?? .smartShift }
    private static let turnModes: [LogitechSettings.WheelMode] = [.smartShift, .ratchet, .freeSpin]

    private enum KeyRole: CaseIterable {
        case small, big, sideways
        var path: WritableKeyPath<ScrollModifiers, ScrollModifierKey?> & Sendable { switch self { case .small: \.precision; case .big: \.turbo; case .sideways: \.horizontal } }
        /// "small steps", as in "Takes it from small steps".
        var noun: String { switch self { case .small: "small steps"; case .big: "big steps"; case .sideways: "sideways" } }
        var does: String { switch self { case .small: "makes small steps"; case .big: "makes big steps"; case .sideways: "goes sideways" } }
        var has: String { self == .sideways ? "has" : "have" }
    }

    private func role(_ word: Word) -> KeyRole? {
        switch word {
        case .smallKey: .small
        case .bigKey: .big
        case .sidewaysKey: .sideways
        default: nil
        }
    }

    private func roleUsing(_ key: ScrollModifierKey, except mine: KeyRole) -> KeyRole? {
        KeyRole.allCases.first { $0 != mine && scrolling.modifiers[keyPath: $0.path] == key }
    }

    public func heading(for word: Word) -> String? {
        switch word {
        case .smallKey: "Hold for small steps"
        case .bigKey: "Hold for big steps"
        case .sidewaysKey: "Hold to go sideways"
        default: nil
        }
    }

    public func options(for word: Word) -> [Option] {
        switch word {
        case .fastSpin:
            let now = Self.fastSpinIndex(scrolling.tuning.acceleration)
            return Self.fastSpins.indices.map { Option(Self.capital(Self.fastSpins[$0].word), isOn: $0 == now) }
        case .flickEnd:
            return [Option("Drifts to a slow stop", "Long and soft", isOn: glides && scrolling.glideCurve == .classic),
                    Option("Slows down like a trackpad", "Carries on when fast, settles quickly when slow", isOn: glides && scrolling.glideCurve == .trackpad),
                    Option("Stops at once", "Turns Glide off", isOn: !glides)]
        case .smallKey, .bigKey, .sidewaysKey:
            let role = role(word)!, now = scrolling.modifiers[keyPath: role.path]
            return ScrollModifierKey.allCases.map { key in
                Option(key.symbol, roleUsing(key, except: role).map { "Takes it from \($0.noun), which then has no key" } ?? "", isOn: key == now)
            } + [Option("No key", role == .sideways ? "Sideways is off" : "\(Self.capital(role.noun)) are off", isOn: now == nil)]
        case .turning:
            return [Option("Clicks, and spins free on a flick", "Exact when slow, fast when you flick", isOn: turnMode == .smartShift),
                    Option("Always clicks", "Never runs away", isOn: turnMode == .ratchet),
                    Option("Always spins free", "Quiet, and good for very long pages", isOn: turnMode == .freeSpin)]
        case .direction:
            return [Option("The way your Mac is set", isOn: !device.reverseVertical), Option("The opposite way", isOn: device.reverseVertical)]
        case .smoothness:
            return [Option("Smoothly", "Glyo’s feel, speed and glide", isOn: isSmooth),
                    Option("In jumps", "As the mouse came. Glyo’s feel, speed, glide and special keys stop on this mouse", isOn: !isSmooth)]
        case .finerSteps:
            let finer = logitech.hiResWheel == true
            return [Option("Once per click", isOn: !finer),
                    Option("\(stepsPerClick ?? 15) times per click", "Experimental. Smoother when slow, same speed", isOn: finer)]
        case .videoWheel:
            return [Option("Changes the volume", isOn: settings.mediaVolume), Option("Scrolls the page", isOn: !settings.mediaVolume)]
        case .videoSlide:
            return [Option("The page finishes first", "Pause for a moment or move the pointer, then it’s volume", isOn: settings.mediaVolumeWaits),
                    Option("The volume changes at once", isOn: !settings.mediaVolumeWaits)]
        default: return []
        }
    }

    public func choosing(_ word: Word, option i: Int) -> SettingChange? {
        let options = options(for: word)
        guard options.indices.contains(i), !options[i].isOn else { return nil }
        switch word {
        case .fastSpin:
            return settingAcceleration(Self.fastSpins[i].value)
        case .flickEnd:
            return scrolling("The page now \(options[i].title.lowercased())") { s in
                guard i < 2 else { s.tuning.momentum = false; return }
                s.glideCurve = i == 0 ? .classic : .trackpad
                Self.glideOn(&s)
            }
        case .smallKey, .bigKey, .sidewaysKey:
            let role = role(word)!
            guard ScrollModifierKey.allCases.indices.contains(i) else {
                return scrolling("\(Self.capital(role.noun)) now \(role.has) no key") { $0.modifiers[keyPath: role.path] = nil }
            }
            let key = ScrollModifierKey.allCases[i], loser = roleUsing(key, except: role)
            let rest = loser.map { ". \(Self.capital($0.noun)) \($0.has) no key" } ?? ""
            return scrolling("\(Self.capital(key.rawValue)) now \(role.does)\(rest)") {
                if let loser { $0.modifiers[keyPath: loser.path] = nil }
                $0.modifiers[keyPath: role.path] = key
            }
        case .turning:
            return wheelItself("The wheel now \(options[i].title.prefix(1).lowercased() + options[i].title.dropFirst())") { $0.wheelMode = Self.turnModes[i] }
        case .direction:
            return device("The page now moves \(options[i].title.lowercased().replacingOccurrences(of: "mac", with: "Mac"))") { $0.reverseVertical = i == 1 }
        case .smoothness:
            return i == 0 ? makingItSmooth() : device("The page now moves in jumps") { $0.smoothScrolling = false }
        case .finerSteps:
            return device("Glyo now reads the wheel \(options[i].title.lowercased())") { d in
                var l = d.logitech ?? LogitechSettings()
                l.hiResWheel = i == 1 ? true : nil
                d.logitech = l.isEmpty ? nil : l
            }
        case .videoWheel:
            return video(i == 0 ? "Over a video, the wheel now changes the volume" : "Over a video, the wheel now scrolls the page", volume: i == 0)
        case .videoSlide:
            return video(i == 0 ? "The page now finishes first" : "The volume now changes at once", waits: i == 0)
        default: return nil
        }
    }

    // MARK: The sliders in the list about turning

    public static let forceRange = 1.0...100.0

    /// How hard a flick has to be, while the wheel spins free on one. Nil: the slider isn't there.
    public var flickForce: Int? {
        guard let wheel, turnMode == .smartShift else { return nil }
        return logitech.smartShiftThreshold ?? LogitechWheelMath.threshold(fromAutoDisengage: wheel.autoDisengage)
    }

    /// How strong the clicks are, on a mouse that lets you choose.
    public var clickStrength: Int? {
        guard let wheel, wheel.supportsTorque, turnMode != .freeSpin else { return nil }
        return logitech.smartShiftTorque ?? wheel.torque ?? 50
    }

    public func settingFlickForce(_ value: Int) -> SettingChange {
        let word = value < 34 ? "A soft flick" : value > 66 ? "Only a hard flick" : "A medium flick"
        return wheelItself("\(word) now sets it spinning") { $0.smartShiftThreshold = min(max(value, 1), 100); $0.wheelMode = .smartShift }
    }

    public func settingClickStrength(_ value: Int) -> SettingChange {
        wheelItself("The clicks are now at \(value)%") { $0.smartShiftTorque = min(max(value, 1), 100) }
    }

    // MARK: Making a change

    private func scrolling(_ text: String, _ change: (inout GlyoSettings.Scrolling) -> Void) -> SettingChange {
        var next = scrolling
        change(&next)
        next.tuning = next.tuning.clamped()
        return SettingChange(text: text, before: .scrolling(scrolling), after: .scrolling(next))
    }

    private func tuning(_ change: (inout ScrollTuning) -> Void, says text: (GlyoSettings.Scrolling) -> String) -> SettingChange? {
        var next = scrolling
        change(&next.tuning)
        next.tuning = next.tuning.clamped()
        guard next != scrolling else { return nil }
        return SettingChange(text: text(next), before: .scrolling(scrolling), after: .scrolling(next))
    }

    private func device(_ text: String, _ change: (inout DeviceScrollSettings) -> Void) -> SettingChange {
        var next = device
        change(&next)
        return SettingChange(text: text, before: .device(deviceID, .init(device)), after: .device(deviceID, .init(next)))
    }

    /// A change that's also written into the mouse.
    private func wheelItself(_ text: String, _ change: (inout LogitechSettings) -> Void) -> SettingChange {
        var result = device(text) { d in
            var l = d.logitech ?? LogitechSettings()
            change(&l)
            d.logitech = l
        }
        result.wheelBefore = wheel
        return result
    }

    private func video(_ text: String, volume: Bool? = nil, waits: Bool? = nil) -> SettingChange {
        SettingChange(text: text, before: .video(settings.mediaVolume, waits: settings.mediaVolumeWaits),
                      after: .video(volume ?? settings.mediaVolume, waits: waits ?? settings.mediaVolumeWaits))
    }
}
