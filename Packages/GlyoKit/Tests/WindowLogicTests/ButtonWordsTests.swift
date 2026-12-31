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
    .init(kind: .sideButtons, spots: ["side1", "side2"], buttons: [.init(spot: "side1", number: 7, name: "Side button 1"), .init(spot: "side2", number: nil, name: "Side button 2")]),
    .init(kind: .pointer, spots: [], buttons: []),
]

private func words(_ buttons: [ButtonBinding] = [], chords: [ChordBinding] = []) -> ButtonWords {
    ButtonWords(settings: GlyoSettings(buttons: buttons, chords: chords), parts: parts)
}

private extension ButtonWords {
    func after(_ change: SettingChange?) throws -> ButtonWords {
        var next = self
        try #require(change).apply(to: &next.settings)
        return next
    }
    func lines(_ n: Int) -> [String] { rows(n).map { "\($0.how): \($0.byGlyo ? "[\($0.what)]" : "(\($0.what))")" } }
}

@Suite struct ButtonRowTests {
    @Test func theRowsOfTheDrawing() {
        let w = words([ButtonBinding(button: 4, click: .system(.missionControl), hold: .system(.showDesktop))])
        #expect(w.lines(4) == ["Press: [Mission Control]", "Hold: [Show desktop]"])
        #expect(w.free(4) == [.twice, .move, .scroll, .together])
    }

    /// Press always has a line, also when it does what the button always did.
    @Test func whatAPressDoesWithoutAJob() {
        #expect(words().lines(4) == ["Press: (Goes forward)"])
        #expect(words().lines(2) == ["Press: (Middle click)"])
        #expect(words().lines(24) == ["Press: (As the mouse came)"])
        #expect(words().lines(25) == ["Press: (Switches clicks and free spin)"])
        #expect(words().lines(7) == ["Press: (As the mouse came)"])
        #expect(words().free(4) == [.twice, .hold, .move, .scroll, .together])
    }

    /// Once Glyo looks after the thumb button, its own job stops.
    @Test func theThumbButtonWithOnlyAHoldDoesNothingOnAPress() {
        #expect(words([ButtonBinding(button: 24, hold: .system(.copy))]).lines(24) == ["Press: (Nothing)", "Hold: [Copy]"])
        #expect(words([ButtonBinding(button: 4, hold: .system(.copy))]).lines(4) == ["Press: (Goes forward)", "Hold: [Copy]"])
    }

    @Test func movingScrollingAndTwoTogether() {
        let w = words([ButtonBinding(button: 4, dragToPan: true, wheelLayer: .zoom)], chords: [ChordBinding(3, 4, action: .system(.spotlight)), ChordBinding(4, 7, action: .system(.copy))])
        #expect(w.lines(4) == ["Press: (Goes forward)", "Press and move: [Drags the page]", "Press and scroll: [Zooms]", "With Back: [Search Mac]", "With Side button 1: [Copy]"])
        #expect(w.lines(3) == ["Press: (Goes back)", "With Forward: [Search Mac]"])
        // Every row knows what a click on it changes.
        #expect(w.rows(4).map(\.place) == [.press(4), nil, nil, .with(4, 3), .with(4, 7)])
    }

    @Test func otherButtonsToPressItWith() {
        #expect(words().partners(of: 4).map(\.number) == [2, 25, 3, 24, 7])
        #expect(words(chords: [ChordBinding(3, 4, action: .system(.copy))]).partners(of: 4).map(\.number) == [2, 25, 24, 7])
        let two = ButtonWords(settings: GlyoSettings(), parts: [parts[0], parts[7]])
        #expect(two.free(2) == [.twice, .hold, .move, .scroll])
    }
}

@Suite struct ButtonChangeTests {
    @Test func aNewJobAndBack() throws {
        let w = words([ButtonBinding(button: 4, click: .system(.missionControl), hold: .system(.showDesktop))])
        let change = try #require(w.setting(.openApp(path: "/Applications/Slack.app"), at: .press(4)))
        #expect(change.text == "Forward now opens Slack")
        var s = w.settings
        change.apply(to: &s)
        #expect(s.binding(for: 4) == ButtonBinding(button: 4, click: .openApp(path: "/Applications/Slack.app"), hold: .system(.showDesktop)))
        #expect(change.canUndo(in: s))
        // Another button changed since: this one can still go back, and the other stays.
        s.buttons.append(ButtonBinding(button: 3, click: .actionRing))
        #expect(change.canUndo(in: s))
        change.undo(in: &s)
        #expect(s.binding(for: 4) == w.settings.binding(for: 4))
        #expect(s.binding(for: 3).click == .actionRing)
    }

