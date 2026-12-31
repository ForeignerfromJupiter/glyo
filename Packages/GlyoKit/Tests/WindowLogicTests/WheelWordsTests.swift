import DeviceKit
import Foundation
import GlyoModel
import Testing
@testable import WindowLogic

private func wheel(_ change: (inout GlyoSettings) -> Void = { _ in }, spin: LogitechDeviceState.Wheel? = .init(freeSpinning: false, autoDisengage: 16),
                   steps: Int? = 15, others: [String] = []) -> WheelWords {
    var s = GlyoSettings()
    s.scrolling.modifiers = ScrollModifiers(precision: .option, turbo: .control, horizontal: .shift)
    change(&s)
    return WheelWords(settings: s, deviceID: "m", mouseName: "MX Master 3S", wheel: spin, stepsPerClick: steps,
                      switchButton: 25, buttonNames: [3: "Back", 4: "Forward", 25: "the button behind it"], otherSmoothMice: others)
}

private extension WheelWords {
    var all: [String] { groups.flatMap(\.sentences).map(\.plain) }
    /// Picks the option with this title and hands back what changed.
    func pick(_ word: Word, _ title: String) throws -> SettingChange {
        let i = try #require(options(for: word).firstIndex { $0.title == title }, "no option \(title)")
        return try #require(choosing(word, option: i))
    }
    func after(_ change: SettingChange) -> WheelWords {
        var next = self
        change.apply(to: &next.settings)
        return next
    }
}

/// `[word]` is Glyo's work, `(word)` is as the mouse came: the same marks as in the drawings.
@Suite struct WheelSentenceTests {
    @Test func theSentencesOfTheDrawing() {
        #expect(wheel().groups.map(\.title) == ["How the page moves", "How the wheel turns", "Over a video"])
        #expect(wheel().groups.map(\.place) == [.everyApp, .thisMouse, .everyMouse])
        #expect(wheel().all == [
            "When you spin fast, each click goes [further].",
            "After a flick, the page [drifts to a slow stop].",
            "While you scroll, [⌥ Option] makes small steps, [⌃ Control] makes big steps and [⇧ Shift] goes sideways.",
            "The wheel (clicks, and spins free on a flick), until you press the button behind it.",
            "The page moves (the way your Mac is set) and [smoothly].",
            "Glyo reads the wheel (once per click).",
            "With the pointer on a video, the wheel [changes the volume].",
            "If a video slides under the pointer, [the page finishes first].",
        ])
    }

    @Test(arguments: [(0.0, "as far as a slow one"), (0.05, "a little further"), (0.8, "a little further"), (0.81, "further"), (1.3, "further"),
                      (1.31, "much further"), (2.2, "much further"), (2.21, "as far as it can"), (3.0, "as far as it can")])
    func aWordForEveryAcceleration(value: Double, word: String) {
        #expect(wheel { $0.scrolling.tuning.acceleration = value }.all[0] == "When you spin fast, each click goes [\(word)].")
    }

    /// Off, or on with its length at zero: the page stops either way, so the words say so.
    @Test func howThePageStops() {
        #expect(wheel { $0.scrolling.glideCurve = .trackpad }.all[1].contains("[slows down like a trackpad]"))
        #expect(wheel { $0.scrolling.tuning.momentum = false }.all[1].contains("[stops at once]"))
        #expect(wheel { $0.scrolling.tuning.glide = 0.04 }.all[1].contains("[stops at once]"))
    }

    @Test func aKeyNobodyChose() {
        #expect(wheel { $0.scrolling.modifiers.horizontal = nil }.all[2].hasSuffix("and (no key) goes sideways."))
    }

    @Test func whatTheWheelIsSetTo() {
        #expect(wheel(spin: .init(freeSpinning: true, autoDisengage: 16)).all[3].hasPrefix("The wheel (always spins free)"))
        #expect(wheel(spin: .init(freeSpinning: false, autoDisengage: 0xFF)).all[3].hasPrefix("The wheel (always clicks)"))
        // Chosen here: it's Glyo's work, also right after the mouse's own button said something else.
        #expect(wheel({ $0.devices["m"] = .init(logitech: .init(wheelMode: .ratchet)) }, spin: .init(freeSpinning: true, autoDisengage: 16)).all[3].hasPrefix("The wheel [always clicks]"))
        // Only how hard a flick has to be was chosen.
        #expect(wheel { $0.devices["m"] = .init(logitech: .init(smartShiftThreshold: 40)) }.all[3].hasPrefix("The wheel [clicks, and spins free on a flick]"))
        // A mouse without free spin has no such sentence.
        #expect(!wheel(spin: nil).all.contains { $0.hasPrefix("The wheel (") || $0.hasPrefix("The wheel [") })
    }

    @Test func whichButtonSwitchesTheWheel() {
        #expect(wheel { $0.buttons = [ButtonBinding(button: 25, click: .system(.copy))] }.all[3] == "The wheel (clicks, and spins free on a flick).")
        #expect(wheel { $0.buttons = [ButtonBinding(button: 25, click: .system(.copy)), ButtonBinding(button: 4, click: .logitech(.toggleWheelMode))] }.all[3]
            == "The wheel (clicks, and spins free on a flick), until you press Forward.")
        // Only holding it has a job, so a press still switches.
        #expect(wheel { $0.buttons = [ButtonBinding(button: 25, hold: .system(.copy))] }.all[3].hasSuffix("until you press the button behind it."))
        // A button this mouse doesn't have.
        #expect(wheel { $0.buttons = [ButtonBinding(button: 25, click: .system(.copy)), ButtonBinding(button: 9, click: .logitech(.toggleWheelMode))] }.all[3]
            == "The wheel (clicks, and spins free on a flick).")
    }

    @Test func directionAndFinerSteps() {
        let w = wheel { $0.devices["m"] = .init(reverseVertical: true, logitech: .init(hiResWheel: true)) }
        #expect(w.all[4] == "The page moves [the opposite way] and [smoothly].")
        #expect(w.all[5] == "Glyo reads the wheel [15 times per click].")
        #expect(wheel(steps: 8).options(for: .finerSteps)[1].title == "8 times per click")
        #expect(!wheel(steps: nil).all.contains { $0.hasPrefix("Glyo reads") })
    }

    @Test func noVolumeNoSlidingVideo() {
        let w = wheel { $0.mediaVolume = false }
        #expect(w.all.last == "With the pointer on a video, the wheel (scrolls the page).")
        #expect(wheel { $0.mediaVolumeWaits = false }.all.last == "If a video slides under the pointer, [the volume changes at once].")
    }

    /// Smooth scrolling is off for this mouse: one note instead of words that would do nothing.
    @Test func inJumps() {
        let w = wheel({ $0.devices["m"] = .init(smoothScrolling: false) }, others: ["G304"])
        #expect(!w.isSmooth)
        #expect(w.groups[0].sentences.isEmpty)
        #expect(w.jumpsNote == "Smooth scrolling is off for the MX Master 3S, so the feel, speed, glide and special keys do nothing on it. It still works on the G304.")
        #expect(w.groups[1].sentences.map(\.plain)[1...] == ["The page moves (the way your Mac is set) and (in jumps).", "Glyo reads the wheel once per click."])
        #expect(w.after(w.makingItSmooth()).isSmooth)
        #expect(wheel { $0.devices["m"] = .init(smoothScrolling: false) }.jumpsNote.hasSuffix("do nothing on it."))
    }
}

