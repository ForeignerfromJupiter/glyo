import Foundation
import GlideModel
import Testing
@testable import Profiles

@Suite struct ProfileCompilerTests {
    private let mice: [(id: String, senderIDs: [UInt64])] = [("mx", [10, 11]), ("g304", [20])]
    private let screens = [ProfileCompiler.DisplayInfo(uuid: "D1", x: 0, y: 0, width: 1512, height: 982),
                           ProfileCompiler.DisplayInfo(uuid: "D2", x: 1512, y: -200, width: 2560, height: 1440)]

    @Test func noProfilesCompilesExactlyLikeBefore() {
        let s = GlideSettings(buttons: [ButtonBinding(button: 3, click: .system(.missionControl))])
        let compiled = ProfileCompiler.compile(s, app: "x", devices: mice, displays: screens)
        #expect(compiled == s.runtimeConfig(devices: mice))
        #expect(compiled.variants == nil)
        #expect(RuntimeSnapshot(generation: 1, config: compiled).hasVariants == false)
    }

    @Test func appProfileGoesIntoTheRootConfig() {
        var s = GlideSettings()
        s.profiles = [Profile(name: "Figma", match: .app("figma"),
                              overrides: ProfileOverrides(buttons: [ButtonBinding(button: 3, click: .media(.mute))]))]
        let figma = ProfileCompiler.compile(s, app: "figma", devices: mice, displays: screens)
        let snap = RuntimeSnapshot(generation: 1, config: figma)
        #expect(snap.action(snap.triggers(forButton: 3).click) == .media(.mute))
        let other = RuntimeSnapshot(generation: 1, config: ProfileCompiler.compile(s, app: "safari", devices: mice, displays: screens))
        #expect(other.triggers(forButton: 3).click == 0)
    }

    @Test func glideOffAppPassesEverythingThrough() {
        var s = GlideSettings()
        s.profiles = [Profile(name: "Game", match: .app("game"), glideOff: true)]
        #expect(ProfileCompiler.compile(s, app: "game", devices: mice, displays: screens).passThrough)
        #expect(ProfileCompiler.compile(s, app: "else", devices: mice, displays: screens).passThrough == false)
    }

    @Test func deviceAndDisplayProfilesBecomeVariantsPickedPerEvent() {
        var s = GlideSettings(buttons: [ButtonBinding(button: 3, click: .system(.missionControl))])
        s.profiles = [
            Profile(name: "G304", match: .device("g304"), overrides: ProfileOverrides(buttons: [ButtonBinding(button: 3, click: .media(.next))])),
            Profile(name: "Big", match: .display("D2"), overrides: ProfileOverrides(scrolling: .init(preset: .fast))),
        ]
        let config = ProfileCompiler.compile(s, app: nil, devices: mice, displays: screens)
        #expect(config.variants?.deviceSlots == 2)
        #expect(config.variants?.displaySlots == 2)
        let snap = RuntimeSnapshot(generation: 7, config: config)
        #expect(snap.hasVariants)
        #expect(snap.needsSenderLookup)

        func pick(_ sender: UInt64, _ x: Double, _ y: Double) -> RuntimeSnapshot {
            Unmanaged<RuntimeSnapshot>.fromOpaque(snap.variant(sender: sender, x: x, y: y)!).takeUnretainedValue()
        }
        // MX on the laptop screen: the root itself.
        #expect(pick(10, 100, 100) === snap)
        // G304 on the laptop screen: its own button.
        let g = pick(20, 100, 100)
        #expect(snap.action(g.triggers(forButton: 3).click) == .media(.next))
        #expect(g.scroll == snap.scroll)
        // MX on the big screen: faster scrolling, global buttons.
        let big = pick(11, 2000, 0)
        #expect(big.scroll == ScrollParameters.from(GlideSettings.Scrolling(preset: .fast).tuning))
        #expect(snap.action(big.triggers(forButton: 3).click) == .system(.missionControl))
        // G304 on the big screen: both.
        let both = pick(20, 2000, 0)
        #expect(snap.action(both.triggers(forButton: 3).click) == .media(.next))
        #expect(both.scroll == big.scroll)
        // Unknown sender (a re-posted wheel) and off-screen points fall back to "any".
        #expect(pick(0, -5000, -5000) === snap)
        // Every variant shares the generation, so action numbers mean the same thing everywhere.
        #expect(g.generation == 7 && big.generation == 7)
    }

    @Test func gridNeverExceedsTheRTTable() {
        var s = GlideSettings()
        let many = (0..<12).map { ("m\($0)", [UInt64(100 + $0)]) }
        s.profiles = many.map { Profile(name: $0.0, match: .device($0.0)) }
            + screens.map { Profile(name: $0.uuid, match: .display($0.uuid)) }
        let config = ProfileCompiler.compile(s, app: nil, devices: many, displays: screens)
        let v = try! #require(config.variants)
        #expect(v.deviceSlots * v.displaySlots <= RuntimeVariants.maxVariants)
        #expect(v.configs.count == v.deviceSlots * v.displaySlots)
    }

    @Test func aVideoInFrontMakesTheHorizontalWheelSeek() {
        var s = GlideSettings()
        let plain = ProfileCompiler.compile(s, app: "com.brave.Browser", devices: [], displays: [])
        #expect(plain.horizontalWheelLayer == 0 && plain.thumbWheelLayer == 0)
        let video = ProfileCompiler.compile(s, app: "com.brave.Browser", devices: [], displays: [], mediaContext: true)
        #expect(video.horizontalWheelLayer == WheelLayer.seek.code && video.thumbWheelLayer == WheelLayer.seek.code)
        // A thumb wheel with its own job keeps it; the setting can turn seeking off.
        s.thumbWheel = .volume
        #expect(ProfileCompiler.compile(s, app: nil, devices: [], displays: [], mediaContext: true).thumbWheelLayer == WheelLayer.volume.code)
        s.thumbWheel = nil
        s.mediaSeek = false
        #expect(ProfileCompiler.compile(s, app: nil, devices: [], displays: [], mediaContext: true).horizontalWheelLayer == 0)
        #expect(RuntimeSnapshot(generation: 1, config: video).horizontalWheelLayer == WheelLayer.seek.code)
    }

    @Test func aVideoSiteBrowsePageMakesTheHorizontalWheelPageRows() {
        var s = GlideSettings()
        let browse = ProfileCompiler.compile(s, app: "com.brave.Browser", devices: [], displays: [], browseRows: true)
        #expect(browse.horizontalWheelLayer == WheelLayer.pageRows.code && browse.thumbWheelLayer == WheelLayer.pageRows.code)
        // A playing video wins over paging.
        let both = ProfileCompiler.compile(s, app: nil, devices: [], displays: [], mediaContext: true, browseRows: true)
        #expect(both.horizontalWheelLayer == WheelLayer.seek.code)
        s.mediaSeek = false
        #expect(ProfileCompiler.compile(s, app: nil, devices: [], displays: [], browseRows: true).horizontalWheelLayer == 0)
        #expect(!WheelLayer.pickable.contains(.pageRows))
    }
}
