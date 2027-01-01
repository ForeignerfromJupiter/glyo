import DeviceKit
import Foundation
import GlyoModel
import Profiles
import Testing
@testable import WindowLogic

/// A mouse with settings of its own, while "both mice" or an app is picked: what it really does, and what doesn't reach it.
@Suite struct OwnMouseTests {
    private let wheel = MousePart(kind: .wheel, spots: ["middle"], buttons: [.init(spot: "middle", number: 2, name: "Wheel")])
    private let back = MousePart(kind: .back, spots: ["back"], buttons: [.init(spot: "back", number: 3, name: "Back")])
    private let fast = GlyoSettings.Scrolling(preset: .fast)
    private let precise = GlyoSettings.Scrolling(preset: .precise)

    private func settings(_ change: (inout ProfileOverrides) -> Void = { _ in }, app: (inout ProfileOverrides) -> Void = { _ in }) -> GlyoSettings {
        var s = GlyoSettings(), mx = Profile(name: "MX", match: .device("mx")), figma = Profile(name: "Figma", match: .app("figma"))
        change(&mx.overrides)
        app(&figma.overrides)
        s.profiles = [mx, figma]
        return s
    }
    private func lines(_ part: MousePart, _ scope: Scope, on id: String = "mx") -> [String] { PartSummary.make(part, in: scope, deviceID: id, glyoOn: true).lines.map(\.text) }

    /// The picture of the mouse is about the mouse, whatever is picked at the bottom.
    @Test func thePictureShowsWhatThisMouseDoes() {
        let s = settings { $0.scrolling = fast; $0.setBinding(ButtonBinding(button: 3, click: .system(.copy)), for: 3) }
        #expect(lines(wheel, Scope(s, .every)) == ["Fast scrolling"])
        #expect(lines(back, Scope(s, .every)) == ["Copy"])
        #expect(lines(wheel, Scope(s, .every), on: "g304") == ["Natural scrolling"])
        #expect(lines(back, Scope(s, .every), on: "g304") == ["Goes back"])
    }

    /// The mouse wins over the app, so the app's sign would be a lie there.
    @Test func anAppThatDoesNotReachThisMouse() {
        let s = settings { $0.scrolling = fast } app: { $0.scrolling = precise }
        let figma = Scope(s, .profile(s.profiles[1].id)), here = PartSummary.make(wheel, in: figma, deviceID: "mx", glyoOn: true)
        #expect(here.lines.map(\.text) == ["Fast scrolling"] && !here.isFilled)
        let other = PartSummary.make(wheel, in: figma, deviceID: "g304", glyoOn: true)
        #expect(other.lines.map(\.text) == ["Precise scrolling"] && other.isFilled)
    }

    @Test func theRingOfThisMouse() {
        var s = settings()
        s.profiles[0].ring = ActionRingConfig(slots: Array(repeating: nil, count: 4))
        #expect(RingSummary.make(in: Scope(s, .every), parts: [], deviceID: "mx", glyoOn: true).lines[0].text == "4 shortcuts around the pointer")
        #expect(RingSummary.make(in: Scope(s, .every), parts: [], deviceID: "g304", glyoOn: true).lines[0].text == "\(s.ring.slots.count) shortcuts around the pointer")
    }

    @Test func aMouseThatWasRenamedSoundsRight() {
        var s = GlyoSettings()
        let scope = Scope(s, .mouse("mx", name: "MX Master 3S"))
        #expect(scope.onlyHere == "Only on the MX Master 3S")
        MouseName.change(to: "Desk mouse", of: "mx", named: "MX Master 3S", in: s)?.apply(to: &s)
        #expect(Scope(s, .mouse("mx", name: "MX Master 3S")).onlyHere == "Only on the Desk mouse")
    }

    // MARK: What a page says

    private func note(_ thing: Scope.Thing, _ scope: Scope, on id: String = "mx") -> Scope.Note? { scope.mouseNote(thing, by: id, named: "MX") }

