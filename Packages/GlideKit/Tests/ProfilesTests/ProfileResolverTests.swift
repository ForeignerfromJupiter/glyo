import Foundation
import GlideModel
import Testing
@testable import Profiles

@Suite struct ProfileResolverTests {
    private let back = 3, forward = 4

    private func base() -> GlideSettings {
        var s = GlideSettings()
        s.buttons = [ButtonBinding(button: 3, click: .system(.missionControl)), ButtonBinding(button: 4, click: .system(.appExpose))]
        s.chords = [ChordBinding(3, 4, action: .system(.launchpad))]
        return s
    }

    @Test func noProfilesMeansGlobal() {
        let s = base()
        let r = ProfileResolver.resolve(s, ProfileContext(app: "com.figma.Desktop"))
        #expect(r.settings == s)
        #expect(r.glideOff == false)
        #expect(r.applied.isEmpty)
        #expect(r.ring == s.ring)
    }

    @Test func appProfileChangesOnlyWhatItSets() {
        var s = base()
        var o = ProfileOverrides()
        o.setBinding(ButtonBinding(button: back, click: .media(.playPause)), for: back)
        s.profiles = [Profile(name: "Figma", match: .app("com.figma.Desktop"), overrides: o)]

        let figma = ProfileResolver.resolve(s, ProfileContext(app: "com.figma.Desktop")).settings
        #expect(figma.binding(for: back).click == .media(.playPause))
        #expect(figma.binding(for: forward).click == .system(.appExpose))   // untouched button carries over
        #expect(figma.scrolling == s.scrolling)
        #expect(figma.chords == s.chords)

        let safari = ProfileResolver.resolve(s, ProfileContext(app: "com.apple.Safari")).settings
        #expect(safari.binding(for: back).click == .system(.missionControl))
    }

    @Test func emptyBindingClearsAGlobalButton() {
        var s = base()
        var o = ProfileOverrides()
        o.setBinding(ButtonBinding(button: back), for: back)
        s.profiles = [Profile(name: "Game", match: .app("com.game"), overrides: o)]
        let r = ProfileResolver.resolve(s, ProfileContext(app: "com.game")).settings
        #expect(r.binding(for: back).isEmpty)
        #expect(r.buttons.contains { $0.button == back } == false)
    }

    @Test func mostSpecificWins() {
        var s = base()
        var app = ProfileOverrides(); app.setBinding(ButtonBinding(button: back, click: .media(.next)), for: back)
        app.scrolling = .init(preset: .precise)
        var device = ProfileOverrides(); device.setBinding(ButtonBinding(button: back, click: .media(.previous)), for: back)
        var display = ProfileOverrides(); display.scrolling = .init(preset: .fast)
        // Listed in "wrong" order on purpose: the kind decides, not the list position.
        s.profiles = [
            Profile(name: "Big screen", match: .display("D1"), overrides: display),
            Profile(name: "G304", match: .device("g304"), overrides: device),
            Profile(name: "Figma", match: .app("figma"), overrides: app),
        ]
        let r = ProfileResolver.resolve(s, ProfileContext(app: "figma", device: "g304", display: "D1"))
        #expect(r.applied.map(\.name) == ["Figma", "G304", "Big screen"])
        #expect(r.settings.binding(for: back).click == .media(.previous))   // device beats app
        #expect(r.settings.scrolling.preset == .fast)                       // display beats app
        #expect(r.settings.binding(for: forward).click == .system(.appExpose))
    }

    @Test func glideOffFromAnyLayerWins() {
        var s = base()
        s.profiles = [Profile(name: "VM", match: .app("vm"), glideOff: true)]
        #expect(ProfileResolver.resolve(s, ProfileContext(app: "vm")).glideOff)
        #expect(ProfileResolver.resolve(s, ProfileContext(app: "other")).glideOff == false)
    }

