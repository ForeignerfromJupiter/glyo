import Foundation
import Testing
@testable import GlyoModel

@Suite struct GlyoSettingsTests {
    @Test func defaultsAreNaturalAndSmooth() {
        let settings = GlyoSettings()
        #expect(settings.scrolling.preset == .natural)
        #expect(settings.scrolling.matchesPreset)
        let config = settings.runtimeConfig(devices: [("mx", [1, 2])])
        #expect(config.scroll == .natural)
        #expect(config.defaultFlags == [.smooth])
        #expect(RuntimeSnapshot(generation: 1, config: config).needsSenderLookup == false)
    }

    @Test func perDeviceReverseBecomesSenderRules() {
        var settings = GlyoSettings()
        settings.devices["g304"] = DeviceScrollSettings(smoothScrolling: true, reverseVertical: true)
        let config = settings.runtimeConfig(devices: [("mx", [1, 2]), ("g304", [5, 6])])
        let snapshot = RuntimeSnapshot(generation: 1, config: config)
        #expect(snapshot.needsSenderLookup)
        #expect(snapshot.flags(forSender: 5).reversesVertical)
        #expect(snapshot.flags(forSender: 1).reversesVertical == false)
    }

    @Test func sharedSendersBelongToTheFirstDevice() {
        // Two mice on one receiver share event-service IDs; the first listed wins rather than duplicating.
        var settings = GlyoSettings()
        settings.devices["slot2"] = DeviceScrollSettings(reverseVertical: true)
        let config = settings.runtimeConfig(devices: [("slot1", [9]), ("slot2", [9])])
        #expect(config.deviceRules.count == 1)
    }

    @Test func roundTripsAsJSON() throws {
        var settings = GlyoSettings(scrolling: .init(preset: .fast, tuning: ScrollTuning(speed: 1.2, acceleration: 0.5, glide: 1.8, momentum: true)))
        settings.devices["x"] = DeviceScrollSettings(smoothScrolling: false, reverseVertical: true, reverseHorizontal: true)
        let decoded = try JSONDecoder().decode(GlyoSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
        #expect(decoded.scrolling.matchesPreset == false)
    }

    @Test func glideCurveIsClassicUntilChosenAndReachesTheEngine() throws {
        // A 1.0.2 file has no glide curve: nothing changes for people who update.
        let old = #"{"preset":"natural","tuning":{"speed":1,"acceleration":1,"glide":1,"momentum":true}}"#
        var scrolling = try JSONDecoder().decode(GlyoSettings.Scrolling.self, from: Data(old.utf8))
        #expect(scrolling.glideCurve == .classic)
        #expect(scrolling.parameters == .natural)
        scrolling.glideCurve = .trackpad
        #expect(GlyoSettings(scrolling: scrolling).runtimeConfig(devices: []).scroll.momentumGrowth > 0)
        let decoded = try JSONDecoder().decode(GlyoSettings.Scrolling.self, from: JSONEncoder().encode(scrolling))
        #expect(decoded == scrolling)
    }

    @Test func pickingAGlideCurveReachesProfilesWithTheirOwnScrolling() {
        var settings = GlyoSettings()
        settings.profiles = [Profile(name: "Figma", match: ProfileMatch(kind: .app, ids: ["x"]), overrides: ProfileOverrides(scrolling: .init(preset: .precise))),
                             Profile(name: "Mail", match: ProfileMatch(kind: .app, ids: ["x"]), overrides: ProfileOverrides())]
        let picked = settings.withGlideCurve(.trackpad)
        #expect(picked.scrolling.glideCurve == .trackpad)
        #expect(picked.profiles[0].overrides.scrolling?.glideCurve == .trackpad)
        #expect(picked.profiles[0].overrides.scrolling?.preset == .precise)
        #expect(picked.profiles[1].overrides.scrolling == nil, "a profile without its own scrolling still follows global")
    }

    @Test func choosingAPresetKeepsTheHeldKeysAndGlideCurve() {
        var scrolling = GlyoSettings.Scrolling(modifiers: ScrollModifiers(precision: .option, turbo: nil, horizontal: .shift),
                                               glideCurve: .trackpad)
        scrolling.choose(.fast)
        #expect(scrolling.tuning == ScrollPreset.fast.defaults)
        #expect(scrolling.modifiers.precision == .option)
        #expect(scrolling.glideCurve == .trackpad)
        #expect(scrolling.matchesPreset, "the glide curve is a choice of its own, not a tuned preset")
    }
}

@Suite struct ButtonConfigTests {
    @Test func bindingsBecomeNumberedTriggers() {
        var settings = GlyoSettings()
        settings.buttons = [
            ButtonBinding(button: 3, click: .system(.missionControl), hold: .media(.playPause)),
            ButtonBinding(button: 4, click: .system(.missionControl), dragToPan: true),
            ButtonBinding(button: 0, click: .media(.mute)),   // left button: never bound
        ]
        settings.chords = [ChordBinding(3, 4, action: .system(.showDesktop))]
        let config = settings.runtimeConfig(devices: [])
        let snapshot = RuntimeSnapshot(generation: 1, config: config)
        let back = snapshot.triggers(forButton: 3)
        #expect(snapshot.action(back.click) == .system(.missionControl))
        #expect(snapshot.action(back.hold) == .media(.playPause))
        #expect(snapshot.triggers(forButton: 4).click == back.click, "the same action shares one number")
        #expect(snapshot.triggers(forButton: 4).dragToPan)
        #expect(snapshot.triggers(forButton: 0).isBound == false)
        #expect(snapshot.action(snapshot.chordAction(4, 3)) == .system(.showDesktop))
        #expect(snapshot.chordAction(3, 5) == 0)
        #expect(snapshot.hasButtonBindings)
        #expect(snapshot.triggers(forButton: 99) == ButtonTriggers())
    }

