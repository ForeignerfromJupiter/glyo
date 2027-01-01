import DeviceKit
import Foundation
import GlyoModel
import Testing
@testable import WindowLogic

/// What people really do halfway through a change. Undo must take back exactly what its words say.
@Suite struct EditsTests {
    private let g304 = Scope.Target.mouse("g304", name: "G304")

    private func words(_ s: GlyoSettings, _ e: Edits) -> WheelWords {
        WheelWords(settings: Scope(s, e.target).seen, deviceID: "g304", mouseName: "G304", wheel: nil, stepsPerClick: nil, switchButton: nil, buttonNames: [:], otherSmoothMice: [])
    }
    private func speed(_ v: Double, _ e: inout Edits, _ s: inout GlyoSettings) throws {
        // The page shows nothing new when it's the same already.
        if let new = words(s, e).settingSpeed(v) { e.drag(new, of: .speed, in: &s) }
    }
    private func name(_ text: String, _ e: inout Edits, _ s: inout GlyoSettings) {
        if let new = MouseName.change(to: text, of: "g304", named: "G304", in: s) { e.drag(new, of: .mouseName("g304"), in: &s) }
    }
    private func group(_ text: String, _ e: inout Edits, _ s: inout GlyoSettings) {
        if let new = RingWords(settings: s, parts: [], group: 0).naming(text, at: 0) { e.drag(new, of: .groupName(0), in: &s) }
    }
    private func withGroup() -> GlyoSettings {
        var s = GlyoSettings()
        s.ring.slots[0] = .group(RingGroup(name: "More", slots: [.system(.copy), .system(.paste)]))
        return s
    }

    // MARK: Where it goes

    @Test func anUnpluggedMouseTakesItsPlaceWithIt() throws {
        var s = GlyoSettings(), e = Edits()
        e.pick(g304)
        e.shows(mouse: "g304")
        #expect(e.target == g304)
        // Unplugged: the other mouse stands there now.
        e.shows(mouse: "mx")
        #expect(e.target == .every)
        try speed(1.5, &e, &s)
        #expect(s.profiles.isEmpty && s.scrolling.tuning.speed == 1.5)
        // And with no mouse at all.
        e.pick(g304)
        e.shows(mouse: nil)
        #expect(e.target == .every)
    }

    @Test func anAppStaysPickedWhateverMouseIsThere() {
        let id = UUID()
        var e = Edits()
        e.pick(.profile(id))
        e.shows(mouse: "mx")
        #expect(e.target == .profile(id))
    }

    @Test func unpluggedHalfwayThroughADrag() throws {
        var s = GlyoSettings(), e = Edits()
        let old = s
        e.pick(g304)
        try speed(1.5, &e, &s)
        e.shows(mouse: "mx")
        try speed(1.6, &e, &s)
        #expect(s.scrolling.tuning.speed == 1.6 && s.profiles.count == 1)
        e.undo(in: &s)
        #expect(s.scrolling == old.scrolling && s.profiles.count == 1)
    }

    // MARK: One drag for one mouse

    @Test func aDragPastTheSharedValueIsStillOneChange() throws {
        var s = GlyoSettings(), e = Edits()
        let old = s, shared = s.scrolling.tuning.speed
        e.pick(g304)
        for v in [shared + 0.3, shared + 0.1, shared, shared - 0.1, shared - 0.3] { try speed(v, &e, &s) }
        e.endDrag()
        #expect(s.profiles.count == 1)
        e.undo(in: &s)
        #expect(s == old)
    }

    @Test func theSameWhenItHadItsOwnBefore() throws {
        var s = GlyoSettings(), e = Edits()
        let shared = s.scrolling.tuning.speed
        var mine = Profile(name: "My G304", match: ProfileMatch(kind: .device, ids: ["g304", "g304-cable"]))
        mine.overrides.scrolling = s.scrolling
        mine.overrides.scrolling?.tuning.speed = shared + 0.5
        s.profiles = [mine, Profile(name: "Figma", match: .app("figma"))]
        let old = s
        e.pick(g304)
        for v in [shared + 0.2, shared, shared - 0.2] { try speed(v, &e, &s) }
        e.endDrag()
        // The same place, with its name, its other number and its seat in the list.
        #expect(s.profiles.map(\.id) == old.profiles.map(\.id))
        #expect(s.profiles[0].name == "My G304" && s.profiles[0].match == mine.match)
        e.undo(in: &s)
        #expect(s == old)
    }

    @Test func aDragThatEndsOnTheSharedValueLeavesNothing() throws {
        var s = GlyoSettings(), e = Edits()
        let old = s, shared = s.scrolling.tuning.speed
        e.pick(g304)
        for v in [shared + 0.3, shared] { try speed(v, &e, &s) }
        e.endDrag()
        #expect(s == old && e.change == nil)
    }

    // MARK: Cut off halfway

    @Test func typingASecondThingAndTypingOn() {
        var s = withGroup(), e = Edits()
        group("Wor", &e, &s)
        let named = s
        // No Return. The number of bubbles is changed instead.
        e.make(RingWords(settings: s, parts: [], group: nil).choosing(.ringCount, option: 0)!, in: &s)
        let counted = s
        group("Work", &e, &s)
        #expect(e.change?.text == "That group is called Work now")
        e.undo(in: &s)
        #expect(s == counted)
        #expect(s.ring.slots.count != named.ring.slots.count)
    }

