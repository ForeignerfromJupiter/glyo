import DeviceDatabase
@testable import DeviceKit
import Foundation
import GlyoModel
import Testing
@testable import WindowLogic

@Suite struct MouseCheckTests {
    private let start = Date(timeIntervalSince1970: 1000)

    @Test func whatTheMouseSendsBecomesLines() {
        var feed = CheckFeed()
        feed.press(4, does: "Mission Control", at: start)
        feed.turn(.down, steps: 1, at: start + 1)
        feed.turn(.down, steps: 2, at: start + 1.5)
        feed.turn(.right, steps: 1, at: start + 2)
        #expect(feed.lines.map(\.text) == ["Thumb wheel turned right", "Wheel turned down, 3 steps", "Forward pressed: Mission Control"])
        #expect(feed.lines.map(\.button) == [nil, nil, 4])
    }

    /// Under a button you taught Glyo: what the mouse really sends for it.
    @Test func whatALearnedButtonReallySends() {
        let entry = DeviceEntry(id: "user-x", name: "X", brand: "Y", controls: [
            .init(id: "back", kind: .button, cgButton: 3), .init(id: "extra1", kind: .button, cgButton: 27, keyCode: 0x24), .init(id: "gesture", kind: .button, cgButton: 24, hidppControlId: "0x00C3"),
        ], source: "Learned with Glyo setup on 2026-12-30")
        let own = mouse(.known(entryID: "user-x", reason: .productID), entry: entry)
        #expect(MouseKnowledge.sends(3, own) == "The mouse sends button 4")
        #expect(MouseKnowledge.sends(27, own) == "The mouse sends the key Return")
        // Not learned by pressing it, or not there at all.
        #expect(MouseKnowledge.sends(24, own) == nil && MouseKnowledge.sends(4, own) == nil)
        var known = entry
        known.source = "logitech"
        #expect(MouseKnowledge.sends(3, mouse(.known(entryID: "x", reason: .productID), entry: known)) == nil)

        var feed = CheckFeed()
        feed.press(3, does: "Mission Control", sends: "The mouse sends button 4", at: start)
        #expect(feed.lines.first?.detail == "The mouse sends button 4")
        #expect(feed.lines.first?.whole == "Back pressed: Mission Control. The mouse sends button 4")
        feed.press(3, does: nil, at: start)
        #expect(feed.lines.first?.detail == nil && feed.lines.first?.whole == "Back pressed")
        // By the name its own page has, not by a number Glyo made up.
        feed.press(27, named: "Extra button 1", does: "Copy", at: start)
        #expect(feed.lines.first?.text == "Extra button 1 pressed: Copy")

        // Two lines each need more room, so the page shows fewer and stays as long.
        for i in 0..<6 { feed.press(3, does: nil, sends: i < 5 ? "The mouse sends button 4" : nil, at: start) }
        #expect(feed.lines.count == 6 && feed.shown.count == 4)
    }

    /// Turning on adds to the line. After a pause it's a new one.
    @Test func aPauseStartsANewLine() {
        var feed = CheckFeed()
        feed.turn(.up, steps: 1, at: start)
        feed.turn(.up, steps: 1, at: start + 2)
        #expect(feed.lines.map(\.text) == ["Wheel turned up, 1 step", "Wheel turned up, 1 step"])
        for i in 0..<20 { feed.press(3, does: nil, at: start + 10 + Double(i)) }
        #expect(feed.lines.count == CheckFeed.most)
        #expect(Set(feed.lines.map(\.id)).count == CheckFeed.most)
    }

    @Test func howLongAgo() {
        #expect(CheckFeed.age(of: start, at: start + 0.9) == "Now")
        #expect(CheckFeed.age(of: start, at: start + 1.2) == "1 second ago")
        #expect(CheckFeed.age(of: start, at: start + 6) == "6 seconds ago")
        #expect(CheckFeed.age(of: start, at: start + 61) == "1 minute ago")
        #expect(CheckFeed.age(of: start, at: start + 300) == "5 minutes ago")
    }

    // MARK: What Glyo knows

