import CoreGraphics
import GlyoModel
import Testing
@testable import WindowLogic

private let parts: [MousePart] = [
    .init(kind: .wheel, spots: ["middle"], buttons: [.init(spot: "middle", number: 2, name: "Wheel")]),
    .init(kind: .behindWheel, spots: ["smartshift"], buttons: [.init(spot: "smartshift", number: 25, name: "Button behind the wheel")]),
    .init(kind: .thumbWheel, spots: ["thumbwheel"], buttons: [.init(spot: "thumbwheel", number: 26, name: "Thumb wheel")]),
    .init(kind: .forward, spots: ["forward"], buttons: [.init(spot: "forward", number: 4, name: "Forward")]),
    .init(kind: .back, spots: ["back"], buttons: [.init(spot: "back", number: 3, name: "Back")]),
    .init(kind: .thumbButton, spots: ["gesture"], buttons: [.init(spot: "gesture", number: 24, name: "Thumb button")]),
    .init(kind: .pointer, spots: [], buttons: []),
]

private let brave = RingSlot.action(.openApp(path: "/Applications/Brave.app")), slack = RingSlot.action(.openApp(path: "/Applications/Slack.app"))

private func words(_ buttons: [ButtonBinding] = [], chords: [ChordBinding] = [], ring: ActionRingConfig = .default, group: Int? = nil) -> RingWords {
    var s = GlyoSettings(buttons: buttons, chords: chords)
    s.ring = ring
    return RingWords(settings: s, parts: parts, group: group)
}

private extension RingWords {
    func after(_ change: SettingChange?) throws -> RingWords {
        var next = self
        try #require(change).apply(to: &next.settings)
        return next
    }
    func choose(_ word: WindowWord, _ title: String) -> SettingChange? {
        options(for: word).firstIndex { $0.title == title }.flatMap { choosing(word, option: $0) }
    }
    func lines(_ word: WindowWord) -> [String] { options(for: word).map { "\($0.isOn ? "*" : "")\($0.title)\($0.detail.isEmpty ? "" : ": \($0.detail)")" } }
}

@Suite struct RingOpenerTests {
    @Test func theSentenceSaysWhichButton() {
        #expect(words([ButtonBinding(button: 3, click: .actionRing)]).opens.plain == "It opens when you [press] [Back].")
        #expect(words([ButtonBinding(button: 24, hold: .actionRing)]).opens.plain == "It opens when you [hold] [the thumb button].")
        #expect(words().opens.plain == "It opens with (no button).")
        #expect(words().detail == "It opens around the pointer. Pick a button and it’s ready.")
        #expect(words([ButtonBinding(button: 3, click: .actionRing)]).detail == "It opens around the pointer.")
    }

    @Test func twoButtonsAndOtherWays() {
        let two = words([ButtonBinding(button: 3, click: .actionRing), ButtonBinding(button: 4, hold: .actionRing)])
        // In the order the mouse is gone through: Forward comes before Back there, but the list begins with Back.
        #expect(two.opens.plain == "It opens when you [press] [Back].")
        #expect(two.alsoOpens?.plain == "It also opens when you [hold] [Forward].")
        #expect(two.otherWays == nil)
        #expect(words().alsoOpens == nil)
        // Ways that aren't in the sentence are still said.
        let odd = words([ButtonBinding(button: 3, doubleClick: .actionRing), ButtonBinding(button: 24, dragUp: .actionRing)], chords: [ChordBinding(3, 4, action: .actionRing)])
        #expect(odd.opens.plain == "It opens with (no button).")
        #expect(odd.otherWays == "It does open when you press Back twice, move up with the thumb button or press Back with Forward.")
    }

