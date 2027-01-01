import Foundation
import GlyoModel

/// Everything the page "How it looks" says, and what each choice changes. It's one look for the whole Mac.
public struct LookWords: PageWords, Equatable, Sendable {
    /// Why the picked arrow isn't on, or the Mac's own isn't back.
    public enum Trouble: Sendable { case refused, unknownOriginals, notBack }

    public var settings: GlyoSettings
    /// How many of the Mac's pointers have Glyo's picture right now.
    public var worn: Int
    public var trouble: Trouble?
    /// Another app can have taken the Esc key.
    public var escapeWorks: Bool
    /// Glyo is paused, or waits for something: nothing shows on the pointer until it works again.
    public var isWaiting: Bool

    public init(settings: GlyoSettings, worn: Int = 0, trouble: Trouble? = nil, escapeWorks: Bool = true, isWaiting: Bool = false) {
        self.isWaiting = isWaiting
        self.escapeWorks = escapeWorks
        self.settings = settings
        self.worn = worn
        self.trouble = trouble
    }

    public var look: PointerLook { settings.pointerLook }

    public var detail: String {
        isWaiting ? "Pick one. It’s on your pointer when Glyo works again." : "Pick one and move the mouse. It’s on your pointer at once."
    }

    public static func name(_ arrow: PointerArrow?) -> String {
        switch arrow {
        case nil: "Mac’s"
        case .ink: "Ink"
        case .paper: "Paper"
        case .fold: "Fold"
        case .pebble: "Pebble"
        case .glass: "Glass"
        case .signal: "Signal"
        }
    }

    public static func name(_ effect: PointerEffect) -> String {
        switch effect {
        case .thread: "Thread"
        case .clicks: "Clicks"
        case .scroll: "Scroll"
        case .glow: "Glow"
        case .spotlight: "Spotlight"
        case .lines: "Lines"
        }
    }

    /// In the order of the tiles, whichever was picked first.
    private var on: [PointerEffect] { PointerEffect.allCases.filter(look.effects.contains) }
    /// "Thread, Scroll and Glow".
    private var names: String {
        let all = on.map(Self.name)
        return all.count < 2 ? all.first ?? "" : all.dropLast().joined(separator: ", ") + " and " + all.last!
    }

    /// Under "How it looks" on the pointer's page.
    public var row: String {
        switch (look.arrow, on.isEmpty) {
        case (nil, true): "The Mac’s own arrow. Pick another, or put something around it"
        case (nil, false): "Mac’s own arrow with \(names)"
        case let (arrow?, true): "\(Self.name(arrow)) arrow"
        case let (arrow?, false): "\(Self.name(arrow)) with \(names)"
        }
    }

    // MARK: The arrow

    /// Nil: with the Mac's own there's nothing to say, nor while the picked one isn't on.
    public var aboutTheArrow: Sentence? {
        guard look.arrow != nil, trouble == nil else { return nil }
        return Sentence([.text("It’s "), bit(.pointerSize, byGlyo: true), .text(worn > 1 ? ". The other \(worn - 1) match it:" : ".")])
    }

    public var note: String? {
        switch trouble {
        case nil: nil
        case .refused: "This macOS didn’t take Glyo’s arrow, so your Mac’s own stays."
        case .notBack: "Your Mac’s own pointers didn’t all come back. Glyo keeps trying. Logging out brings them back for sure."
        case .unknownOriginals: "Glyo can’t tell how your Mac’s own pointers looked before. Log out and in again, and they’re back."
        }
    }

    public var fine: String {
        look.arrow == nil ? "Another arrow may stop working after a macOS update. This one always comes back."
            : "This may stop working after a macOS update. Then the Mac’s own arrow comes back."
    }

    public func choosing(_ arrow: PointerArrow?) -> SettingChange? {
        change(arrow == nil ? "The Mac’s own arrow is back" : "The pointer is now \(Self.name(arrow))") { $0.arrow = arrow }
    }

    // MARK: Around it

    public func toggling(_ effect: PointerEffect) -> SettingChange? {
        change("\(Self.name(effect)) is \(look.effects.contains(effect) ? "off" : "on")") { $0 = $0.toggling(effect) }
    }

    public func withoutEffects() -> SettingChange? { change("Nothing is around the pointer now") { $0.effects = [] } }

    public func backToNormal() -> SettingChange? {
        look.isPlain ? nil : change("The Mac’s own arrow is back, with nothing around it") { $0 = PointerLook() }
    }

    /// - Parameters:
    ///   - last: the one picked last. It's the one that's explained.
    ///   - calm: the Mac asks for less motion.
    public func aboutTheEffects(last: PointerEffect?, calm: Bool) -> (first: Sentence, detail: String, also: Sentence?) {
        guard let say = last.flatMap({ look.effects.contains($0) ? $0 : nil }) ?? on.last else {
            return (Sentence([.text("Only the arrow, as it is.")]), "Pick as many as you like. They go together.", nil)
        }
        let detail = switch say {
        case .thread where calm: "Off while your Mac asks for less motion."
        case .thread: "The faster you move, the longer it gets. It’s gone when you stop."
        case .clicks: "A mark while you hold, a line while you drag, a wave when you let go."
        case .scroll: "The wheel shows beside the pointer while you turn it."
        case .glow: "It’s part of the arrow, so it never falls behind."
        case .spotlight: "Everything else goes dark, on every screen."
        case .lines: "It helps when things should line up, far apart or in different windows."
        }
        let circle = Sentence([.text("A "), bit(.spotlightSize, byGlyo: true), .text(" circle stays bright until you \(escapeWorks ? "press Esc" : "click Spotlight again").")])
        return (say == .spotlight ? circle : Sentence([.text("\(names).")]),
                on.count > 1 ? "\(Self.name(say)): \(detail.prefix(1).lowercased())\(detail.dropFirst())" : detail,
                say != .spotlight && look.effects.contains(.spotlight) ? circle : nil)
    }

    // MARK: The two words

    public func options(for word: WindowWord) -> [Option] {
        switch word {
        case .pointerSize: [Option("The usual size", "About as big as the Mac’s own", isOn: look.size == .usual),
                            Option("Large", "Easier to find on a big screen", isOn: look.size == .large),
                            Option("Extra large", "For presenting, or tired eyes", isOn: look.size == .extraLarge)]
        case .spotlightSize: zip(["Small", "Medium", "Wide"], SpotlightSize.allCases).map { Option($0, isOn: look.spotlight == $1) }
        default: []
        }
    }

    public func choosing(_ word: WindowWord, option i: Int) -> SettingChange? {
        switch word {
        case .pointerSize: change("The pointer is now \(["the usual size", "large", "extra large"][i])") { $0.size = PointerSize.allCases[i] }
        case .spotlightSize: change("The circle is \(["small", "medium", "wide"][i]) now") { $0.spotlight = SpotlightSize.allCases[i] }
        default: nil
        }
    }

    /// Nil when it's so already.
    private func change(_ text: String, _ edit: (inout PointerLook) -> Void) -> SettingChange? {
        var next = look
        edit(&next)
        return next == look ? nil : .look(next, in: settings, text: text)
    }
}
