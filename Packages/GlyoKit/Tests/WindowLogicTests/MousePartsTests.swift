import DeviceDatabase
import GlyoModel
import Testing
@testable import WindowLogic

/// The drawings' part names, as they come from `App/Resources/MouseArt`.
enum Drawn {
    static let mx = ["left", "right", "gesture", "forward", "back", "middle", "thumbwheel", "smartshift"]
    static let gaming = ["left", "right", "forward", "back", "dpi", "middle"]
    static let basic = ["middle", "left", "right"]
    static let everyday = ["forward", "back", "middle", "left", "right"]
    static let trackball = ["left", "right", "ball", "forward", "back", "middle"]
    static let ambidextrous = ["left", "right", "forward", "back", "forward2", "back2", "middle"]
    static let mmo = ["left", "right"] + (1...12).map { "side\($0)" } + ["middle"]
}

func entry(_ id: String) throws -> [DeviceEntry.Control] {
    let database = try DeviceDatabase.bundled()
    let all = database.entries + database.templates
    return try #require(all.first { $0.id == id || $0.template == id }?.controls)
}

@Suite struct MousePartsTests {
    @Test func theMXHasAllSevenPartsInOrder() throws {
        let parts = MouseParts.make(drawn: Drawn.mx, controls: try entry("logitech-mx-master-3s"), speaksHIDPP: true)
        #expect(parts.map(\.kind) == [.wheel, .behindWheel, .thumbWheel, .forward, .back, .thumbButton, .pointer])
        #expect(parts.map(\.name) == ["Wheel", "Button behind the wheel", "Thumb wheel", "Forward", "Back", "Thumb button", "Pointer"])
        #expect(parts.flatMap(\.buttons).map(\.number) == [2, 25, 26, 4, 3, 24])
    }

    @Test func partsAMouseDoesNotHaveAreSkipped() throws {
        let gaming = MouseParts.make(drawn: Drawn.gaming, controls: try entry("logitech-g304"), speaksHIDPP: true)
        #expect(gaming.map(\.kind) == [.wheel, .behindWheel, .forward, .back, .pointer])
        // The speed button works inside the mouse.
        #expect(gaming[1].buttons == [.init(spot: "dpi", number: nil, name: "Button behind the wheel")])
        #expect(gaming[1].isLocked)
        let basic = MouseParts.make(drawn: Drawn.basic, controls: try entry("basic"), speaksHIDPP: false)
        #expect(basic.map(\.kind) == [.wheel, .pointer])
    }

    @Test func manySideButtonsAreOnePart() {
        let controls = (1...12).map { DeviceEntry.Control(id: "side\($0)", kind: .button, cgButton: $0 <= 5 ? $0 + 2 : nil) }
            + [DeviceEntry.Control(id: "middle", kind: .button, cgButton: 2)]
        let parts = MouseParts.make(drawn: Drawn.mmo, controls: controls, speaksHIDPP: false)
        #expect(parts.map(\.kind) == [.wheel, .sideButtons, .pointer])
        #expect(parts[1].spots.count == 12)
        #expect(parts[1].buttons.filter { $0.number == nil }.count == 7)
        #expect(!parts[1].isLocked)
        var s = GlyoSettings()
        s.buttons = [ButtonBinding(button: 7, click: .actionRing)]
        #expect(RingSummary.make(settings: s, parts: parts, glyoOn: true).lines.last == .glyo("Opens with side button 5"))
        #expect(parts[1].buttons[2].name == "Side button 3")
    }

    @Test func bothSidesOfAnAmbidextrousMouse() {
        let parts = MouseParts.make(drawn: Drawn.ambidextrous, controls: nil, speaksHIDPP: false)
        #expect(parts.map(\.kind) == [.wheel, .forward, .back, .rightForward, .rightBack, .pointer])
    }

    @Test func theBallIsWhereThePointerIsMoved() {
        let parts = MouseParts.make(drawn: Drawn.trackball, controls: nil, speaksHIDPP: false)
        #expect(parts.last?.spots == ["ball"])
    }

    @Test func aMouseThatIsNotSetUpHasTheUsualButtons() {
        let parts = MouseParts.make(drawn: Drawn.everyday, controls: nil, speaksHIDPP: false)
        #expect(parts.map(\.kind) == [.wheel, .forward, .back, .pointer])
        #expect(parts.flatMap(\.buttons).map(\.number) == [2, 4, 3])
    }