    @Test func theSameButtonChangedSomewhereElse() throws {
        let change = try #require(words().setting(.system(.copy), at: .press(4)))
        var s = GlyoSettings()
        change.apply(to: &s)
        s.buttons = [ButtonBinding(button: 4, click: .system(.paste))]
        #expect(!change.canUndo(in: s))
    }

    @Test func pickingWhatItAlreadyDoesChangesNothing() {
        #expect(words([ButtonBinding(button: 4, click: .system(.copy))]).setting(.system(.copy), at: .press(4)) == nil)
        #expect(words().setting(nil, at: .press(4)) == nil)
    }

    @Test func whatUndoSaysForEveryWay() {
        #expect(words().setting(.actionRing, at: .press(3))?.text == "Back now opens the ring")
        #expect(words().setting(.system(.copy), at: .press(2))?.text == "Pressing the wheel now copies")
        #expect(words().setting(.system(.copy), at: .press(24))?.text == "The thumb button now copies")
        #expect(words().setting(.system(.copy), at: .twice(4))?.text == "Pressing Forward twice now copies")
        #expect(words().setting(.system(.copy), at: .hold(4))?.text == "Holding Forward now copies")
        #expect(words().setting(.system(.copy), at: .move(24, .up))?.text == "Moving up with the thumb button now copies")
        #expect(words().setting(.system(.copy), at: .with(4, 3))?.text == "Pressing Forward with Back now copies")
        #expect(words().scrolling(.zoom, with: 4)?.text == "Holding Forward while you scroll now zooms")
    }

    @Test func takingAJobAway() throws {
        let w = words([ButtonBinding(button: 4, click: .system(.copy), hold: .system(.paste))], chords: [ChordBinding(3, 4, action: .system(.cut))])
        #expect(w.setting(nil, at: .press(4))?.text == "Forward goes forward again")
        #expect(w.setting(nil, at: .hold(4))?.text == "Holding Forward has no job now")
        #expect(try w.after(w.setting(nil, at: .with(4, 3))).settings.chords.isEmpty)
        // The last job gone: nothing is left in the settings.
        var one = words([ButtonBinding(button: 4, click: .system(.copy))])
        one = try one.after(one.setting(nil, at: .press(4)))
        #expect(one.settings.buttons.isEmpty)
    }

    /// The buttons are kept in order, as today's settings write them.
    @Test func buttonsStayInOrder() throws {
        let w = try words([ButtonBinding(button: 2, click: .system(.copy)), ButtonBinding(button: 24, click: .system(.copy))])
        #expect(try w.after(w.setting(.system(.cut), at: .press(4))).settings.buttons.map(\.button) == [2, 4, 24])
    }

    /// Glyo takes the button over for its new job, so the wheel's own switch would be lost.
    @Test func theButtonBehindTheWheelKeepsItsSwitch() throws {
        var w = try words().after(words().setting(.system(.copy), at: .hold(25)))
        #expect(w.settings.binding(for: 25).click == .logitech(.toggleWheelMode))
        #expect(w.lines(25) == ["Press: [Switches clicks and free spin]", "Hold: [Copy]"])
        // "Back to normal" on Press keeps it too, and with nothing else left the button is the mouse's own again.
        w = try w.after(w.setting(.system(.cut), at: .press(25)))
        w = try w.after(w.setting(nil, at: .press(25)))
        #expect(w.settings.binding(for: 25).click == .logitech(.toggleWheelMode))
        w = try w.after(w.setting(nil, at: .hold(25)))
        #expect(w.settings.buttons.isEmpty)
        // Together with another button Glyo needs it as well.
        w = try words().after(words().setting(.system(.copy), at: .with(4, 25)))
        #expect(w.settings.binding(for: 25).click == .logitech(.toggleWheelMode))
        #expect(try w.after(w.normalAgain(4)).settings == GlyoSettings())
    }

    /// Someone's older setup, where the switch was already lost, isn't changed by a job on another button.
    @Test func otherButtonsLeaveItAlone() throws {
        let w = words([ButtonBinding(button: 25, hold: .system(.copy))])
        #expect(try w.after(w.setting(.system(.cut), at: .press(4))).settings.binding(for: 25).click == nil)
    }

