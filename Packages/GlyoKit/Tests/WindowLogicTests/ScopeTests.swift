import DeviceKit
import Foundation
import GlyoModel
import Testing
@testable import WindowLogic

/// "Works in": everything a page shows and changes, for one app, one display or one mouse.
@Suite struct ScopeTests {
    private func settings() -> GlyoSettings {
        var s = GlyoSettings()
        s.buttons = [ButtonBinding(button: 4, click: .system(.missionControl), hold: .system(.showDesktop)), ButtonBinding(button: 3, click: .actionRing)]
        s.chords = [ChordBinding(3, 4, action: .system(.screenshot))]
        s.profiles = [Profile(name: "Figma", match: .app("com.figma.Desktop"))]
        return s
    }
    private func figma(_ s: GlyoSettings) -> Scope { Scope(s, .profile(s.profiles[0].id)) }
    private func words(_ scope: Scope) -> WheelWords {
        WheelWords(settings: scope.seen, deviceID: "mx", mouseName: "MX", wheel: nil, stepsPerClick: nil, switchButton: nil, buttonNames: [:], otherSmoothMice: [])
    }

    @Test func inEveryAppNothingIsReaddressed() throws {
        let s = settings(), scope = Scope(s, .every)
        #expect(scope.seen == s)
        let change = try #require(words(scope).choosing(feel: .fast))
        #expect(scope.placing(change) == change)
    }

    /// Figma gives the ring's button another job: then "no button" is Figma's own, not the same as in every app.
    @Test func noButtonForTheRingIsItsOwn() {
        var s = settings()
        #expect(!figma(s).owns(.ringButton, openers: [3]))
        s.profiles[0].overrides.setBinding(ButtonBinding(button: 4, click: .system(.copy)), for: 4)
        #expect(!figma(s).owns(.ringButton, openers: [3]) && !figma(s).owns(.ringButton))
        s.profiles[0].overrides.setBinding(ButtonBinding(button: 3, click: .system(.copy)), for: 3)
        #expect(figma(s).owns(.ringButton))
    }

