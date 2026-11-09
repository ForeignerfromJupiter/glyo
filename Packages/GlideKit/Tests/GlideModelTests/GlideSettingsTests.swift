import Foundation
import Testing
@testable import GlideModel

@Suite struct GlideSettingsTests {
    @Test func defaultsAreNaturalAndSmooth() {
        let settings = GlideSettings()
        #expect(settings.scrolling.preset == .natural)
        #expect(settings.scrolling.matchesPreset)
        let config = settings.runtimeConfig(devices: [("mx", [1, 2])])
        #expect(config.scroll == .natural)
        #expect(config.defaultFlags == [.smooth])
        #expect(RuntimeSnapshot(generation: 1, config: config).needsSenderLookup == false)
    }

    @Test func perDeviceReverseBecomesSenderRules() {
        var settings = GlideSettings()
        settings.devices["g304"] = DeviceScrollSettings(smoothScrolling: true, reverseVertical: true)
        let config = settings.runtimeConfig(devices: [("mx", [1, 2]), ("g304", [5, 6])])
        let snapshot = RuntimeSnapshot(generation: 1, config: config)
        #expect(snapshot.needsSenderLookup)
        #expect(snapshot.flags(forSender: 5).reversesVertical)
        #expect(snapshot.flags(forSender: 1).reversesVertical == false)
    }

    @Test func sharedSendersBelongToTheFirstDevice() {
        // Two mice on one receiver share event-service IDs; the first listed wins rather than duplicating.
        var settings = GlideSettings()
        settings.devices["slot2"] = DeviceScrollSettings(reverseVertical: true)
        let config = settings.runtimeConfig(devices: [("slot1", [9]), ("slot2", [9])])
        #expect(config.deviceRules.count == 1)
    }

    @Test func roundTripsAsJSON() throws {
        var settings = GlideSettings(scrolling: .init(preset: .fast, tuning: ScrollTuning(speed: 1.2, acceleration: 0.5, glide: 1.8, momentum: true)))
        settings.devices["x"] = DeviceScrollSettings(smoothScrolling: false, reverseVertical: true, reverseHorizontal: true)
        let decoded = try JSONDecoder().decode(GlideSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
        #expect(decoded.scrolling.matchesPreset == false)
    }
}
