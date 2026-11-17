import GlideModel
import Testing
@testable import ActionEngine

private func triggers(click: UInt16 = 0, double: UInt16 = 0, hold: UInt16 = 0, up: UInt16 = 0, down: UInt16 = 0,
                      left: UInt16 = 0, right: UInt16 = 0, pan: Bool = false, wheel: UInt8 = 0) -> ButtonTriggers {
    var t = ButtonTriggers()
    t.click = click; t.doubleClick = double; t.hold = hold
    t.dragUp = up; t.dragDown = down; t.dragLeft = left; t.dragRight = right
    t.dragToPan = pan; t.wheelLayer = wheel
    return t
}

private func effects(_ o: ButtonRecognizer.Output) -> [ButtonRecognizer.Effect] {
    [o.first, o.second].compactMap { $0 }
}

@Suite struct ButtonRecognizerTests {
    @Test func unboundButtonsPassUntouched() {
        var r = ButtonRecognizer()
        #expect(r.down(button: 2, triggers: ButtonTriggers(), chordAction: 0, at: 0).decision == .pass)
        #expect(r.drag(deltaX: 50, deltaY: 0, at: 0.1).decision == .pass)
        #expect(r.up(button: 2, at: 0.2).decision == .pass)
    }

    @Test func clickFiresOnRelease() {
        var r = ButtonRecognizer()
        #expect(r.down(button: 3, triggers: triggers(click: 7), chordAction: 0, at: 0).decision == .swallow)
        let up = r.up(button: 3, at: 0.1)
        #expect(up.decision == .swallow)
        #expect(effects(up) == [.fire(7)])
        #expect(r.isIdle)
    }

    @Test func doubleClickWaitsThenResolves() {
        var r = ButtonRecognizer()
        let t = triggers(click: 1, double: 2)
        _ = r.down(button: 2, triggers: t, chordAction: 0, at: 0)
        #expect(effects(r.up(button: 2, at: 0.08)).isEmpty, "a single click waits for a possible second")
        #expect(r.nextDeadline == 0.33)
        _ = r.down(button: 2, triggers: t, chordAction: 0, at: 0.15)
        #expect(effects(r.up(button: 2, at: 0.2)) == [.fire(2)])
        #expect(r.isIdle)
    }

    @Test func singleClickResolvesAtTheDeadline() {
        var r = ButtonRecognizer()
        _ = r.down(button: 2, triggers: triggers(click: 1, double: 2), chordAction: 0, at: 0)
        _ = r.up(button: 2, at: 0.05)
        #expect(effects(r.deadline(at: 0.2)).isEmpty, "too early")
        #expect(effects(r.deadline(at: 0.31)) == [.fire(1)])
        #expect(r.isIdle)
    }

    @Test func unboundClickWithOtherTriggersReplaysANormalClick() {
        var r = ButtonRecognizer()
        _ = r.down(button: 2, triggers: triggers(hold: 5), chordAction: 0, at: 0)
        #expect(effects(r.up(button: 2, at: 0.1)) == [.replayClick(button: 2)])
        var d = ButtonRecognizer()
        _ = d.down(button: 4, triggers: triggers(double: 9), chordAction: 0, at: 0)
        _ = d.up(button: 4, at: 0.05)
        #expect(effects(d.deadline(at: 0.4)) == [.replayClick(button: 4)])
    }

    @Test func holdFiresOnceAndSwallowsTheRelease() {
        var r = ButtonRecognizer()
        _ = r.down(button: 3, triggers: triggers(click: 1, hold: 4), chordAction: 0, at: 1.0)
        #expect(r.nextDeadline == 1.45)
        #expect(effects(r.deadline(at: 1.46)) == [.fire(4)])
        let release = r.up(button: 3, at: 2.0)
        #expect(release.decision == .swallow)
        // M6: the release is reported (no action fires), so the action ring can choose on release.
        #expect(effects(release) == [.holdEnd])
        #expect(r.isIdle)
    }

    @Test func dragGesturesPickTheDominantDirection() {
        for (dx, dy, expected) in [(30.0, 2.0, UInt16(14)), (-30, 5, 13), (3, -40, 11), (1, 25, 12)] {
            var r = ButtonRecognizer()
            _ = r.down(button: 2, triggers: triggers(click: 1, up: 11, down: 12, left: 13, right: 14), chordAction: 0, at: 0)
            #expect(effects(r.drag(deltaX: dx / 3, deltaY: dy / 3, at: 0.05)).isEmpty, "below the threshold")
            let out = r.drag(deltaX: dx * 2 / 3, deltaY: dy * 2 / 3, at: 0.1)
            #expect(effects(out) == [.fire(expected)])
            #expect(effects(r.drag(deltaX: 100, deltaY: 100, at: 0.2)).isEmpty, "a gesture fires only once")
            #expect(effects(r.up(button: 2, at: 0.3)).isEmpty, "no click after a gesture")
        }
    }

    @Test func dragToPanStreamsDeltasAndEndsOnRelease() {
        var r = ButtonRecognizer()
        _ = r.down(button: 2, triggers: triggers(pan: true), chordAction: 0, at: 0)
        #expect(effects(r.drag(deltaX: 10, deltaY: 12, at: 0.02)) == [.panBegin, .pan(dx: 10, dy: 12)])
        #expect(effects(r.drag(deltaX: 3, deltaY: -1, at: 0.03)) == [.pan(dx: 3, dy: -1)])
        #expect(effects(r.up(button: 2, at: 0.1)) == [.panEnd])
    }