    /// Drawing 25.
    @Test func noButtonListsWhatHoldingEachOneCosts() {
        let w = words([ButtonBinding(button: 4, click: .system(.missionControl), hold: .system(.showDesktop)), ButtonBinding(button: 24, click: .system(.missionControl)),
                       ButtonBinding(button: 2, click: .system(.spotlight))])
        #expect(w.lines(.ringButton) == ["*No button", "Hold Back: A short press still goes back", "Hold Forward: Takes the place of Show desktop",
                                         "Hold the thumb button: A short press stays Mission Control", "Hold the wheel: A short press stays Search Mac",
                                         "Hold the button behind the wheel: A short press still switches the wheel"])
    }

    @Test func aPressCostsWhatTheButtonDid() {
        let w = words([ButtonBinding(button: 3, click: .actionRing), ButtonBinding(button: 24, click: .system(.missionControl))])
        #expect(w.lines(.ringButton) == ["No button: The ring keeps its bubbles", "*Press Back", "Press Forward: It doesn’t go forward any more", "Press the thumb button: Takes the place of Mission Control",
                                         "Press the wheel: It isn’t a middle click any more", "Press the button behind the wheel: It doesn’t switch the wheel any more"])
        #expect(w.lines(.ringWay) == ["*Press", "Hold: A short press goes back again"])
    }

    @Test func pickingAnotherButtonMovesTheRing() throws {
        let w = words([ButtonBinding(button: 3, click: .actionRing, doubleClick: .system(.copy))])
        let change = w.choose(.ringButton, "Press Forward"), after = try w.after(change)
        #expect(change?.text == "Forward now opens the ring")
        #expect(after.settings.binding(for: 3) == ButtonBinding(button: 3, doubleClick: .system(.copy)))
        #expect(after.settings.binding(for: 4).click == .actionRing)
        var back = after.settings
        change?.undo(in: &back)
        #expect(back == w.settings)
    }

    @Test func pressBecomesHold() throws {
        let w = words([ButtonBinding(button: 3, click: .actionRing)])
        let after = try w.after(w.choose(.ringWay, "Hold"))
        #expect(after.settings.binding(for: 3) == ButtonBinding(button: 3, hold: .actionRing))
        #expect(after.opens.plain == "It opens when you [hold] [Back].")
        #expect(w.choosing(.ringWay, option: 0) == nil)
    }

    @Test func noButtonAgain() throws {
        let w = words([ButtonBinding(button: 3, click: .actionRing)])
        let change = w.choose(.ringButton, "No button"), after = try w.after(change)
        #expect(after.settings.buttons.isEmpty)
        #expect(change?.text == "No button opens the ring now")
        #expect(after.opener == nil)
        // The second one stays when the first goes.
        let two = words([ButtonBinding(button: 3, click: .actionRing), ButtonBinding(button: 4, hold: .actionRing)])
        let one = try two.after(two.choose(.ringButton, "No button"))
        #expect(one.opens.plain == "It opens when you [hold] [Forward].")
        #expect(two.choose(.ringButton2, "No button")?.text == "Holding Forward doesn’t open the ring any more")
    }

    /// Glyo has to take the button behind the wheel, so its press keeps switching the wheel.
    @Test func theButtonBehindTheWheelKeepsSwitching() throws {
        let w = words(), after = try w.after(w.choose(.ringButton, "Hold the button behind the wheel"))
        #expect(after.settings.binding(for: 25) == ButtonBinding(button: 25, click: .logitech(.toggleWheelMode), hold: .actionRing))
        let gone = try after.after(after.choose(.ringButton, "No button"))
        #expect(gone.settings.buttons.isEmpty)
    }
}

@Suite struct RingShapeTests {
    private let ring = ActionRingConfig(slots: [brave, slack, .action(.system(.copy)), nil, .action(.system(.closeTab)), .group(RingGroup(slots: [.system(.emoji)]))])

