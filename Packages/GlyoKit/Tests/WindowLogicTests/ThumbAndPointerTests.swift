import DeviceKit
import GlyoModel
import Testing
@testable import WindowLogic

@Suite("The thumb wheel's page")
struct ThumbWordsTests {
    private func words(_ change: (inout GlyoSettings) -> Void = { _ in }) -> ThumbWords {
        var s = GlyoSettings()
        change(&s)
        return ThumbWords(settings: s, deviceID: "m")
    }

    @Test func asTheMouseCame() {
        let w = words()
        #expect(w.turning == "Scrolls sideways" && !w.hasJob)
        #expect(w.inAVideo.plain == "Turning it [skips back and forward].")
        #expect(w.whichWay.plain == "The page moves (the way your Mac is set).")
        #expect(w.turnOptions.map(\.title) == ["Scrolls sideways", "Zooms", "Changes the volume", "Changes the brightness", "Switches tabs", "Undoes and redoes", "Skips in a video"])
        #expect(w.turnOptions.map(\.isOn) == [true] + Array(repeating: false, count: 6))
    }

    @Test func aJobEverywhereIsAlsoItsJobInAVideo() throws {
        var w = words()
        let change = try #require(w.turning(to: .volume))
        #expect(change.text == "The thumb wheel now changes the volume")
        change.apply(to: &w.settings)
        #expect(w.settings.thumbWheel == .volume)
        #expect(w.turning == "Changes the volume" && !w.skipsInVideos)
        #expect(w.inAVideo.plain == "In a video it does the same job as everywhere.")
        #expect(w.turning(to: .volume) == nil)
        #expect(change.canUndo(in: w.settings))
        change.undo(in: &w.settings)
        #expect(w.settings == GlyoSettings())
    }

    @Test func videosAndDirection() throws {
        var w = words()
        let video = try #require(w.choosing(.thumbVideo, option: 1))
        video.apply(to: &w.settings)
        #expect(!w.settings.mediaSeek && w.inAVideo.plain == "Turning it (scrolls sideways).")
        let way = try #require(w.choosing(.thumbDirection, option: 1))
        way.apply(to: &w.settings)
        #expect(w.settings.deviceSettings(for: "m").reverseHorizontal)
        #expect(w.whichWay.plain == "The page moves [the opposite way].")
        #expect(way.deviceID == "m")
        way.undo(in: &w.settings)
        #expect(w.settings.devices.isEmpty)
    }

    @Test func aSidewaysJobFromBeforeStillReadsWell() {
        let w = words { $0.thumbWheel = .horizontalScroll }
        #expect(w.turning == "Scrolls sideways" && w.turnOptions[0].isOn)
    }
}

@Suite("The pointer's page")
struct PointerWordsTests {
    private func words(dpi: Int? = 3400, rates: [Int] = [1, 2, 4, 8], system: PointerWords.System = .init(speed: 3, accelerationOff: true),
                       _ change: (inout DeviceScrollSettings) -> Void = { _ in }) -> PointerWords {
        var s = GlyoSettings(), d = DeviceScrollSettings()
        change(&d)
        if d != .default { s.devices["m"] = d }
        return PointerWords(settings: s, deviceID: "m", mouseName: "G304", system: system,
                            dpi: dpi.map { .init(current: $0, defaultValue: 1000, choices: Array(stride(from: 200, through: 12000, by: 50))) },
                            rate: rates.isEmpty ? nil : .init(currentMs: 1, choicesMs: rates))
    }

    @Test func macsOwnSaysWhereTheSpeedComesFrom() {
        #expect(words().systemNote == "The speed comes from System Settings. It’s set to 3 there, with acceleration off, so small shakes of your hand move the pointer too. Pick Steady to calm them on this mouse.")
        #expect(words().offersSteady)
        let plain = words(system: .init(speed: 1.5, accelerationOff: false))
        #expect(plain.systemNote == "The speed comes from System Settings. It’s set to 1.5 there.")
        #expect(!plain.offersSteady)
        #expect(plain.sensorTitle == "Sensor speed" && plain.sensorNote == "This works too. It’s on top of what System Settings does.")
    }

    @Test func pickingATile() throws {
        var w = words()
        let steady = try #require(w.choosing(.steady))
        #expect(steady.text == "The pointer is now Steady")
        steady.apply(to: &w.settings)
        #expect(w.feel == .steady && w.speed == 3 && w.systemNote == nil && w.choosing(.steady) == nil)
        try #require(w.settingSpeed(1.52)).apply(to: &w.settings)
        #expect(w.speed == 1.5 && PointerWords.speedText(w.speed) == "1.5 of 3")
        // Exact and back keeps the speed.
        try #require(w.choosing(.exact)).apply(to: &w.settings)
        #expect(w.sensorTitle == "Speed, set in the mouse’s sensor" && w.sensorNote == "With Exact, this is the only speed there is.")
        try #require(w.choosing(.steady)).apply(to: &w.settings)
        #expect(w.speed == 1.5)
        try #require(w.choosing(.macsOwn)).apply(to: &w.settings)
        #expect(w.settings.devices.isEmpty)
    }