    @Test func firstProfileForTheSameAppWins() {
        var s = base()
        s.profiles = [Profile(name: "A", match: .app("x"), glideOff: true), Profile(name: "B", match: .app("x"))]
        #expect(ProfileResolver.resolve(s, ProfileContext(app: "x")).applied.map(\.name) == ["A"])
    }

    @Test func profileRingReplacesGlobalRing() {
        var s = base()
        let own = ActionRingConfig(actions: [.media(.next), .media(.previous), nil, nil])
        s.profiles = [Profile(name: "Music", match: .app("music"), ring: own)]
        #expect(ProfileResolver.resolve(s, ProfileContext(app: "music")).ring == own)
        #expect(ProfileResolver.resolve(s, ProfileContext(app: "else")).ring == s.ring)
    }

    @Test func overridesThumbWheelAndChords() {
        var s = base()
        s.thumbWheel = .zoom
        s.profiles = [Profile(name: "P", match: .app("p"), overrides: ProfileOverrides(chords: [], thumbWheel: .init(layer: nil)))]
        let r = ProfileResolver.resolve(s, ProfileContext(app: "p")).settings
        #expect(r.thumbWheel == nil)
        #expect(r.chords.isEmpty)
    }

    @Test func variantKeysCoverProfiledDevicesAndDisplays() {
        var s = base()
        s.profiles = [Profile(name: "G", match: .device("g304")), Profile(name: "D", match: .display("D2"))]
        let keys = ProfileResolver.variantKeys(s, app: "a", devices: ["mx", "g304"], displays: ["D1", "D2"])
        #expect(keys.count == 4)   // {any, g304} × {any, D2}
        #expect(Set(keys.map(\.device)) == [nil, "g304"])
        #expect(Set(keys.map(\.display)) == [nil, "D2"])
        #expect(ProfileResolver.variantKeys(base(), app: "a", devices: ["mx"], displays: ["D1"]).count == 1)
    }

    @Test func version1FileLoadsAsGlobalAndBecomesVersion2() throws {
        let v1 = #"{"version":1,"scrolling":{"preset":"fast","tuning":{"speed":1,"acceleration":1,"glide":1,"momentum":true}},"devices":{},"buttons":[],"chords":[]}"#
        let s = try JSONDecoder().decode(GlideSettings.self, from: Data(v1.utf8))
        #expect(s.version == GlideSettings.currentVersion)
        #expect(s.version == 2)
        #expect(s.profiles.isEmpty)
        #expect(s.ring == .default)
        #expect(s.scrolling.preset == .fast)
    }

    @Test func profilesRoundTripAsJSON() throws {
        var s = base()
        var o = ProfileOverrides(scrolling: .init(preset: .precise), thumbWheel: .init(layer: .volume))
        o.setBinding(ButtonBinding(button: 3, hold: .openURL("https://example.com")), for: 3)
        s.profiles = [Profile(name: "Figma", match: .app("com.figma.Desktop"), glideOff: false, overrides: o,
                              ring: ActionRingConfig(actions: [.media(.mute), nil, nil, nil, nil], size: .large))]
        let decoded = try JSONDecoder().decode(GlideSettings.self, from: JSONEncoder().encode(s))
        #expect(decoded == s)
    }

    @Test func ringSlotsStoreActionsPlainlyAndGroupsByName() throws {
        let ring = ActionRingConfig.default
        let data = try JSONEncoder().encode(ring)
        #expect(try JSONDecoder().decode(ActionRingConfig.self, from: data) == ring)
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.contains("\"group\""))
        #expect(ring.slots.contains { $0?.group != nil })
        #expect(ring.allActions.contains(.system(.lockScreen)))  // inside "More"
    }

    @Test func ringKeepsBetweenFourAndEightSlots() {
        #expect(ActionRingConfig(actions: [nil]).slots.count == 4)
        #expect(ActionRingConfig(actions: Array(repeating: nil, count: 12)).slots.count == 8)
        #expect(ActionRingConfig.default.slots.count == 8)
    }
}