    @Test func aSliderThatWasNeverLetGoAndAName() throws {
        var s = GlyoSettings(), e = Edits()
        try speed(1.5, &e, &s)
        let dragged = s
        // Esc: the page is gone and nobody said the drag ended.
        name("Desk", &e, &s)
        #expect(e.change?.text == "This mouse is called Desk now")
        e.undo(in: &s)
        #expect(s == dragged)
    }

    @Test func twoSlidersWithoutAnEndBetween() throws {
        var s = GlyoSettings(), e = Edits()
        try speed(1.5, &e, &s)
        let dragged = s
        e.drag(try #require(words(s, e).settingGlide(0.9)), of: .glide, in: &s)
        e.undo(in: &s)
        #expect(s == dragged)
    }

    @Test func somethingElseChangedItMeanwhile() throws {
        var s = GlyoSettings(), e = Edits()
        try speed(1.5, &e, &s)
        // The other Settings window, or the menu.
        s.scrolling.tuning.speed = 0.7
        let theirs = s
        try speed(1.6, &e, &s)
        e.undo(in: &s)
        #expect(s == theirs)
    }

    @Test func undoWhileTypingAndTypingOn() {
        var s = GlyoSettings(), e = Edits()
        let old = s
        name("Desk", &e, &s)
        e.undo(in: &s)
        #expect(s == old)
        name("Work", &e, &s)
        name("Work 2", &e, &s)
        e.undo(in: &s)
        #expect(s == old)
    }

    @Test func aWholeNameIsOneChange() {
        var s = GlyoSettings(), e = Edits()
        let old = s
        for text in ["D", "De", "Des", "Desk"] { name(text, &e, &s) }
        #expect(e.change?.text == "This mouse is called Desk now")
        e.undo(in: &s)
        #expect(s == old)
    }

    // MARK: Undo and the mouse itself

    @Test func undoSaysWhenTheMouseStaysAsItIs() {
        var change = SettingChange(text: "", before: .logitech("mx", nil), after: .logitech("mx", .init(wheelMode: .freeSpin)))
        var now = LogitechDeviceState()
        now.wheel = .init(freeSpinning: true, autoDisengage: 12, autoDisengageDefault: 10)
        // Nothing of the mouse was touched.
        #expect(change.leftOnMouse(now, name: "MX", besideAnotherApp: false) == nil)
        // It already is how it was.
        change.wheelBefore = .init(freeSpinning: true, autoDisengage: 12)
        #expect(change.leftOnMouse(now, name: "MX", besideAnotherApp: false) == nil)
        change.wheelBefore = .init(freeSpinning: false, autoDisengage: 12)
        #expect(change.leftOnMouse(now, name: "MX", besideAnotherApp: false) == "Your settings are back. The MX itself stays as it is for now, because Glyo is in safe mode and leaves every mouse alone.")
        #expect(change.leftOnMouse(now, name: "MX", besideAnotherApp: true) == "Your settings are back. The MX itself stays as it is while another mouse app is running, and follows once that one is closed.")
        now.wheel = change.wheelBefore
        now.dpi = .init(current: 1000, defaultValue: 1000, choices: [1000, 2000])
        change.sensorBefore = .init(dpi: 2000, reportRateMs: nil)
        #expect(change.leftOnMouse(now, name: "MX", besideAnotherApp: false) != nil)
    }

    @Test func pickingAnotherPlaceEndsTheDrag() throws {
        var s = GlyoSettings(), e = Edits()
        try speed(1.5, &e, &s)
        let everywhere = s
        e.pick(g304)
        try speed(1.7, &e, &s)
        #expect(s.scrolling.tuning.speed == 1.5)
        e.undo(in: &s)
        #expect(s == everywhere)
    }

    // MARK: Arrow keys and VoiceOver: one step at a time

    private func step(_ v: Double, at time: Double, _ e: inout Edits, _ s: inout GlyoSettings) throws {
        if let new = words(s, e).settingSpeed(v) { e.drag(new, of: .speed, at: time, in: &s) }
        e.rest(at: time)
    }

    @Test func quickStepsAreOneChange() throws {
        var s = GlyoSettings(), e = Edits()
        let old = s
        for (i, v) in [1.1, 1.2, 1.3].enumerated() { try step(v, at: 10 + Double(i) * 0.8, &e, &s) }
        #expect(s.scrolling.tuning.speed == 1.3)
        e.undo(in: &s)
        #expect(s == old)
    }

    @Test func stepsAfterAPauseAreTheirOwn() throws {
        var s = GlyoSettings(), e = Edits()
        try step(1.1, at: 10, &e, &s)
        let between = s
        try step(1.2, at: 11.5, &e, &s)
        e.undo(in: &s)
        #expect(s == between)
    }

    /// Two sliders, or something else in between, are never one change, however quick.
    @Test func quickStepsOnTwoThingsStayApart() throws {
        var s = GlyoSettings(), e = Edits()
        try step(1.1, at: 10, &e, &s)
        let between = s
        let glide = try #require(words(s, e).settingGlide(1.4))
        e.drag(glide, of: .glide, at: 10.2, in: &s)
        e.rest(at: 10.2)
        #expect(e.change?.text == glide.text)
        e.undo(in: &s)
        #expect(s == between)
        try step(1.2, at: 10.4, &e, &s)
        e.undo(in: &s)
        #expect(s == between)
    }

    /// Undo goes with the window.
    @Test func aClosedWindowForgets() throws {
        var s = GlyoSettings(), e = Edits()
        e.pick(g304)
        try speed(1.5, &e, &s)
        let now = s
        e.forget()
        #expect(e.change == nil && s == now && e.target == g304)
        #expect(e.undo(in: &s) == nil)
    }
}