    @Test func fourJobsOrDragging() throws {
        var w = words([ButtonBinding(button: 24, dragLeft: .system(.spaceLeft))])
        #expect(w.moves(24).map(\.action) == [nil, .system(.spaceLeft), nil, nil])
        w = try w.after(w.draggingThePage(24))
        #expect(w.settings.binding(for: 24) == ButtonBinding(button: 24, dragToPan: true))
        #expect(w.lines(24).last == "Press and move: [Drags the page]")
        // One direction chosen: dragging the page ends, or the two would fight.
        let one = try w.after(w.setting(.system(.copy), at: .move(24, .right)))
        #expect(one.settings.binding(for: 24) == ButtonBinding(button: 24, dragRight: .system(.copy)))
        w = try w.after(w.fourJobs(24))
        #expect(w.moves(24).map(\.action) == [.system(.missionControl), .system(.spaceLeft), .system(.spaceRight), .system(.appExpose)])
        #expect(w.fourJobs(24) == nil)
        w = try w.after(w.noMoves(24))
        #expect(w.settings.buttons.isEmpty)
        #expect(w.noMoves(24) == nil)
    }

    @Test func aNormalButtonAgain() throws {
        let w = words([ButtonBinding(button: 3, click: .system(.cut)), ButtonBinding(button: 4, click: .system(.copy))], chords: [ChordBinding(3, 4, action: .system(.paste))])
        #expect(w.normalTitle(4) == "Make Forward a normal Forward button again")
        let change = try #require(w.normalAgain(4))
        #expect(change.text == "Forward is a normal Forward button again")
        let next = try w.after(change)
        #expect(next.settings.buttons.map(\.button) == [3])
        #expect(next.settings.chords.isEmpty)
        var s = next.settings
        change.undo(in: &s)
        #expect(s == w.settings)
        #expect(words().normalAgain(4) == nil)
    }

    @Test func theListForScrolling() {
        let w = words([ButtonBinding(button: 4, wheelLayer: .volume)])
        let options = w.scrollOptions(4)
        #expect(options.map(\.title) == ["Zooms", "Changes the volume", "Changes the brightness", "Switches tabs", "Undoes and redoes", "Scrolls sideways", "Skips in a video"])
        #expect(options.filter(\.isOn).map(\.title) == ["Changes the volume"])
        #expect(w.scrolling(nil, with: 4)?.text == "Holding Forward while you scroll has no job now")
    }
}

@Suite struct JobCatalogTests {
    @Test func everyActionOfTodayIsInTheList() {
        var all = Set(JobCatalog.mostUsed)
        for group in JobGroup.allCases { all.formUnion(JobCatalog.sections(group, wheelSwitch: true, sensorSteps: true).flatMap(\.actions)) }
        #expect(SystemAction.allCases.allSatisfy { all.contains(.system($0)) })
        #expect(MediaKey.allCases.allSatisfy { all.contains(.media($0)) })
        #expect(MouseAction.allCases.allSatisfy { all.contains(.mouse($0)) })
        #expect(LogitechAction.allCases.allSatisfy { all.contains(.logitech($0)) })
        #expect(all.contains(.actionRing))
    }

    @Test func aMouseWithoutThoseThingsDoesNotOfferThem() {
        let actions = JobCatalog.sections(.mouse, wheelSwitch: false, sensorSteps: false).flatMap(\.actions)
        #expect(actions == [.mouse(.middleClick), .mouse(.back), .mouse(.forward)])
    }

    @Test func searching() {
        let apps = [JobCatalog.App(name: "Slack", path: "/Applications/Slack.app"), .init(name: "Safari", path: "/Applications/Safari.app")]
        func find(_ q: String) -> [GlyoAction] { JobCatalog.find(q, apps: apps, wheelSwitch: true, sensorSteps: true) }
        #expect(find("sla").first == .openApp(path: "/Applications/Slack.app"))
        #expect(find("vol").prefix(2) == [.media(.volumeUp), .media(.volumeDown)])
        // What it does, not only what it's called.
        #expect(find("dictionary") == [.system(.lookUp)])
        #expect(find("ring").contains(.actionRing))
        #expect(find("  ").isEmpty)
        #expect(find("zzz").isEmpty)
    }

    /// No action may be without a sentence of its own.
    @Test func everyActionHasAVerb() {
        #expect(SystemAction.allCases.allSatisfy { ButtonJobs.does(.system($0)).first?.isLowercase == true })
        #expect(ButtonJobs.does(.keyboardShortcut(KeyShortcut(keyCode: 40, modifiers: KeyShortcut.command, keyLabel: "K"))) == "presses ⌘K")
        #expect(ButtonJobs.does(.menuCommand(MenuCommand(app: nil, appName: nil, path: ["File", "Save"]))) == "chooses Save")
    }
}
