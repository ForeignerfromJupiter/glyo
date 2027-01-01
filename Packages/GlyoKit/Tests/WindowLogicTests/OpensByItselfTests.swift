@testable import DeviceKit
import Testing
@testable import WindowLogic

/// The window opens without being asked for two reasons only, once for each, and never into somebody's typing.
@Suite struct OpensByItselfTests {
    private func now(_ at: Double = 100, allowed: Bool = true, working: Bool = true, new: [OpensByItself.Mouse] = [], key: Double = 600, asked: Bool = false,
                     window: OpensByItself.Window = .closed) -> OpensByItself.Now {
        .init(time: at, isAllowed: allowed, isWorking: allowed && working, newMice: new, sinceKey: key, isInFront: asked, window: window)
    }
    private let travel = OpensByItself.Mouse(id: "USB-1234-0001-port1", model: "1234-0001")

    @Test func nothingToSayNothingOpens() {
        var rule = OpensByItself()
        #expect(rule.next(now()) == .no)
    }

    @Test func aMissingPermissionOpensItOncePerLaunch() {
        var rule = OpensByItself()
        #expect(rule.next(now(allowed: false)) == .open(.permission, takesKeyboard: true))
        #expect(rule.next(now(101, allowed: false)) == .no)
        // Allowed, and taken away again: the sign in the menu bar says it. The window doesn't come back.
        #expect(rule.next(now(200)) == .no)
        #expect(rule.next(now(300, allowed: false)) == .no)
        // The next launch.
        var later = OpensByItself(met: rule.met)
        #expect(later.next(now(allowed: false)) == .open(.permission, takesKeyboard: true))
    }

    @Test func itWaitsForABreakInTheTyping() {
        var rule = OpensByItself()
        #expect(rule.next(now(100, allowed: false, key: 0.2)) == .wait)
        #expect(rule.next(now(101, allowed: false, key: 4.9)) == .wait)
        // Stopped a moment ago: it's there, but the next keys still go where they went before.
        #expect(rule.next(now(106, allowed: false, key: 5)) == .open(.permission, takesKeyboard: false))
        var calm = OpensByItself()
        #expect(calm.next(now(100, allowed: false, key: 30)) == .open(.permission, takesKeyboard: true))
    }

    /// Someone opened Glyo by hand, perhaps by typing its name: that's what they wait for.
    @Test func openedByHandItDoesntWait() {
        var rule = OpensByItself()
        #expect(rule.next(now(allowed: false, key: 0.1, asked: true)) == .open(.permission, takesKeyboard: true))
    }

    /// A mouse needs a moment until Glyo knows what it is, so one that's only new for a second isn't.
    @Test func aNewMouseOpensItOnceAndForAll() {
        var rule = OpensByItself()
        #expect(rule.next(now(100, new: [travel])) == .wait)
        #expect(rule.next(now(101, new: [travel])) == .wait)
        #expect(rule.next(now(102, new: [travel])) == .open(.newMouse(travel.id), takesKeyboard: true))
        #expect(rule.next(now(103, new: [travel])) == .no)
        #expect(rule.met == ["1234-0001"])
        // Unplugged and back, in another port, after a restart: it was said once.
        let elsewhere = OpensByItself.Mouse(id: "USB-1234-0001-port2", model: "1234-0001")
        #expect(rule.next(now(200, new: [])) == .no)
        #expect(rule.next(now(210, new: [elsewhere])) == .no)
        var later = OpensByItself(met: rule.met)
        #expect(later.next(now(100, new: [travel])) == .no)
        #expect(later.next(now(110, new: [travel])) == .no)
    }

    @Test func aMouseThatGlyoKnowsAfterAMomentIsntNew() {
        var rule = OpensByItself()
        #expect(rule.next(now(100, new: [travel])) == .wait)
        #expect(rule.next(now(101)) == .no)
        // And seen again much later, it gets its moment again.
        #expect(rule.next(now(500, new: [travel])) == .wait)
        #expect(rule.met.isEmpty)
    }