@Suite struct WheelChoiceTests {
    @Test func theOneInUseIsMarkedAndPickingItChangesNothing() {
        let w = wheel()
        for word in WheelWords.Word.allCases where word.page == .wheel {
            let options = w.options(for: word)
            #expect(options.count { $0.isOn } == 1, "\(word)")
            #expect(w.choosing(word, option: options.firstIndex { $0.isOn }!) == nil, "\(word)")
        }
    }

    @Test func everyOptionSaysTheSentenceItMakes() throws {
        for word in WheelWords.Word.allCases {
            let w = wheel()
            for i in w.options(for: word).indices {
                guard let change = w.choosing(word, option: i) else { continue }
                #expect(w.after(change).options(for: word)[i].isOn, "\(word) \(i)")
                #expect(!change.text.isEmpty && !change.text.hasSuffix("."))
            }
        }
    }

    @Test func fastSpins() throws {
        let change = try wheel().pick(.fastSpin, "Much further")
        #expect(change.text == "A fast spin now goes much further")
        #expect(wheel().after(change).settings.scrolling.tuning.acceleration == 1.6)
        #expect(wheel().options(for: .fastSpin).map(\.title) == ["As far as a slow one", "A little further", "Further", "Much further", "As far as it can"])
    }

    @Test func pickingAWayToStopTurnsGlideOnAgain() throws {
        let off = wheel { $0.scrolling.choose(.noGlide) }
        let change = try off.pick(.flickEnd, "Slows down like a trackpad")
        let s = off.after(change).settings.scrolling
        #expect(s.glideCurve == .trackpad && s.tuning.momentum && s.tuning.glide == 1)
        #expect(s.preset == .noGlide)
        #expect(change.text == "The page now slows down like a trackpad")
        // A length someone chose is kept.
        let short = wheel { $0.scrolling.tuning.momentum = false; $0.scrolling.tuning.glide = 0.6 }
        #expect(try short.after(short.pick(.flickEnd, "Drifts to a slow stop")).settings.scrolling.tuning.glide == 0.6)
        #expect(try wheel().after(wheel().pick(.flickEnd, "Stops at once")).settings.scrolling.parameters.momentumEnabled == false)
    }