    @Test func howManyAndHowBig() throws {
        let w = words(ring: ring)
        #expect(w.shape.plain == "The ring has [6 bubbles] and is [medium].")
        #expect(w.start.plain == "On a link or marked text, it starts with [copy and search].")
        #expect(w.lines(.ringCount) == ["4 bubbles: Without Close tab and More", "5 bubbles: Without More", "*6 bubbles", "7 bubbles", "8 bubbles"])
        let eight = try w.after(w.choose(.ringCount, "8 bubbles"))
        #expect(eight.settings.ring.slots.count == 8 && Array(eight.settings.ring.slots.prefix(6)) == ring.slots)
        #expect(w.choose(.ringCount, "8 bubbles")?.text == "The ring now has 8 bubbles")
        #expect(try w.after(w.choose(.ringSize, "Large")).settings.ring.size == .large)
        #expect(w.choose(.ringSize, "Large")?.text == "The ring is now large")
        let own = w.choose(.ringContext, "Your bubbles")
        #expect(try w.after(own).settings.ring.contextFirst == false)
        #expect(own?.text == "On a link or marked text, the ring now starts with your bubbles")
    }

    @Test func aBubbleAndUndo() throws {
        let w = words(ring: ring), change = w.setting(.action(.openApp(path: "/Applications/Figma.app")), at: .init(3))
        #expect(change?.text == "That bubble now opens Figma")
        var s = try w.after(change).settings
        #expect(s.ring.slots[3] == .action(.openApp(path: "/Applications/Figma.app")))
        #expect(change?.canUndo(in: s) == true)
        change?.undo(in: &s)
        #expect(s == w.settings)
        #expect(w.setting(nil, at: .init(0))?.text == "Brave is off the ring")
        #expect(w.setting(nil, at: .init(3)) == nil)
        #expect(w.setting(.smart(.apps), at: .init(0))?.text == "That bubble now shows your open apps")
        // Changed somewhere else since: nothing to undo.
        s.ring.size = .large
        #expect(change?.canUndo(in: s) == false)
    }

    @Test func swapping() throws {
        let w = words(ring: ring)
        #expect(try w.after(w.swapping(0, 1)).settings.ring.slots.prefix(2) == [slack, brave])
        #expect(w.swapping(0, 1)?.text == "Brave and Slack changed places")
        #expect(w.swapping(0, 3)?.text == "Brave has a new place")
        #expect(w.swapping(3, 0)?.text == "Brave has a new place")
        #expect(w.swapping(2, 2) == nil)
        #expect(w.swapping(2, 9) == nil)
    }

    @Test func addingAnApp() throws {
        let figma = "/Applications/Figma.app", w = words(ring: ring)
        let added = w.adding(app: figma)
        #expect(added.change?.text == "Figma is on the ring now")
        #expect(added.note == nil)
        #expect(w.adding(app: "/Applications/Slack.app").note == "Slack is on the ring already.")
        let full = words(ring: ActionRingConfig(slots: Array(repeating: brave, count: 7) + [.group(RingGroup(slots: []))]))
        #expect(full.adding(app: figma).change?.text == "The ring is full, so Figma went into More")
        let packed = words(ring: ActionRingConfig(slots: Array(repeating: brave, count: 8))).adding(app: figma)
        #expect(packed.change == nil)
        #expect(packed.note == "The ring is full. Empty a bubble, or let one hold more bubbles, then add Figma.")
    }

    @Test func startingOver() throws {
        let start = ActionRingConfig.default.seedingApps(["/Applications/Brave.app"])
        #expect(words(ring: ring).resetting(to: start)?.text == "The ring is as it came again")
        #expect(words(ring: start).resetting(to: start) == nil)
    }

    @Test func whatABubbleIs() {
        #expect(RingWords.Kind(brave) == .app)
        #expect(RingWords.Kind(.action(.system(.copy))) == .action)
        #expect(RingWords.Kind(.group(RingGroup(slots: []))) == .group)
        #expect(RingWords.Kind(.smart(.apps)) == .smart)
        #expect(RingWords.Kind(nil) == .nothing)
        #expect(RingWords.Kind.allCases.map(\.title) == ["Opens an app", "Does something", "Holds more bubbles", "Fills itself", "Nothing"])
    }
}