    /// Setup listens to the buttons, and that needs the permission. So the permission comes first.
    @Test func thePermissionComesBeforeTheMouse() {
        var rule = OpensByItself()
        #expect(rule.next(now(100, allowed: false, new: [travel])) == .open(.permission, takesKeyboard: true))
        #expect(rule.next(now(103, allowed: false, new: [travel])) == .no)
        #expect(rule.met.isEmpty)
        // Allowed: the window is still there, showing the whole mouse, so it goes on to the new one.
        #expect(rule.next(now(110, new: [travel], window: .free)) == .wait)
        #expect(rule.next(now(112, new: [travel], window: .free)) == .open(.newMouse(travel.id), takesKeyboard: true))
    }

    /// Paused, in safe mode, or stepped aside: it's said when Glyo works again.
    @Test func notWhileGlyoIsPaused() {
        var rule = OpensByItself()
        #expect(rule.next(now(100, working: false, new: [travel])) == .no)
        #expect(rule.next(now(130, working: false, new: [travel])) == .no)
        #expect(rule.next(now(140, new: [travel])) == .wait)
        #expect(rule.next(now(142, new: [travel])) == .open(.newMouse(travel.id), takesKeyboard: true))
    }

    /// In the middle of something in the window, it doesn't jump to another mouse. That one says "New" at the top.
    @Test func neverIntoAPageInUse() {
        var rule = OpensByItself()
        #expect(rule.next(now(100, new: [travel], window: .inUse)) == .wait)
        #expect(rule.next(now(102, new: [travel], window: .inUse)) == .no)
        // Closing the window doesn't bring it back a second later.
        #expect(rule.next(now(110, new: [travel], window: .closed)) == .no)
        // It was never shown by itself, so the next launch may.
        #expect(rule.met.isEmpty)
    }

    /// The window shows a missing permission by itself wherever you are, so there's nothing to open.
    @Test func aPermissionThatGoesWhileTheWindowIsOpen() {
        var rule = OpensByItself()
        #expect(rule.next(now(100, allowed: false, window: .free)) == .no)
        #expect(rule.next(now(200, allowed: false)) == .no)
    }

    @Test func twoNewMiceOneAfterTheOther() {
        var rule = OpensByItself()
        let other = OpensByItself.Mouse(id: "b", model: "9999-0002")
        #expect(rule.next(now(100, new: [travel, other])) == .wait)
        #expect(rule.next(now(102, new: [travel, other])) == .open(.newMouse(travel.id), takesKeyboard: true))
        // The window is on the first one now.
        #expect(rule.next(now(103, new: [travel, other], window: .inUse)) == .no)
        #expect(rule.met == ["1234-0001"])
    }

    /// Whoever clicked "Set Up" has met it, so it doesn't come up by itself next time.
    @Test func setUpByHandCountsToo() {
        var rule = OpensByItself()
        rule.shown(travel)
        #expect(rule.next(now(100, new: [travel])) == .no)
        #expect(rule.met == ["1234-0001"])
    }

    @Test func whatCountsAsNew() {
        func mouse(_ identification: PointingDevice.Identification, slot: UInt8? = nil, online: Bool = true) -> PointingDevice {
            PointingDevice(id: "a", name: "A", brand: nil, connection: .usb, identification: identification, batteryPercent: nil, isOnline: online,
                           vendorID: 0x1234, productID: 1, receiverSlot: slot, transport: "USB")
        }
        #expect(OpensByItself.Mouse(mouse(.needsSetup)) == .init(id: "a", model: "USB-0x1234-0x0001"))
        // Known from Glyo's list, or from a setup on this Mac; still being asked; known by name; Apple's own.
        #expect(OpensByItself.Mouse(mouse(.known(entryID: "x", reason: .productID))) == nil)
        #expect(OpensByItself.Mouse(mouse(.identifying)) == nil)
        #expect(OpensByItself.Mouse(mouse(.hidppOnly)) == nil)
        #expect(OpensByItself.Mouse(mouse(.appleUntouched)) == nil)
        #expect(OpensByItself.Mouse(mouse(.needsSetup, online: false)) == nil)
        #expect(OpensByItself.Mouse(mouse(.needsSetup, slot: 1)) == nil)
        // A receiver without a mouse, or one that another app keeps busy, is no mouse to press buttons on.
        var empty = mouse(.needsSetup), busy = empty
        empty.isEmptyReceiver = true
        busy.isUnreadableReceiver = true
        #expect(OpensByItself.Mouse(empty) == nil && OpensByItself.Mouse(busy) == nil)
    }
}