    @Test func modifierLayersBecomeMasks() {
        var settings = GlyoSettings()
        settings.scrolling.modifiers = ScrollModifiers(precision: .option, turbo: nil, horizontal: .shift)
        let snapshot = RuntimeSnapshot(generation: 1, config: settings.runtimeConfig(devices: []))
        #expect(snapshot.precisionMask == KeyShortcut.option)
        #expect(snapshot.turboMask == 0)
        #expect(snapshot.horizontalMask == KeyShortcut.shift)
    }

    @Test func oldSettingsFilesStillLoad() throws {
        let m2File = #"{"version":1,"scrolling":{"preset":"fast","tuning":{"speed":1.4,"acceleration":1.6,"glide":1.35,"momentum":true}},"devices":{}}"#
        let settings = try JSONDecoder().decode(GlyoSettings.self, from: Data(m2File.utf8))
        #expect(settings.scrolling.preset == .fast)
        #expect(settings.buttons.isEmpty)
        #expect(settings.scrolling.modifiers == ScrollModifiers())
    }
}

@Suite struct LogitechSettingsTests {
    @Test func logitechAndThumbWheelSettingsRoundTrip() throws {
        var settings = GlyoSettings()
        settings.devices["mx"] = DeviceScrollSettings(logitech: LogitechSettings(wheelMode: .freeSpin, dpi: 1600))
        settings.thumbWheel = .volume
        settings.buttons = [ButtonBinding(button: VirtualButton.gesture, click: .logitech(.toggleWheelMode))]
        let decoded = try JSONDecoder().decode(GlyoSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
        #expect(decoded.logitech(for: "mx").dpi == 1600)
        #expect(decoded.logitech(for: "other").isEmpty)
        #expect(decoded.runtimeConfig(devices: []).thumbWheelLayer == WheelLayer.volume.code)
    }

    @Test func m3SettingsFilesStillLoad() throws {
        let json = #"{"version":1,"devices":{"mx":{"smoothScrolling":true,"reverseVertical":false,"reverseHorizontal":true}}}"#
        let decoded = try JSONDecoder().decode(GlyoSettings.self, from: Data(json.utf8))
        #expect(decoded.devices["mx"]?.reverseHorizontal == true)
        #expect(decoded.devices["mx"]?.logitech == nil)
        #expect(decoded.thumbWheel == nil)
    }

    @Test func nicknameAndDeclinedSetupRoundTrip() throws {
        var settings = GlyoSettings()
        settings.devices["usb-1"] = DeviceScrollSettings(nickname: "Desk mouse")
        settings.setupDeclined = ["usb-2"]
        let decoded = try JSONDecoder().decode(GlyoSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.devices["usb-1"]?.nickname == "Desk mouse")
        #expect(decoded.setupDeclined == ["usb-2"])
    }

    @Test func virtualButtonNumbersAreFixedPerControl() {
        #expect(VirtualButton.number(forControlID: 0x00C3) == VirtualButton.gesture)
        #expect(VirtualButton.number(forControlID: 0x00C4) == VirtualButton.modeShift)
        #expect(VirtualButton.number(forControlID: 0x0053) == nil)
        #expect(VirtualButton.controlID(for: VirtualButton.gesture) == 0x00C3)
        #expect(VirtualButton.range.contains(VirtualButton.thumbTouch))
        #expect(VirtualButton.range.upperBound < RuntimeSnapshot.buttonCount)
    }

    @Test func miceTurnedOffAreSavedAndOlderFilesHaveNone() throws {
        var settings = GlyoSettings()
        settings.offMice = ["g304"]
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(GlyoSettings.self, from: data).offMice == ["g304"])
        #expect(try JSONDecoder().decode(GlyoSettings.self, from: Data(#"{"version":2}"#.utf8)).offMice == [])
    }
}