    private func mouse(_ id: PointingDevice.Identification, online: Bool = true, entry: DeviceEntry? = nil) -> PointingDevice {
        PointingDevice(id: "m", name: "Mouse", connection: .bluetooth, identification: id, isOnline: online, vendorID: 1, productID: 1, entry: entry, senderIDs: [])
    }

    @Test func aKnownMouseInSentences() {
        var state = LogitechDeviceState()
        state.controls = [.init(cid: 0xC3, divertable: true, rawXY: true, diverted: true), .init(cid: 0xC4, divertable: true, rawXY: false, diverted: false)]
        state.thumbWheelDiverted = true
        let s = MouseKnowledge.sentences(mouse(.known(entryID: "x", reason: .productID)), state: state, isSmooth: true, buttonsWithJobs: 4, outage: nil)
        #expect(s == ["Glyo knows this mouse from its own list.", "It looks after the thumb button and the thumb wheel.",
                      "It makes the scrolling smooth and does the jobs of 4 buttons.", "It is connected by Bluetooth, and Glyo is working."])
    }

    @Test func whenSomethingIsWrongItSaysSo() {
        var state = LogitechDeviceState()
        state.problem = "The mouse didn't accept 1000 DPI (no answer)."
        let s = MouseKnowledge.sentences(mouse(.needsSetup), state: state, isSmooth: false, buttonsWithJobs: 0, outage: "Glyo is paused")
        #expect(s == ["Glyo hasn’t met this mouse before. Set up its buttons and it will.", "The mouse didn't accept 1000 DPI (no answer).",
                      "It is connected by Bluetooth, but Glyo is paused."])
        #expect(MouseKnowledge.sentences(mouse(.hidppOnly, online: false), state: nil, isSmooth: true, buttonsWithJobs: 1, outage: nil)
            == ["The mouse told Glyo its name. It isn’t in Glyo’s list yet.", "It makes the scrolling smooth and does the jobs of 1 button.", "It is off or asleep."])
    }

    @Test func aMouseYouTaught() {
        let entry = DeviceEntry(id: "user-x", name: "X", brand: "Y", controls: [], source: "Learned with Glyo setup on 2026-12-30")
        #expect(MouseKnowledge.sentences(mouse(.known(entryID: "user-x", reason: .productID), entry: entry), state: nil, isSmooth: false, buttonsWithJobs: 0, outage: nil)
            == ["You taught Glyo this mouse yourself.", "It is connected by Bluetooth, and Glyo is working."])
    }

    /// Everything today's Details has is still there.
    @Test func theNumbers() {
        var d = mouse(.known(entryID: "x", reason: .wirelessPID))
        d.vendorID = 0x046D
        d.productID = 0xB034
        d.hidpp = HIDPPDetails(name: "MX Master 3S", protocolVersion: "4.5", features: [0x1B04])
        let rows = MouseKnowledge.numbers(d)
        #expect(rows.contains { $0.name == "Maker and model number" && $0.value == "0x046D / 0xB034" })
        #expect(rows.contains { $0.name == "Name the mouse gives" && $0.value == "MX Master 3S" })
        #expect(rows.contains { $0.name == "HID++ version" && $0.value == "4.5" })
        #expect(rows.contains { $0.name == "Features" && $0.value.contains("1 in all") })
        #expect(rows.first?.value == "By the number its receiver reported")
    }

    // MARK: Putting it back

    @Test func puttingTheMouseBack() throws {
        var s = GlyoSettings()
        s.devices["mx"] = DeviceScrollSettings(smoothScrolling: false)
        s.devices["mx"]?.logitech = LogitechSettings()
        s.devices["mx"]?.logitech?.dpi = 1600
        let old = s
        var state = LogitechDeviceState()
        state.hasBackup = true
        state.dpi = .init(current: 1600, defaultValue: 1000, choices: [1000, 1600])
        let change = try #require(PutBack.make(s, deviceID: "mx", name: "MX", state: state, isOnline: true, mayWrite: true).change)
        #expect(change.text == "The MX is back to how it was")
        change.apply(to: &s)
        #expect(s.devices["mx"]?.logitech == nil)
        #expect(s.devices["mx"]?.smoothScrolling == false)
        #expect(change.sensorBefore?.dpi == 1600)
        #expect(change.deviceID == "mx")
        change.undo(in: &s)
        #expect(s == old)
    }

    /// The row is grey then, and says why.
    @Test func whenThereIsNothingToPutBack() {
        func why(_ state: LogitechDeviceState?, online: Bool = true, may: Bool = true) -> String? {
            PutBack.make(GlyoSettings(), deviceID: "mx", name: "MX", state: state, isOnline: online, mayWrite: may).reason
        }
        var saved = LogitechDeviceState()
        #expect(why(nil) == "Glyo never changes anything inside this mouse")
        #expect(why(saved) == "Glyo hasn’t changed its wheel or sensor")
        saved.hasBackup = true
        #expect(why(saved) == nil)
        #expect(why(saved, may: false) == "Not while Glyo leaves the mouse alone")
        #expect(why(nil, online: false) == "Turn the mouse on first")
    }

    /// "Turn Back On", with Undo.
    @Test func turningAMouseBackOn() {
        var s = GlyoSettings()
        s.offMice = ["mx", "g304"]
        let change = SettingChange.offMice(["g304"], in: s, text: "Glyo works on the MX again")
        change.apply(to: &s)
        #expect(s.offMice == ["g304"])
        #expect(change.canUndo(in: s))
        change.undo(in: &s)
        #expect(s.offMice == ["mx", "g304"])
    }

    // MARK: A new mouse

    private func flow() -> SetupFlow {
        SetupFlow(template: DeviceEntry(id: "everyday", name: "Everyday", brand: "T", controls: [
            .init(id: "left", kind: .button), .init(id: "forward", kind: .button), .init(id: "back", kind: .button), .init(id: "wheel", kind: .wheel, axis: .vertical),
        ], source: "t"))
    }

    @Test func theStepsOfANewMouse() {
        var f = flow()
        #expect(SetupWords.rows(f).map(\.title) == ["Left, right and wheel", "Forward", "Back", "Scroll up, then down"])
        #expect(SetupWords.rows(f).map(\.note) == ["Known", "Press it now", "Next", "Last"])
        #expect(SetupWords.rows(f).map(\.state) == [.done, .now, .later, .later])
        _ = f.receive(.button(4))
        #expect(SetupWords.rows(f).map(\.note) == ["Known", "Got it", "Press it now", "Last"])
        f.skipCurrent()
        #expect(SetupWords.rows(f).map(\.note) == ["Known", "Got it", "Skipped", "Do it now"])
        #expect(SetupWords.rows(f).map(\.state) == [.done, .done, .skipped, .now])
    }

    /// Buttons come first, from front to back, and the wheel last. Everything else of the shape stays.
    @Test func theOrderOfTheSteps() {
        let shape = DeviceEntry(id: "x", name: "X", brand: "T", controls: [
            .init(id: "left", kind: .button), .init(id: "wheel", kind: .wheel, axis: .vertical), .init(id: "back", kind: .button),
            .init(id: "forward", kind: .button), .init(id: "thumbwheel", kind: .wheel, axis: .horizontal), .init(id: "dpi", kind: .button),
        ], source: "t")
        let ordered = SetupWords.inOrder(shape)
        #expect(ordered.controls?.map(\.id) == ["forward", "left", "back", "dpi", "thumbwheel", "wheel"])
        #expect(ordered.id == "x")
    }

    /// More buttons than the shape has: each press adds one.
    @Test func extraButtons() {
        var f = flow()
        for input in [LearnedInput.button(4), .button(3), .wheelVertical, .button(7)] { _ = f.receive(input) }
        #expect(SetupWords.rows(f).last?.title == "Extra button 1")
        #expect(f.isComplete)
    }

    @Test func whichPartIsAskedFor() {
        let parts = MouseParts.make(drawn: ["left", "right", "middle", "forward", "back"], controls: nil, speaksHIDPP: false)
        #expect(SetupWords.part(for: "forward", in: parts) == .forward)
        #expect(SetupWords.part(for: "wheel", in: parts) == .wheel)
        #expect(SetupWords.part(for: "nothing", in: parts) == nil)
    }
}