@Suite struct RingGroupTests {
    private let ring = ActionRingConfig(slots: [brave, .group(RingGroup(name: "Tools", slots: [.system(.emoji), nil, .system(.copy), nil, .system(.undo)])), nil, nil])

    @Test func aBubbleBecomesAGroupAndKeepsItsJob() throws {
        let after = try words(ring: ring).after(words(ring: ring).holdingMore(at: 0))
        #expect(after.settings.ring.slots[0] == .group(RingGroup(name: "More", slots: [.openApp(path: "/Applications/Brave.app"), nil, nil, nil])))
        #expect(words(ring: ring).holdingMore(at: 1) == nil)
    }

    @Test func itsNameItsBubblesAndHowMany() throws {
        let w = words(ring: ring, group: 1)
        #expect(w.groupSize?.plain == "It holds [5 bubbles].")
        #expect(try w.after(w.choose(.groupCount, "4 bubbles")).settings.ring.slots[1]?.group?.slots.count == 4)
        #expect(w.lines(.groupCount).first == "4 bubbles: Without Undo")
        #expect(w.choose(.groupCount, "6 bubbles")?.text == "Tools now holds 6 bubbles")
        #expect(try w.after(w.naming("Work", at: 1)).settings.ring.slots[1]?.title == "Work")
        #expect(w.naming("Work", at: 1)?.text == "That group is called Work now")
        // Without a name it would be a bubble nobody can read.
        #expect(try w.after(w.naming("  ", at: 1)).settings.ring.slots[1]?.title == "More")
        let copy = w.setting(.action(.system(.paste)), at: .init(1, inside: 1))
        #expect(copy?.text == "A bubble in Tools now pastes")
        #expect(try w.after(copy).settings.ring.slots[1]?.group?.slots[1] == .system(.paste))
        #expect(w.setting(nil, at: .init(1, inside: 0))?.text == "A bubble in Tools is empty now")
        // Without a group there's nothing to say about its size.
        #expect(words(ring: ring).groupSize == nil)
        #expect(words(ring: ring, group: 0).options(for: .groupCount).isEmpty)
    }
}

@Suite struct RingLayoutTests {
    private let layout = RingLayout(count: 8, radius: 104)

    @Test func clockwiseFromTheTop() {
        #expect(hypot(layout.place(0).x, layout.place(0).y + 104) < 0.001)
        #expect(hypot(layout.place(2).x - 104, layout.place(2).y) < 0.001)
        #expect(layout.side(0) == .inside && layout.side(4) == .inside)
        #expect(layout.side(1) == .right && layout.side(6) == .left)
    }

    @Test func itLandsOnTheBubbleItIsThrownAt() {
        let at2 = layout.place(2), at1 = layout.place(1)
        // Put down on a bubble.
        #expect(layout.landing(of: 0, at: CGPoint(x: at2.x - 10, y: at2.y + 5), speed: .zero) == 2)
        #expect(layout.over(CGPoint(x: at2.x - 10, y: at2.y + 5), from: 0) == 2)
        // Let go beside everything: home.
        #expect(layout.landing(of: 0, at: .zero, speed: .zero) == nil)
        // Back over its own place: home.
        #expect(layout.landing(of: 0, at: layout.place(0), speed: .zero) == nil)
        // Thrown from the middle to the right.
        #expect(layout.landing(of: 0, at: .zero, speed: CGVector(dx: 900, dy: 0)) == 2)
        // Too fast counts as 2200 points a second, and the last bubble on the way is the one.
        #expect(layout.landing(of: 0, at: .zero, speed: CGVector(dx: 90000, dy: 0)) == 2)
        #expect(layout.landing(of: 6, at: CGPoint(x: at1.x - 60, y: at1.y), speed: CGVector(dx: 500, dy: 0)) == 1)
    }
}