    @Test func whatDoesNotReachThisMouseIsSaid() {
        let s = settings { $0.scrolling = fast; $0.setBinding(ButtonBinding(button: 3, click: .system(.copy)), for: 3); $0.thumbWheel = .init(layer: .volume) }
        let every = Scope(s, .every), figma = Scope(s, .profile(s.profiles[1].id))
        #expect(note(.scrolling, every) == .init(title: "The MX has its own scrolling", text: "What you change here works on your other mice, not on this one."))
        #expect(note(.scrolling, figma)?.text == "What you change here works in Figma on your other mice, not on this one.")
        #expect(note(.button(3), every)?.title == "The MX has its own jobs for this button")
        #expect(note(.thumbWheel, every)?.title == "The MX has its own job for turning this wheel")
        // The rest follows, and so does the other mouse.
        for thing in [Scope.Thing.button(4), .ring] { #expect(note(thing, every) == nil) }
        for thing in [Scope.Thing.scrolling, .button(3), .thumbWheel, .ring] { #expect(note(thing, every, on: "g304") == nil) }
        // Only this mouse: then it's what you see and change.
        #expect(note(.scrolling, Scope(s, .mouse("mx", name: "MX"))) == nil)
    }

    /// The same as everywhere by chance: it still doesn't follow.
    @Test func equalIsNotTheSameAsFollowing() {
        let s = settings { $0.scrolling = GlyoSettings().scrolling; $0.chords = [ChordBinding(3, 4, action: .system(.copy))] }
        #expect(note(.scrolling, Scope(s, .every)) != nil)
        #expect(note(.button(4), Scope(s, .every)) != nil)
        // A button that's in no pair loses nothing.
        #expect(note(.button(6), Scope(s, .every)) == nil)
    }

    /// A display wins over the mouse. Until something is changed there, the mouse does its own.
    @Test func aDisplayReachesTheMouseOnceItChanges() {
        var s = settings { $0.scrolling = fast }
        s.profiles.append(Profile(name: "Studio Display", match: .display("d")))
        func display() -> Scope { Scope(s, .profile(s.profiles[2].id)) }
        #expect(note(.scrolling, display())?.text == "This is what your other mice do. Change it here, and it works on this one too.")
        #expect(lines(wheel, display()) == ["Fast scrolling"])
        s.profiles[2].overrides.scrolling = precise
        #expect(note(.scrolling, display()) == nil)
        #expect(lines(wheel, display()) == ["Precise scrolling"])
    }

    @Test func aRingOfItsOwn() {
        var s = settings()
        s.profiles[0].ring = s.ring
        #expect(note(.ring, Scope(s, .every))?.title == "The MX has its own ring")
        s.profiles[1].ring = s.ring
        #expect(!RingSummary.make(in: Scope(s, .profile(s.profiles[1].id)), parts: [], deviceID: "mx", glyoOn: true).lines[0].byGlyo)
    }

    /// The window hears it from `MouseSwitch`, like the menu, and undoing puts a profile from 1.0.5 back as it was.
    @Test func aMouseThatIsOffIsTurnedOnAndBack() {
        var s = settings()
        s.profiles[0].glyoOff = true
        let old = s
        #expect(!Scope(s, .every).isOff(on: "mx") && !Scope(s, .mouse("mx", name: "MX")).isOff)
        #expect(MouseSwitch.chosenOff(in: s) == ["mx"])
        let on = SettingChange.offMice([], in: s, text: "")
        on.apply(to: &s)
        #expect(MouseSwitch.chosenOff(in: s).isEmpty && s.profiles[0].overrides == old.profiles[0].overrides)
        #expect(on.canUndo(in: s))
        on.undo(in: &s)
        #expect(s == old)
    }

    /// One sentence on two lines is read as one.
    @Test func whatAPartSoundsLike() {
        let locked = MousePart(kind: .behindWheel, spots: [], buttons: [.init(spot: "mode", number: nil, name: "Wheel mode")])
        let summary = PartSummary.make(locked, in: Scope(GlyoSettings(), .every), deviceID: "mx", glyoOn: true)
        #expect(summary.spoken == "Works inside the mouse, so Glyo can’t change it")
        #expect(PartSummary([.came("Goes back"), .glyo("Hold for Copy")], picture: .symbol("arrow.left")).spoken == "Goes back, Hold for Copy")
    }
}