    @Test func aKeyHasOneJob() throws {
        let w = wheel(), options = w.options(for: .smallKey)
        #expect(options.map(\.title) == ["⌥ Option", "⌃ Control", "⌘ Command", "⇧ Shift", "No key"])
        #expect(options.map(\.detail) == ["", "Takes it from big steps, which then has no key", "", "Takes it from sideways, which then has no key", "Small steps are off"])
        let taken = try w.pick(.smallKey, "⇧ Shift")
        #expect(taken.text == "Shift now makes small steps. Sideways has no key")
        #expect(w.after(taken).settings.scrolling.modifiers == ScrollModifiers(precision: .shift, turbo: .control, horizontal: nil))
        #expect(try w.pick(.smallKey, "⌘ Command").text == "Command now makes small steps")
        #expect(try w.pick(.sidewaysKey, "⌥ Option").text == "Option now goes sideways. Small steps have no key")
        #expect(try w.pick(.smallKey, "No key").text == "Small steps now have no key")
        #expect(try w.pick(.sidewaysKey, "No key").text == "Sideways now has no key")
    }

    @Test func thisMouseOnly() throws {
        let w = wheel()
        #expect(try w.pick(.turning, "Always clicks").text == "The wheel now always clicks")
        #expect(try w.after(w.pick(.turning, "Always clicks")).settings.devices["m"]?.logitech?.wheelMode == .ratchet)
        #expect(try w.after(w.pick(.direction, "The opposite way")).settings.devices["m"]?.reverseVertical == true)
        #expect(try w.after(w.pick(.smoothness, "In jumps")).settings.devices["m"]?.smoothScrolling == false)
        #expect(try w.after(w.pick(.finerSteps, "15 times per click")).settings.devices["m"]?.logitech?.hiResWheel == true)
        // The numbers of another mouse stay as they are.
        #expect(try w.after(w.pick(.turning, "Always clicks")).settings.devices["other"] == nil)
    }

    @Test func howHardAFlick() {
        #expect(wheel(spin: .init(freeSpinning: false, autoDisengage: 24)).flickForce == 24)
        #expect(wheel { $0.devices["m"] = .init(logitech: .init(smartShiftThreshold: 70)) }.flickForce == 70)
        #expect(wheel().settingFlickForce(10).text == "A soft flick now sets it spinning")
        #expect(wheel().settingFlickForce(90).text == "Only a hard flick now sets it spinning")
        // Moving the slider is also choosing this way of turning, so it isn't lost when the mouse was never set.
        let s = wheel().after(wheel().settingFlickForce(90)).settings.logitech(for: "m")
        #expect(s.smartShiftThreshold == 90 && s.wheelMode == .smartShift)
        #expect(wheel().clickStrength == nil)
        #expect(wheel(spin: .init(freeSpinning: false, autoDisengage: 16, torque: 55, supportsTorque: true)).clickStrength == 55)
    }