    /// Setup can find buttons the drawing has no place for. They still get one.
    @Test func buttonsTheDrawingDoesNotHaveAreKept() {
        let controls = [DeviceEntry.Control(id: "middle", kind: .button, cgButton: 2),
                        DeviceEntry.Control(id: "extra1", kind: .button, cgButton: 6, label: "Button 4")]
        let parts = MouseParts.make(drawn: Drawn.basic, controls: controls, speaksHIDPP: false)
        #expect(parts.map(\.kind) == [.wheel, .otherButtons, .pointer])
        #expect(parts[1].spots.isEmpty)
        #expect(parts[1].buttons == [.init(spot: "extra1", number: 6, name: "Button 4")])
    }

    /// A mouse that says it can't hand over its own buttons keeps them.
    @Test func logitechButtonsNeedAMouseThatHandsThemOver() throws {
        let parts = MouseParts.make(drawn: Drawn.mx, controls: try entry("logitech-mx-master-3s"), speaksHIDPP: false)
        #expect(parts.first { $0.kind == .thumbButton }?.isLocked == true)
    }

    @Test func nextAndPreviousGoRound() throws {
        let parts = MouseParts.make(drawn: Drawn.gaming, controls: try entry("logitech-g304"), speaksHIDPP: true)
        #expect(MouseParts.next(after: .wheel, in: parts)?.kind == .behindWheel)
        #expect(MouseParts.next(after: .pointer, in: parts)?.kind == .wheel)
        #expect(MouseParts.previous(before: .wheel, in: parts)?.kind == .pointer)
        // Another mouse was picked and doesn't have this part.
        #expect(MouseParts.next(after: .thumbWheel, in: parts)?.kind == .wheel)
        #expect(MouseParts.next(after: .wheel, in: []) == nil)
    }

    @Test func aPressOnTheMouseFindsItsPart() throws {
        let parts = MouseParts.make(drawn: Drawn.mx, controls: try entry("logitech-mx-master-3s"), speaksHIDPP: true)
        #expect(MouseParts.part(forButton: 4, in: parts)?.kind == .forward)
        #expect(MouseParts.part(forButton: 24, in: parts)?.kind == .thumbButton)
        #expect(MouseParts.part(forButton: 2, in: parts)?.kind == .wheel)
        // Left, right, and a thumb that only rests on its wheel don't move anything.
        #expect(MouseParts.part(forButton: 0, in: parts) == nil)
        #expect(MouseParts.part(forButton: 26, in: parts) == nil)
    }
}

@Suite struct PartSummaryTests {
    private func parts(_ drawn: [String] = Drawn.mx, _ id: String = "logitech-mx-master-3s") throws -> [MousePart] {
        MouseParts.make(drawn: drawn, controls: try entry(id), speaksHIDPP: true)
    }

