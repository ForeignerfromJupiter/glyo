import GlyoModel
import Testing
@testable import WindowLogic

@Suite struct LookWordsTests {
    private func words(_ look: PointerLook = .init(), worn: Int = 0, trouble: LookWords.Trouble? = nil) -> LookWords {
        var s = GlyoSettings()
        s.pointerLook = look
        return LookWords(settings: s, worn: worn, trouble: trouble)
    }

    @Test func theRowOnThePointersPage() {
        #expect(words().row == "The Mac’s own arrow. Pick another, or put something around it")
        #expect(words(.init(arrow: .ink)).row == "Ink arrow")
        #expect(words(.init(arrow: .fold, effects: [.clicks, .thread])).row == "Fold with Thread and Clicks")
        #expect(words(.init(effects: [.glow])).row == "Mac’s own arrow with Glow")
        #expect(words(.init(arrow: .glass, effects: [.glow, .thread, .scroll])).row == "Glass with Thread, Scroll and Glow")
    }

    @Test func whilePausedNothingIsPromisedAtOnce() {
        var w = words()
        #expect(w.detail.hasSuffix("at once."))
        w.isWaiting = true
        #expect(w.detail == "Pick one. It’s on your pointer when Glyo works again.")
    }

    @Test func escIsOnlyPromisedWhenItReachesGlyo() {
        var w = words(.init(effects: [.spotlight]))
        w.escapeWorks = false
        #expect(w.aboutTheEffects(last: .spotlight, calm: false).first.plain == "A [medium] circle stays bright until you click Spotlight again.")
    }

    @Test func pickingAnArrowAndBackAgain() throws {
        var s = GlyoSettings()
        let fold = try #require(words().choosing(.fold))
        #expect(fold.text == "The pointer is now Fold")
        fold.apply(to: &s)
        #expect(s.pointerLook == PointerLook(arrow: .fold))
        #expect(fold.canUndo(in: s))
        fold.undo(in: &s)
        #expect(s == GlyoSettings())
        #expect(words().choosing(nil as PointerArrow?) == nil, "It's that already")
        #expect(words(.init(arrow: .ink)).choosing(nil as PointerArrow?)?.text == "The Mac’s own arrow is back")
    }

    @Test func effectsGoTogetherAndSayTheirNames() throws {
        var s = GlyoSettings()
        try #require(words().toggling(.thread)).apply(to: &s)
        try #require(LookWords(settings: s).toggling(.clicks)).apply(to: &s)
        #expect(s.pointerLook.effects == [.thread, .clicks])
        #expect(LookWords(settings: s).toggling(.thread)?.text == "Thread is off")
        #expect(LookWords(settings: s).toggling(.glow)?.text == "Glow is on")
        let none = try #require(LookWords(settings: s).withoutEffects())
        #expect(none.text == "Nothing is around the pointer now")
        none.apply(to: &s)
        #expect(s.pointerLook.isPlain)
        #expect(LookWords(settings: s).withoutEffects() == nil)
    }

    @Test func backToNormalIsOneChange() throws {
        let look = PointerLook(arrow: .signal, size: .large, effects: [.lines])
        var s = GlyoSettings()
        s.pointerLook = look
        #expect(words().backToNormal() == nil)
        let normal = try #require(LookWords(settings: s).backToNormal())
        #expect(normal.text == "The Mac’s own arrow is back, with nothing around it")
        normal.apply(to: &s)
        #expect(s.pointerLook == PointerLook())
        normal.undo(in: &s)
        #expect(s.pointerLook == look)
    }