    @Test func theFeelPage() {
        #expect(wheel().ownTuning == nil)
        #expect(wheel { $0.scrolling.tuning.speed = 1.25 }.ownTuning == "Natural, with your own speed.")
        #expect(wheel { $0.scrolling.tuning.speed = 1.25; $0.scrolling.tuning.glide = 0.3 }.ownTuning == "Natural, with your own speed and glide.")
        #expect(wheel { $0.scrolling.tuning = .init(speed: 1.2, acceleration: 2, glide: 0.3, momentum: true) }.ownTuning == "Natural, with your own speed, glide and fast spins.")
        let noGlide = wheel { $0.scrolling.choose(.noGlide); $0.scrolling.tuning.momentum = true; $0.scrolling.tuning.glide = 1 }
        #expect(noGlide.ownTuning == "No glide, with your own glide.")
        #expect(noGlide.backToPlainTitle == "Back to Plain No Glide")
        #expect(noGlide.after(noGlide.backToPlain()).settings.scrolling.matchesPreset)
        #expect(wheel().choosing(feel: .fast)?.text == "Scrolling is now Fast")
        #expect(wheel().choosing(feel: .noGlide)?.text == "Scrolling now has no glide")
        #expect(wheel().choosing(feel: .natural) == nil)
        // Choosing the feel you have, after moving a slider, brings back its own numbers.
        #expect(wheel { $0.scrolling.tuning.speed = 1.25 }.choosing(feel: .natural)?.text == "Scrolling is now plain Natural")
        #expect(wheel().speedPercent == 43)
        #expect(wheel().settingSpeed(2)?.text == "Speed is now 100%")
        #expect(wheel().settingSpeed(9)?.text == "Speed is now 100%")
        #expect(wheel().settingSpeed(1) == nil)
        #expect(wheel().settingGlide(0.8)?.text == "Glide is now 40%")
        #expect(wheel().settingGlide(0)?.text == "The page now stops at once")
        let off = wheel().after(wheel().switchingGlide(on: false))
        #expect(!off.glides && off.settings.scrolling.tuning.glide == 1)
        #expect(off.after(off.switchingGlide(on: true)).glides)
        #expect(noGlide.after(noGlide.choosing(feel: .noGlide)!).switchingGlide(on: true).text == "The page now glides")
    }
}

@Suite struct UndoTests {
    @Test func undoPutsBackOnlyWhatChanged() throws {
        let w = wheel()
        let change = try w.pick(.turning, "Always clicks")
        var s = w.after(change).settings
        // Meanwhile, something else changed in another window.
        s.offMice = ["x"]
        s.buttons = [ButtonBinding(button: 4, click: .system(.copy))]
        s.devices["m"]?.nickname = "Desk"
        #expect(change.canUndo(in: s))
        change.undo(in: &s)
        #expect(s.offMice == ["x"] && s.buttons.count == 1 && s.devices["m"]?.nickname == "Desk")
        #expect(s.logitech(for: "m").isEmpty)
    }

    @Test func anUntouchedMouseLeavesNothingBehind() throws {
        let w = wheel(), change = try w.pick(.direction, "The opposite way")
        var s = w.after(change).settings
        change.undo(in: &s)
        #expect(s == w.settings)
        #expect(s.devices["m"] == nil)
    }

    /// Changed again somewhere else since: putting back the old value would undo that instead.
    @Test func aLaterChangeElsewhereEndsTheUndo() throws {
        let w = wheel(), change = try #require(w.choosing(feel: .fast))
        var s = w.after(change).settings
        s.scrolling.choose(.precise)
        #expect(!change.canUndo(in: s))
    }

    @Test func videoSettings() throws {
        let w = wheel(), change = try w.pick(.videoWheel, "Scrolls the page")
        #expect(change.text == "Over a video, the wheel now scrolls the page")
        var s = w.after(change).settings
        #expect(!s.mediaVolume)
        change.undo(in: &s)
        #expect(s == w.settings)
    }

    /// One drag of a slider is one change: Undo goes back to where it started, not to the last pixel.
    @Test func aDragIsOneChange() throws {
        var w = wheel()
        let first = try #require(w.settingSpeed(1.2))
        w = w.after(first)
        let second = try #require(w.settingSpeed(1.5))
        w = w.after(second)
        let whole = second.continuing(first)
        #expect(whole.text == second.text)
        var s = w.settings
        whole.undo(in: &s)
        #expect(s.scrolling.tuning.speed == 1)
        // Dragged back to where it was: nothing changed.
        let back = try #require(w.settingSpeed(1))
        #expect(back.continuing(whole).isNothing)
    }

    /// Settings that were never set say "leave the wheel alone", so putting them back writes nothing to the mouse.
    /// The wheel's own old values have to travel with the change.
    @Test func theWheelItselfNeedsItsOldValues() throws {
        let before = LogitechDeviceState.Wheel(freeSpinning: false, autoDisengage: 16)
        let w = wheel(spin: before)
        #expect(try w.pick(.turning, "Always clicks").wheelBefore == before)
        #expect(w.settingFlickForce(80).wheelBefore == before)
        #expect(try w.pick(.direction, "The opposite way").wheelBefore == nil)
        #expect(w.choosing(feel: .fast)?.wheelBefore == nil)
        // A drag keeps the values from before it.
        var later = w
        later.wheel = .init(freeSpinning: false, autoDisengage: 40)
        #expect(later.settingFlickForce(80).continuing(w.settingFlickForce(40)).wheelBefore == before)
    }
}