    @Test func scrollingInFigmaLeavesEveryOtherAppAlone() throws {
        var s = settings()
        let old = s
        let change = figma(s).placing(try #require(words(figma(s)).choosing(feel: .precise)))
        #expect(change.text == "Scrolling is now Precise, in Figma")
        change.apply(to: &s)
        #expect(s.scrolling == old.scrolling)
        #expect(figma(s).seen.scrolling.preset == .precise)
        #expect(figma(s).changes == 1)
        #expect(figma(s).ownsScrolling)
        #expect(change.canUndo(in: s))
        change.undo(in: &s)
        #expect(s == old)
    }

    /// A button is kept apart as a whole: changing Press freezes Hold for Figma too.
    @Test func aButtonIsItsOwnAsAWhole() throws {
        var s = settings()
        let w = ButtonWords(settings: figma(s).seen, parts: [])
        figma(s).placing(try #require(w.setting(.system(.undo), at: .press(4)))).apply(to: &s)
        let own = try #require(s.profiles[0].overrides.binding(for: 4))
        #expect(own.click == .system(.undo))
        #expect(own.hold == .system(.showDesktop))
        #expect(s.binding(for: 4).click == .system(.missionControl))
        #expect(s.profiles[0].overrides.chords == nil)
        #expect(figma(s).owns(button: 4) && !figma(s).owns(button: 3))
        #expect(figma(s).changes == 1)
    }

    /// Making it the same as everywhere takes it out of Figma's changes.
    @Test func theSameAgainIsNoChange() throws {
        var s = settings()
        let old = s
        for action in [SystemAction.undo, .missionControl] {
            figma(s).placing(try #require(ButtonWords(settings: figma(s).seen, parts: []).setting(.system(action), at: .press(4)))).apply(to: &s)
        }
        #expect(s == old)
        figma(s).placing(try #require(ButtonWords(settings: figma(s).seen, parts: []).setting(.system(.undo), at: .press(4)))).apply(to: &s)
        let back = try #require(figma(s).sameAgain(.button(4)))
        #expect(back.text == "Forward is the same as in every app again")
        back.apply(to: &s)
        #expect(s == old)
        #expect(figma(s).sameAgain(.button(4)) == nil)
    }

    /// Two buttons together are one list, so a job with another button shows on both of them.
    @Test func twoButtonsTogether() throws {
        var s = settings()
        figma(s).placing(try #require(ButtonWords(settings: figma(s).seen, parts: []).setting(nil, at: .with(3, 4)))).apply(to: &s)
        #expect(s.profiles[0].overrides.chords == [])
        #expect(s.chords.count == 1)
        #expect(figma(s).owns(button: 3) && figma(s).owns(button: 4))
        #expect(figma(s).changes == 1)
        try #require(figma(s).sameAgain(.button(3))).apply(to: &s)
        #expect(s.profiles[0].changesNothing)
    }

    @Test func theThumbWheelAndTheRing() throws {
        var s = settings()
        let old = s
        s.thumbWheel = nil
        figma(s).placing(try #require(ThumbWords(settings: figma(s).seen, deviceID: "mx").turning(to: .zoom))).apply(to: &s)
        #expect(s.thumbWheel == nil && figma(s).seen.thumbWheel == .zoom)
        #expect(figma(s).ownsThumbWheel)
        figma(s).placing(try #require(RingWords(settings: figma(s).seen, parts: []).choosing(.ringCount, option: 0))).apply(to: &s)
        #expect(s.ring == old.ring && s.profiles[0].ring?.slots.count == 4)
        #expect(figma(s).changes == 2)
    }

    /// Videos are the same in every app. A page that shows Figma's thumb wheel must not write Figma's job for everyone.
    @Test func whatIsTheSameEverywhereStaysThere() throws {
        var s = settings()
        figma(s).placing(try #require(ThumbWords(settings: figma(s).seen, deviceID: "mx").turning(to: .zoom))).apply(to: &s)
        figma(s).placing(try #require(ThumbWords(settings: figma(s).seen, deviceID: "mx").choosing(.thumbVideo, option: 1))).apply(to: &s)
        #expect(!s.mediaSeek)
        #expect(s.thumbWheel == nil)
        #expect(figma(s).seen.thumbWheel == .zoom)
        let change = figma(s).placing(try #require(words(figma(s)).choosing(.direction, option: 1)))
        #expect(!change.text.contains("Figma"))
        change.apply(to: &s)
        #expect(s.devices["mx"]?.reverseVertical == true)
    }

    @Test func aRingOfItsOwn() throws {
        var s = settings()
        #expect(!figma(s).ownsRing)
        let own = try #require(figma(s).ownRing(true))
        own.apply(to: &s)
        #expect(own.text == "Figma now has its own ring")
        #expect(s.profiles[0].ring == s.ring)
        #expect(figma(s).ownRing(true) == nil)
        try #require(figma(s).ownRing(false)).apply(to: &s)
        #expect(s.profiles[0].ring == nil)
        #expect(Scope(s, .every).ownRing(true) == nil)
    }

    /// One mouse has no place of its own until something is different there, and none is left behind by Undo.
    @Test func onlyOneMouse() throws {
        var s = settings()
        let old = s, mouse = Scope.Target.mouse("g304", name: "G304")
        #expect(Scope(s, mouse).seen == s)
        let change = Scope(s, mouse).placing(try #require(words(Scope(s, mouse)).choosing(feel: .fast)))
        #expect(change.text == "Scrolling is now Fast, on the G304")
        change.apply(to: &s)
        #expect(s.profiles.last?.match == .device("g304"))
        #expect(Scope(s, mouse).changes == 1)
        // The next change goes to the same place.
        Scope(s, mouse).placing(try #require(ThumbWords(settings: Scope(s, mouse).seen, deviceID: "g304").turning(to: .tabs))).apply(to: &s)
        #expect(s.profiles.count == 2)
        try #require(Scope(s, mouse).sameAgain(.thumbWheel)).apply(to: &s)
        change.undo(in: &s)
        #expect(s == old)
    }

    @Test func addingForgettingAndOff() throws {
        var s = settings()
        let old = s
        let adding = try #require(Scope.adding(.app("com.brave.Browser"), name: "Brave", to: s))
        adding.change.apply(to: &s)
        #expect(adding.change.text == "Brave can be different now")
        #expect(s.profiles.map(\.name) == ["Figma", "Brave"])
        #expect(Scope.adding(.app("com.brave.Browser"), name: "Brave", to: s) == nil)
        adding.change.undo(in: &s)
        #expect(s == old)

        let off = try #require(figma(s).turningOff(true))
        #expect(off.text == "Glyo is off in Figma")
        off.apply(to: &s)
        #expect(figma(s).isOff)
        try #require(figma(s).turningOff(false)).apply(to: &s)
        #expect(s == old)

        adding.change.apply(to: &s)
        let forget = try #require(figma(s).forgetting())
        #expect(forget.text == "Figma is the same as every app again")
        forget.apply(to: &s)
        #expect(s.profiles.map(\.name) == ["Brave"])
        forget.undo(in: &s)
        #expect(s.profiles.map(\.name) == ["Figma", "Brave"])
    }

    /// Something else was changed there meanwhile, in the other settings window.
    @Test func undoGivesUpOnceThePlaceChangedElsewhere() throws {
        var s = settings()
        let change = figma(s).placing(try #require(words(figma(s)).choosing(feel: .fast)))
        change.apply(to: &s)
        s.profiles[0].glyoOff = true
        #expect(!change.canUndo(in: s))
    }

    /// A slider for Figma is one change, back to where it began.
    /// Off since 1.0.5 is no change of how it works, so forgetting those leaves it off.
    @Test func forgettingAMousesChangesLeavesItOff() throws {
        var s = settings(), own = Profile(name: "G304", match: .device("g304"), glyoOff: true)
        own.overrides.scrolling = .init(preset: .fast)
        own.ring = ActionRingConfig(slots: [])
        s.profiles.append(own)
        let old = s, forget = try #require(Scope(s, .mouse("g304", name: "G304")).forgetting())
        #expect(forget.text == "The G304 is the same as every mouse again, and still off")
        forget.apply(to: &s)
        let left = try #require(s.profiles.last)
        #expect(left.glyoOff && left.overrides.isEmpty && left.ring == nil && left.id == own.id)
        // Nothing left to forget.
        #expect(Scope(s, .mouse("g304", name: "G304")).forgetting() == nil)
        forget.undo(in: &s)
        #expect(s == old)
    }

    @Test func aSliderForFigma() throws {
        var s = settings()
        let old = s
        let one = figma(s).placing(try #require(words(figma(s)).settingSpeed(1.1)))
        one.apply(to: &s)
        let two = figma(s).placing(try #require(words(figma(s)).settingSpeed(1.3))).continuing(one)
        two.apply(to: &s)
        two.undo(in: &s)
        #expect(s == old)
    }

    @Test func aPlaceThatIsGoneIsEveryApp() {
        let scope = Scope(settings(), .profile(UUID()))
        #expect(scope.isEvery)
        #expect(scope.turningOff(true) == nil && scope.forgetting() == nil)
    }

    // MARK: What the first screen says there

    @Test func theFirstScreenMarksWhatIsDifferent() throws {
        var s = settings()
        figma(s).placing(try #require(words(figma(s)).choosing(feel: .precise))).apply(to: &s)
        let parts = MouseParts.sample
        let wheel = PartSummary.make(try #require(parts.first { $0.kind == .wheel }), in: figma(s), deviceID: "mx", glyoOn: true)
        #expect(wheel.lines.first == .glyo("Precise scrolling"))
        let forward = PartSummary.make(try #require(parts.first { $0.kind == .forward }), in: figma(s), deviceID: "mx", glyoOn: true)
        #expect(!forward.isFilled && forward.lines.first?.text == "Mission Control")
        let pointer = PartSummary.make(try #require(parts.first { $0.kind == .pointer }), in: figma(s), deviceID: "mx", glyoOn: true)
        #expect(pointer.lines.last?.text == "Can’t be different per app")
        #expect(PartSummary.make(try #require(parts.first { $0.kind == .wheel }), in: figma(s), deviceID: "mx", glyoOn: false).isFilled == false)
    }

    @Test func theRingThere() {
        var s = settings()
        #expect(RingSummary.make(in: figma(s), parts: MouseParts.sample, deviceID: "mx", glyoOn: true).lines.map(\.text) == ["8 shortcuts around the pointer", "Opens with Back"])
        s.profiles[0].overrides.setBinding(ButtonBinding(button: 3), for: 3)
        let there = RingSummary.make(in: figma(s), parts: MouseParts.sample, deviceID: "mx", glyoOn: true)
        #expect(there.lines.last?.text == "No button opens it here")
        #expect(!there.isFilled)
    }

    // MARK: The line of places

    @Test func aFewPlacesKeepTheirNames() {
        #expect(PlaceRow(count: 2, picked: nil) == PlaceRow(shown: [0, 1], hidden: [], namesAll: true))
        #expect(PlaceRow(count: 5, picked: 3) == PlaceRow(shown: [0, 1, 2, 3, 4], hidden: [], namesAll: false))
    }

    /// The picked one is always there, whichever it is.
    @Test func sixPlacesHideTheLast() {
        #expect(PlaceRow(count: 6, picked: 0) == PlaceRow(shown: [0, 1, 2, 3], hidden: [4, 5], namesAll: false))
        #expect(PlaceRow(count: 7, picked: 5) == PlaceRow(shown: [0, 1, 2, 5], hidden: [3, 4, 6], namesAll: false))
    }

    /// What the page of a button says about every other app.
    @Test func whatItDoesEverywhereElse() throws {
        var s = settings()
        s.profiles[0].overrides.setBinding(ButtonBinding(button: 4, click: .system(.undo)), for: 4)
        // It's in no pair, or the pair would still follow every app.
        s.chords = []
        s.buttons[0].doubleClick = .system(.copy)
        #expect(figma(s).ownNote(button: 4, parts: MouseParts.sample) == .init(title: "In Figma, this whole button is its own",
            text: "In every other app it’s Mission Control, and 2 more jobs. If you change it there, Figma keeps the jobs above."))
        s.buttons = []
        s.chords = []
        #expect(figma(s).ownNote(button: 4, parts: MouseParts.sample)?.text == "In every other app it goes forward. If you change it there, Figma keeps the jobs above.")
        #expect(figma(s).ownNote(button: 3, parts: MouseParts.sample) == nil)
    }

    // MARK: Two buttons together are kept apart on their own

    /// Only what Press and Hold do is Brave's own. Back and Forward together still follow every app.
    @Test func aButtonOfItsOwnDoesNotKeepItsPair() throws {
        var s = settings()
        let id = s.profiles[0].id
        s.profiles[0].overrides.setBinding(ButtonBinding(button: 4, click: .system(.copy)), for: 4)
        func figma() -> Scope { Scope(s, .profile(id)) }
        #expect(figma().owns(button: 4, .press) && !figma().owns(button: 4, .together))
        let note = try #require(figma().ownNote(button: 4, parts: []))
        #expect(note.title == "In Figma, what this button does alone is its own")
        #expect(note.text == "In every other app it’s Mission Control, and hold for Show desktop. If you change it there, Figma keeps it. Together with another button it’s the same as in every app.")
        // And it's true.
        s.chords = [ChordBinding(3, 4, action: .system(.emoji))]
        #expect(figma().seen.chords == s.chords)
    }

    @Test func aPairOfItsOwnDoesNotKeepTheButton() throws {
        var s = settings()
        s.profiles[0].overrides.chords = [ChordBinding(3, 4, action: .system(.emoji))]
        let figma = self.figma(s), note = try #require(figma.ownNote(button: 4, parts: []))
        #expect(!figma.owns(button: 4, .hold) && figma.owns(button: 4, .together))
        #expect(note.title == "In Figma, what this button does together with another one is its own")
        #expect(note.text == "In every other app it’s \(ButtonJobs.name(.system(.screenshot))) with Back. If you change it there, Figma keeps it. What it does alone is the same as in every app.")
        #expect(figma.sameAgain(.button(4)) != nil)
    }

    /// The pairs are one list. Once one of them is Figma's own, the others stay as they are too.
    @Test func theOtherPairsStayAsTheyAre() throws {
        var s = settings()
        s.chords.append(ChordBinding(5, 6, action: .system(.copy)))
        s.profiles[0].overrides.chords = [ChordBinding(3, 4, action: .system(.emoji)), ChordBinding(5, 6, action: .system(.copy))]
        let figma = self.figma(s), note = try #require(figma.ownNote(button: 5, parts: []))
        #expect(!figma.owns(button: 5, .together))
        #expect(note.title == "In Figma, two buttons together stay as they are")
        #expect(figma.sameAgain(.button(5)) == nil)
    }

    /// A pair that Figma doesn't have is a difference too.
    @Test func aPairThatIsGoneIsSaid() {
        var s = settings()
        s.profiles[0].overrides.chords = []
        let back = MousePart(kind: .back, spots: ["back"], buttons: [.init(spot: "back", number: 3, name: "Back")])
        s.buttons = []
        let summary = PartSummary.make(back, in: figma(s), deviceID: "mx", glyoOn: true)
        #expect(summary.lines == [.came("Goes back"), .glyo("Nothing with Forward")])
        // With a job of its own alone, only that one is marked.
        s.profiles[0].overrides.chords = nil
        s.profiles[0].overrides.setBinding(ButtonBinding(button: 3, click: .system(.copy)), for: 3)
        #expect(PartSummary.make(back, in: figma(s), deviceID: "mx", glyoOn: true).lines.map(\.byGlyo) == [true, false])
    }
}

extension MouseParts {
    /// A mouse with a part of every kind that the tests ask about.
    static let sample: [MousePart] = [
        .init(kind: .wheel, spots: ["wheel"], buttons: [.init(spot: "wheel", number: 2, name: "Wheel")]),
        .init(kind: .forward, spots: ["forward"], buttons: [.init(spot: "forward", number: 4, name: "Forward")]),
        .init(kind: .back, spots: ["back"], buttons: [.init(spot: "back", number: 3, name: "Back")]),
        .init(kind: .pointer, spots: [], buttons: []),
    ]
}
