/// Every word in a sentence that can be clicked, on every page.
public enum WindowWord: String, CaseIterable, Sendable {
    // The wheel.
    case fastSpin, flickEnd, smallKey, bigKey, sidewaysKey, turning, direction, smoothness, finerSteps, videoWheel, videoSlide
    // The thumb wheel.
    case thumbVideo, thumbDirection
    // The pointer.
    case reports
    // How it looks.
    case pointerSize, spotlightSize
    // The ring. A second button that opens it has a line of its own.
    case ringWay, ringButton, ringWay2, ringButton2, ringCount, ringSize, ringContext, groupCount
    /// With an app picked: the shared ring or its own.
    case ringOwn

    public enum Page: Sendable { case wheel, thumbWheel, pointer, looks, ring }

    /// Whose words it belongs to.
    public var page: Page {
        switch self {
        case .thumbVideo, .thumbDirection: .thumbWheel
        case .reports: .pointer
        case .pointerSize, .spotlightSize: .looks
        case .ringWay, .ringButton, .ringWay2, .ringButton2, .ringCount, .ringSize, .ringContext, .groupCount, .ringOwn: .ring
        default: .wheel
        }
    }

    /// Where a change of it works, so the bottom line can say so.
    public var place: WindowPlace {
        switch self {
        case .fastSpin, .flickEnd, .smallKey, .bigKey, .sidewaysKey,
             .ringWay, .ringButton, .ringWay2, .ringButton2, .ringCount, .ringSize, .ringContext, .groupCount, .ringOwn: .everyApp
        case .turning, .direction, .smoothness, .finerSteps, .thumbDirection, .reports: .thisMouse
        case .videoWheel, .videoSlide, .thumbVideo, .pointerSize, .spotlightSize: .everyMouse
        }
    }
}

/// Where a change works.
public enum WindowPlace: Equatable, Sendable { case everyApp, thisMouse, everyMouse }

/// The words of one page: what each can be, and what picking one changes.
public protocol PageWords {
    func options(for word: WindowWord) -> [Option]
    /// The line on top of a list, where the word alone doesn't say what's being chosen.
    func heading(for word: WindowWord) -> String?
    /// What picking an option changes. Nil when it's the one in use.
    func choosing(_ word: WindowWord, option i: Int) -> SettingChange?
}

extension PageWords {
    public func heading(for word: WindowWord) -> String? { nil }

    /// The word as it stands in the sentence now.
    func bit(_ word: WindowWord, byGlyo: Bool) -> Sentence.Bit {
        let on = options(for: word).first(where: \.isOn)?.title ?? ""
        return .word(word, on.prefix(1).lowercased() + on.dropFirst(), byGlyo: byGlyo)
    }
}