    @Test func theTopPointsToTheSensorOnlyWhenItCanGoHigher() {
        #expect(words { $0.pointer = .init(acceleration: .on, speed: 3) }.pointsToSensor)
        #expect(!words { $0.pointer = .init(acceleration: .on, speed: 2.9) }.pointsToSensor)
        #expect(!words(dpi: 12000) { $0.pointer = .init(acceleration: .on, speed: 3) }.pointsToSensor)
        #expect(!words(dpi: nil) { $0.pointer = .init(acceleration: .on, speed: 3) }.pointsToSensor)
    }

    @Test func theSensorOnlyTakesItsOwnSteps() throws {
        var w = words()
        #expect(w.sensorSpeed(at: w.sensorPosition(of: 3400)) == 3400)
        #expect(w.sensorSpeed(at: 0) == 200 && w.sensorSpeed(at: 1) == 12000 && w.sensorSpeed(at: 7) == 12000)
        #expect(w.settingSensor(3400) != nil, "chosen here, so the mouse keeps it when it connects again")
        let change = try #require(w.settingSensor(4000))
        #expect(change.text == "The sensor is now at 4000 DPI")
        #expect(change.sensorBefore == .init(dpi: 3400, reportRateMs: 1))
        change.apply(to: &w.settings)
        #expect(w.settings.logitech(for: "m").dpi == 4000)
        change.undo(in: &w.settings)
        #expect(w.settings.devices.isEmpty)
        #expect(words(dpi: nil) { $0.pointer = .init(acceleration: .off) }.noSensorNote != nil)
        #expect(words { $0.pointer = .init(acceleration: .off) }.noSensorNote == nil)
    }

    @Test func howOftenItReports() throws {
        var w = words()
        #expect(w.reports?.plain == "The G304 tells the Mac where it is (1000 times a second).")
        #expect(w.options(for: .reports).map(\.title) == ["125 times a second", "250 times a second", "500 times a second", "1000 times a second"])
        #expect(w.choosing(.reports, option: 3) == nil)
        let change = try #require(w.choosing(.reports, option: 0))
        change.apply(to: &w.settings)
        #expect(w.settings.logitech(for: "m").reportRateMs == 8 && change.sensorBefore?.reportRateMs == 1)
        #expect(words(rates: [1]).reports == nil && words(rates: []).reports == nil)
    }

    /// A name or a wheel setting given meanwhile isn't touched by Undo.
    @Test func undoLeavesTheRestOfTheMouseAlone() throws {
        var w = words()
        let change = try #require(w.choosing(.exact))
        change.apply(to: &w.settings)
        w.settings.devices["m"]?.nickname = "Desk"
        w.settings.devices["m"]?.logitech = .init(wheelMode: .ratchet)
        #expect(change.canUndo(in: w.settings))
        change.undo(in: &w.settings)
        #expect(w.settings.devices["m"] == DeviceScrollSettings(logitech: .init(wheelMode: .ratchet), nickname: "Desk"))
    }
}

@Suite("The page of the button behind the wheel")
struct BehindWheelTests {
    private func words(_ wheel: LogitechDeviceState.Wheel, chosen: LogitechSettings.WheelMode?, press: GlyoAction? = nil) -> WheelWords {
        var s = GlyoSettings()
        if let chosen { s.devices["m"] = DeviceScrollSettings(logitech: .init(wheelMode: chosen)) }
        if let press { s.buttons = [ButtonBinding(button: 25, click: press)] }
        return WheelWords(settings: s, deviceID: "m", mouseName: "MX Master 3S", wheel: wheel, stepsPerClick: 15, switchButton: 25, buttonNames: [:], otherSmoothMice: [])
    }

    @Test func theSentenceSaysThisButtonOnlyWhileItSwitches() {
        let wheel = LogitechDeviceState.Wheel(freeSpinning: false, autoDisengage: 16)
        #expect(words(wheel, chosen: nil).turningHere.plain == "The wheel (clicks, and spins free on a flick), until you press this button.")
        #expect(words(wheel, chosen: .smartShift, press: .system(.copy)).turningHere.plain == "The wheel [clicks, and spins free on a flick].")
    }

    @Test func aPressShowsAndCanBePutBack() {
        let free = LogitechDeviceState.Wheel(freeSpinning: true, autoDisengage: 12, autoDisengageDefault: 10)
        #expect(words(free, chosen: nil).switchedNote == nil, "never chosen, so there's nothing to go back to")
        #expect(words(free, chosen: .freeSpin).switchedNote == nil)
        let w = words(free, chosen: .smartShift)
        #expect(w.switchedNote == "Right now it’s set to spin free. You pressed the button.")
        #expect(w.wheelAsChosen == .init(freeSpinning: false, autoDisengage: 12, autoDisengageDefault: 10))
        #expect(words(free, chosen: .ratchet).wheelAsChosen?.mode == .ratchet)
        #expect(words(.init(freeSpinning: false, autoDisengage: 255, autoDisengageDefault: 10), chosen: .smartShift).wheelAsChosen?.autoDisengage == 10)
    }
}