    private func summary(_ kind: MousePart.Kind, _ s: GlyoSettings, on: Bool = true, parts: [MousePart]? = nil) throws -> PartSummary {
        let all = try parts ?? self.parts()
        return PartSummary.make(try #require(all.first { $0.kind == kind }), settings: s, deviceID: "m", glyoOn: on)
    }

    @Test func anUntouchedMouse() throws {
        var s = GlyoSettings()
        s.mediaSeek = false
        #expect(try summary(.wheel, s) == PartSummary([.glyo("Natural scrolling")], picture: .feel(.natural)))
        #expect(try summary(.behindWheel, s) == PartSummary([.came("Switches how the wheel turns")], picture: .symbol("arrow.triangle.2.circlepath")))
        #expect(try summary(.thumbWheel, s) == PartSummary([.came("Scrolls sideways")], picture: .symbol("arrow.left.and.right")))
        #expect(try summary(.forward, s) == PartSummary([.came("Goes forward")], picture: .symbol("chevron.forward")))
        #expect(try summary(.back, s).isFilled == false)
        #expect(try summary(.thumbButton, s) == PartSummary([.came("As the mouse came")], picture: .symbol("hand.draw")))
        #expect(try summary(.pointer, s) == PartSummary([.came("Mac’s own speed")], picture: .symbol("cursorarrow")))
    }

    @Test func theDrawnOpeningWindow() throws {
        var s = GlyoSettings()
        s.buttons = [
            ButtonBinding(button: 2, click: .system(.spotlight)),
            ButtonBinding(button: 4, click: .system(.missionControl), hold: .system(.showDesktop)),
            ButtonBinding(button: 3, click: .actionRing),
            ButtonBinding(button: 24, click: .system(.missionControl), dragLeft: .system(.spaceLeft), dragRight: .system(.spaceRight)),
        ]
        #expect(try summary(.wheel, s).lines == [.glyo("Natural scrolling"), .glyo("Press: Search Mac")])
        #expect(try summary(.thumbWheel, s).lines == [.came("Scrolls sideways"), .glyo("In videos: skips")])
        #expect(try summary(.thumbWheel, s).isFilled)
        #expect(try summary(.forward, s) == PartSummary([.glyo("Mission Control"), .glyo("Hold: Show desktop")], picture: .action(.system(.missionControl))))
        #expect(try summary(.back, s) == PartSummary([.glyo("Opens the ring")], picture: .ring))
        #expect(try summary(.thumbButton, s).lines == [.glyo("Mission Control"), .glyo("Move: switch desktops")])
        #expect(RingSummary.make(settings: s, parts: try parts(), glyoOn: true) == PartSummary([.glyo("8 shortcuts around the pointer"), .glyo("Opens with Back")], picture: .ring))
    }

    @Test func aRingNothingOpens() throws {
        #expect(RingSummary.make(settings: GlyoSettings(), parts: try parts(), glyoOn: true).lines == [.came("8 shortcuts around the pointer"), .came("No button opens it")])
    }

    @Test func moreJobsThanFitAreCounted() throws {
        var s = GlyoSettings()
        s.buttons = [ButtonBinding(button: 4, click: .system(.copy), doubleClick: .system(.paste), hold: .system(.cut), wheelLayer: .zoom)]
        #expect(try summary(.forward, s).lines == [.glyo("Copy"), .glyo("And 3 more jobs")])
        // Only holding has a job: pressing still does what it always did.
        s.buttons = [ButtonBinding(button: 4, hold: .system(.cut))]
        #expect(try summary(.forward, s).lines == [.came("Goes forward"), .glyo("Hold: Cut")])
        #expect(try summary(.forward, s).isFilled)
        s.buttons = []
        s.chords = [ChordBinding(3, 4, action: .system(.copy))]
        #expect(try summary(.forward, s).lines == [.came("Goes forward"), .glyo("With Back: Copy")])
    }

    @Test func aWheelInJumps() throws {
        var s = GlyoSettings()
        s.devices["m"] = DeviceScrollSettings(smoothScrolling: false)
        #expect(try summary(.wheel, s) == PartSummary([.came("Scrolls in jumps")], picture: .symbol("arrow.up.and.down")))
        s.devices["m"]?.reverseVertical = true
        #expect(try summary(.wheel, s).lines == [.came("Scrolls in jumps"), .glyo("The opposite way")])
    }

    @Test func buttonsInsideTheMouse() throws {
        let gaming = try parts(Drawn.gaming, "logitech-g304")
        #expect(try summary(.behindWheel, GlyoSettings(), parts: gaming)
            == PartSummary([.came("Works inside the mouse,"), .came("so Glyo can’t change it")], picture: .symbol("lock")))
    }

    @Test func sideButtonsAreCounted() throws {
        let controls = (1...12).map { DeviceEntry.Control(id: "side\($0)", kind: .button, cgButton: $0 <= 5 ? $0 + 2 : nil) }
        let mmo = MouseParts.make(drawn: Drawn.mmo, controls: controls, speaksHIDPP: false)
        var s = GlyoSettings()
        s.buttons = [3, 4, 5, 7].map { ButtonBinding(button: $0, click: .system(.copy)) }
        let side = try #require(mmo.first { $0.kind == .sideButtons })
        #expect(PartSummary.title(of: side) == "12 side buttons")
        #expect(try summary(.sideButtons, s, parts: mmo).lines == [.glyo("4 have a job"), .came("7 can’t be changed")])
        s.buttons = [ButtonBinding(button: 3, click: .system(.copy))]
        #expect(try summary(.sideButtons, s, parts: mmo).lines.first == .glyo("1 has a job"))
        s.buttons = []
        #expect(try summary(.sideButtons, s, parts: mmo).isFilled == false)
    }

    @Test func thePointersThreeWays() throws {
        var s = GlyoSettings()
        s.devices["m"] = DeviceScrollSettings(pointer: PointerSettings(acceleration: .on))
        #expect(try summary(.pointer, s).lines == [.glyo("Steady")])
        s.devices["m"]?.pointer?.acceleration = .off
        s.devices["m"]?.logitech = LogitechSettings(dpi: 3400)
        #expect(try summary(.pointer, s).lines == [.glyo("Exact"), .glyo("Sensor: 3400 DPI")])
        s.devices["m"]?.pointer = nil
        #expect(try summary(.pointer, s).lines == [.came("Mac’s own speed"), .glyo("Sensor: 3400 DPI")])
    }

    /// Paused, no permission, or this mouse turned off: nothing is Glyo's work, so no circle is filled.
    @Test func nothingIsFilledWhileGlyoIsOut() throws {
        var s = GlyoSettings()
        s.buttons = [ButtonBinding(button: 4, click: .system(.missionControl), hold: .system(.showDesktop))]
        let forward = try summary(.forward, s, on: false)
        #expect(!forward.isFilled)
        #expect(forward.lines.map(\.text) == ["Mission Control", "Hold: Show desktop"])
        #expect(try summary(.wheel, s, on: false).isFilled == false)
    }
}