    @Test func plainDragOfABoundButtonBecomesANormalDrag() {
        var r = ButtonRecognizer()
        _ = r.down(button: 2, triggers: triggers(click: 1), chordAction: 0, at: 0)
        #expect(r.drag(deltaX: 20, deltaY: 0, at: 0.05).decision == .replaceWithDown(button: 2))
        #expect(r.drag(deltaX: 5, deltaY: 0, at: 0.06).decision == .pass)
        #expect(r.up(button: 2, at: 0.1).decision == .pass, "the app gets a normal press, drags and release")
    }

    @Test func sideButtonStillClicksWhenTheHandMoves() {
        // Ashik, Nov 13: the ring's Back button sometimes went Back. The hand moved 14 pt during the click.
        var r = ButtonRecognizer()
        var t = triggers(click: 7)
        t.keepsClickWhenMoved = true
        _ = r.down(button: 3, triggers: t, chordAction: 0, at: 0)
        #expect(r.drag(deltaX: 30, deltaY: 12, at: 0.05).decision == .swallow)
        #expect(r.drag(deltaX: 40, deltaY: 0, at: 0.08).decision == .swallow)
        let up = r.up(button: 3, at: 0.15)
        #expect(up.decision == .swallow)
        #expect(effects(up) == [.fire(7)], "release clicks, nothing reaches the app as Back")
    }

    @Test func compiledSideButtonsAndRingButtonsKeepTheirClick() {
        var s = GlideSettings()
        s.buttons = [ButtonBinding(button: 2, click: .actionRing), ButtonBinding(button: 3, click: .system(.missionControl)),
                     ButtonBinding(button: 4, click: .system(.missionControl))]
        let table = s.runtimeConfig(devices: []).buttons
        #expect(table[2].keepsClickWhenMoved, "the ring's button")
        #expect(table[3].keepsClickWhenMoved && table[4].keepsClickWhenMoved, "back and forward")
        s.buttons = [ButtonBinding(button: 2, click: .system(.missionControl))]
        #expect(!s.runtimeConfig(devices: []).buttons[2].keepsClickWhenMoved, "middle drags still reach apps")
    }

    @Test func chordFiresAndSwallowsBothReleases() {
        var r = ButtonRecognizer()
        _ = r.down(button: 3, triggers: triggers(click: 1), chordAction: 0, at: 0)
        let chord = r.down(button: 4, triggers: triggers(click: 2), chordAction: 30, at: 0.05)
        #expect(chord.decision == .swallow)
        #expect(effects(chord) == [.fire(30)])
        #expect(effects(r.up(button: 4, at: 0.2)).isEmpty)
        #expect(r.up(button: 4, at: 0.2).decision == .pass, "second release of an unrelated press passes")
        #expect(effects(r.up(button: 3, at: 0.25)).isEmpty, "no click for the first button either")
    }

    @Test func chordOnlyButtonsStillClickNormally() {
        var member = ButtonTriggers()
        member.chordMember = true
        var r = ButtonRecognizer()
        #expect(r.down(button: 3, triggers: member, chordAction: 0, at: 0).decision == .swallow)
        #expect(effects(r.up(button: 3, at: 0.1)) == [.replayClick(button: 3)])
        _ = r.down(button: 3, triggers: member, chordAction: 0, at: 1)
        #expect(effects(r.down(button: 4, triggers: member, chordAction: 9, at: 1.05)) == [.fire(9)])
    }

    @Test func wheelLayerTakesTheWheelOnlyWhileHeld() {
        var r = ButtonRecognizer()
        #expect(r.wheel(lines: 1, at: 0) == nil, "nothing held: normal scrolling")
        _ = r.down(button: 2, triggers: triggers(click: 1, wheel: 1), chordAction: 0, at: 0)
        #expect(effects(r.wheel(lines: 1, at: 0.1)!) == [.wheel(layer: 1, lines: 1)])
        #expect(effects(r.up(button: 2, at: 0.3)) == [.wheelLayerEnd(layer: 1)], "using the layer cancels the click")
        #expect(r.wheel(lines: 1, at: 0.4) == nil)
    }

    @Test func clickOnWheelLayerButtonWithoutWheelStillClicks() {
        var r = ButtonRecognizer()
        _ = r.down(button: 2, triggers: triggers(wheel: 1), chordAction: 0, at: 0)
        #expect(effects(r.up(button: 2, at: 0.1)) == [.replayClick(button: 2)], "middle click keeps working")
    }

    @Test func pendingClickIsFlushedWhenAnotherButtonIsPressed() {
        var r = ButtonRecognizer()
        _ = r.down(button: 2, triggers: triggers(click: 1, double: 2), chordAction: 0, at: 0)
        _ = r.up(button: 2, at: 0.05)
        let other = r.down(button: 3, triggers: triggers(click: 5), chordAction: 0, at: 0.1)
        #expect(effects(other) == [.fire(1)])
        #expect(effects(r.up(button: 3, at: 0.15)) == [.fire(5)])
    }

    @Test func cancelEndsPansAndClearsState() {
        var r = ButtonRecognizer()
        _ = r.down(button: 2, triggers: triggers(pan: true), chordAction: 0, at: 0)
        _ = r.drag(deltaX: 30, deltaY: 0, at: 0.05)
        #expect(r.cancel() == .panEnd)
        #expect(r.isIdle)
        #expect(r.up(button: 2, at: 0.1).decision == .pass)
    }
}
