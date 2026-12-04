import Foundation
import Testing
@testable import DeviceKit
import GlyoModel

@Suite("Pointer speed and acceleration")
struct PointerPlanTests {
    @Test("Fixed point matches macOS: speed 3 is 196608, 0.6875 is 45056")
    func fixedPoint() {
        #expect(PointerPlan.fixed(3) == 196_608)
        #expect(PointerPlan.fixed(0.6875) == 45_056)
        #expect(PointerPlan.fixed(-1) == -65_536)
        #expect(PointerPlan.double(196_608) == 3)
    }

    @Test("Untouched settings write nothing")
    func systemDecides() {
        #expect(PointerPlan.wanted(PointerSettings(), systemSpeed: 3) == nil)
        #expect(PointerPlan.wanted(PointerSettings(speed: 1), systemSpeed: 3) == nil)
    }

    @Test("On uses macOS's curve through the pointer type, at Glyo's speed or the system's")
    func on() {
        let own = PointerPlan.wanted(PointerSettings(acceleration: .on, speed: 1.5), systemSpeed: 3)
        #expect(own == PointerProperties(type: "HIDPointerAcceleration", mouseAcceleration: nil, pointerAcceleration: 98_304))
        let system = PointerPlan.wanted(PointerSettings(acceleration: .on), systemSpeed: 2)
        #expect(system?.pointerAcceleration == 131_072)
        // Out-of-range speeds are clamped to System Settings' scale.
        #expect(PointerPlan.wanted(PointerSettings(acceleration: .on, speed: 9), systemSpeed: 1)?.pointerAcceleration == 196_608)
        #expect(PointerPlan.wanted(PointerSettings(acceleration: .on, speed: -1), systemSpeed: 1)?.pointerAcceleration == 0)
    }

    @Test("Off sets the mouse type to -1, which removes the accelerator")
    func off() {
        let off = PointerPlan.wanted(PointerSettings(acceleration: .off, speed: 2), systemSpeed: 3)
        #expect(off == PointerProperties(type: "HIDMouseAcceleration", mouseAcceleration: -65_536, pointerAcceleration: nil))
    }

    @Test("Drift is found per key, and restore keeps what macOS wrote since")
    func drift() {
        let wanted = PointerProperties(type: "HIDPointerAcceleration", mouseAcceleration: nil, pointerAcceleration: 98_304)
        let same = PointerProperties(type: "HIDPointerAcceleration", mouseAcceleration: 196_608, pointerAcceleration: 98_304)
        #expect(PointerPlan.drifted(current: same, wanted: wanted).isEmpty)

        // System Settings pushed a new speed and the mouse type back.
        let pushed = PointerProperties(type: "HIDMouseAcceleration", mouseAcceleration: 131_072, pointerAcceleration: 45_056)
        let keys = PointerPlan.drifted(current: pushed, wanted: wanted)
        #expect(keys == ["HIDPointerAccelerationType", "HIDPointerAcceleration"])

        let original = PointerProperties(type: "HIDMouseAcceleration", mouseAcceleration: 196_608, pointerAcceleration: 45_056)
        let updated = PointerPlan.updatingOriginal(original, current: pushed, drifted: keys)
        #expect(updated.type == "HIDMouseAcceleration")
        #expect(updated.pointerAcceleration == 45_056)
        // Glyo didn't write the mouse value in this mode, so its saved original stays.
        #expect(updated.mouseAcceleration == 196_608)
    }

    @Test("Journal entries survive encoding")
    func journal() throws {
        let saved = ["4295996514": PointerProperties(type: "HIDMouseAcceleration", mouseAcceleration: 196_608, pointerAcceleration: 45_056)]
        let data = try JSONEncoder().encode(saved)
        #expect(try JSONDecoder().decode([String: PointerProperties].self, from: data) == saved)
    }

    @Test("Saved settings without pointer settings still load, and new ones round-trip")
    func settingsCodable() throws {
        let old = #"{"smoothScrolling":true,"reverseVertical":false,"reverseHorizontal":false}"#
        let decoded = try JSONDecoder().decode(DeviceScrollSettings.self, from: Data(old.utf8))
        #expect(decoded.pointer == nil)

        var device = DeviceScrollSettings()
        device.pointer = PointerSettings(acceleration: .off)
        let again = try JSONDecoder().decode(DeviceScrollSettings.self, from: JSONEncoder().encode(device))
        #expect(again.pointer == PointerSettings(acceleration: .off))
    }
}
