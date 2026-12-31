import GlyoModel

/// Everything the thumb wheel's page says, and what each choice changes.
public struct ThumbWords: PageWords, Equatable, Sendable {
    public var settings: GlyoSettings
    public var deviceID: String

    public init(settings: GlyoSettings, deviceID: String) {
        self.settings = settings
        self.deviceID = deviceID
    }

    // MARK: Turning it

    public var turning: String { PartSummary.turning(settings.thumbWheel ?? .horizontalScroll) }
    public var hasJob: Bool { settings.thumbWheel != nil }

    /// Nil comes first: sideways, as the mouse came.
    public static let turns: [WheelLayer?] = [nil] + ButtonWords.layers.filter { $0 != .horizontalScroll }

    public var turnOptions: [Option] {
        // Sideways as a job of its own is the same to the hand, so it isn't offered twice.
        let now = settings.thumbWheel == .horizontalScroll ? nil : settings.thumbWheel
        return Self.turns.map { Option(PartSummary.turning($0 ?? .horizontalScroll), isOn: $0 == now) }
    }

    public func turning(to layer: WheelLayer?) -> SettingChange? {
        guard layer != settings.thumbWheel else { return nil }
        let does = PartSummary.turning(layer ?? .horizontalScroll)
        return thumb("The thumb wheel now \(does.prefix(1).lowercased() + does.dropFirst())", layer: layer, seek: settings.mediaSeek)
    }

    // MARK: The sentences

    public var inAVideo: Sentence {
        hasJob ? Sentence([.text("In a video it does the same job as everywhere.")])
            : Sentence([.text("Turning it "), bit(.thumbVideo, byGlyo: settings.mediaSeek), .text(".")])
    }

    public var whichWay: Sentence { Sentence([.text("The page moves "), bit(.thumbDirection, byGlyo: isReversed), .text(".")]) }

    /// Only then does it matter which page is open in the browser.
    public var skipsInVideos: Bool { !hasJob && settings.mediaSeek }

    private var isReversed: Bool { settings.deviceSettings(for: deviceID).reverseHorizontal }

    public func options(for word: WindowWord) -> [Option] {
        switch word {
        case .thumbVideo: [Option("Skips back and forward", isOn: settings.mediaSeek), Option("Scrolls sideways", isOn: !settings.mediaSeek)]
        case .thumbDirection: [Option("The way your Mac is set", isOn: !isReversed), Option("The opposite way", isOn: isReversed)]
        default: []
        }
    }

    public func choosing(_ word: WindowWord, option i: Int) -> SettingChange? {
        let options = options(for: word)
        guard options.indices.contains(i), !options[i].isOn else { return nil }
        switch word {
        case .thumbVideo:
            return thumb(i == 0 ? "In a video, the thumb wheel now skips" : "In a video, the thumb wheel now scrolls sideways", layer: settings.thumbWheel, seek: i == 0)
        case .thumbDirection:
            let old = settings.deviceSettings(for: deviceID)
            var new = old
            new.reverseHorizontal = i == 1
            return SettingChange(text: i == 0 ? "Sideways now moves the way your Mac is set" : "Sideways now moves the opposite way",
                                 before: .device(deviceID, .init(old)), after: .device(deviceID, .init(new)))
        default: return nil
        }
    }

    private func thumb(_ text: String, layer: WheelLayer?, seek: Bool) -> SettingChange {
        SettingChange(text: text, before: .thumbWheel(settings.thumbWheel, seeks: settings.mediaSeek), after: .thumbWheel(layer, seeks: seek))
    }
}