    @Test func sizes() throws {
        let w = words(.init(arrow: .paper))
        #expect(w.options(for: .pointerSize).map(\.title) == ["The usual size", "Large", "Extra large"])
        #expect(w.options(for: .pointerSize).map(\.isOn) == [true, false, false])
        #expect(w.choosing(.pointerSize, option: 0) == nil)
        #expect(w.choosing(.pointerSize, option: 1)?.text == "The pointer is now large")
        #expect(w.choosing(.pointerSize, option: 2)?.text == "The pointer is now extra large")
        #expect(words(.init(arrow: .paper, size: .large)).choosing(.pointerSize, option: 0)?.text == "The pointer is now the usual size")
        #expect(w.choosing(.spotlightSize, option: 2)?.text == "The circle is wide now")
        #expect(WindowWord.pointerSize.place == .everyMouse && WindowWord.spotlightSize.place == .everyMouse)
    }

    /// The number is what really has Glyo's picture, not what was hoped for.
    @Test func theNumberIsTheTrueOne() {
        #expect(words().aboutTheArrow == nil)
        #expect(words(.init(arrow: .ink), worn: 36).aboutTheArrow?.plain == "It’s [the usual size]. The other 35 match it:")
        #expect(words(.init(arrow: .ink, size: .extraLarge), worn: 31).aboutTheArrow?.plain == "It’s [extra large]. The other 30 match it:")
        // Paused, or not on yet: nothing is claimed.
        #expect(words(.init(arrow: .ink), worn: 0).aboutTheArrow?.plain == "It’s [the usual size].")
        #expect(words(.init(arrow: .ink), worn: 1).aboutTheArrow?.plain == "It’s [the usual size].")
    }

    @Test func trouble() {
        #expect(words(.init(arrow: .ink), worn: 36).note == nil)
        #expect(words(.init(arrow: .ink), trouble: .refused).note == "This macOS didn’t take Glyo’s arrow, so your Mac’s own stays.")
        #expect(words(.init(arrow: .ink), trouble: .refused).aboutTheArrow == nil, "Nothing is that size")
        #expect(words(trouble: .notBack).note == "Your Mac’s own pointers didn’t all come back. Glyo keeps trying. Logging out brings them back for sure.")
        #expect(words(trouble: .unknownOriginals).note == "Glyo can’t tell how your Mac’s own pointers looked before. Log out and in again, and they’re back.")
    }

    @Test func whatItSaysUnderTheEffects() {
        func said(_ fx: Set<PointerEffect>, last: PointerEffect? = nil, calm: Bool = false) -> [String] {
            let t = words(.init(effects: fx)).aboutTheEffects(last: last, calm: calm)
            return [t.first.plain, t.detail, t.also?.plain].compactMap { $0 }
        }
        #expect(said([]) == ["Only the arrow, as it is.", "Pick as many as you like. They go together."])
        #expect(said([.thread]) == ["Thread.", "The faster you move, the longer it gets. It’s gone when you stop."])
        #expect(said([.thread], calm: true) == ["Thread.", "Off while your Mac asks for less motion."])
        #expect(said([.thread, .clicks], last: .clicks) == ["Thread and Clicks.", "Clicks: a mark while you hold, a line while you drag, a wave when you let go."])
        #expect(said([.thread, .clicks], last: .thread, calm: true) == ["Thread and Clicks.", "Thread: off while your Mac asks for less motion."])
        // The one picked last was turned off again.
        #expect(said([.thread, .glow], last: .scroll) == ["Thread and Glow.", "Glow: it’s part of the arrow, so it never falls behind."])
        #expect(said([.spotlight]) == ["A [medium] circle stays bright until you press Esc.", "Everything else goes dark, on every screen."])
        // With something else picked after it, its size can still be changed.
        #expect(said([.spotlight, .clicks], last: .clicks) == ["Clicks and Spotlight.", "Clicks: a mark while you hold, a line while you drag, a wave when you let go.", "A [medium] circle stays bright until you press Esc."])
        #expect(said([.spotlight, .clicks], last: .spotlight) == ["A [medium] circle stays bright until you press Esc.", "Spotlight: everything else goes dark, on every screen."])
    }
    /// Words on screen have no long dashes.
    @Test func plainWords() {
        for e in PointerEffect.allCases { #expect(!words(.init(effects: [e])).aboutTheEffects(last: e, calm: false).detail.contains("—")) }
    }
}
