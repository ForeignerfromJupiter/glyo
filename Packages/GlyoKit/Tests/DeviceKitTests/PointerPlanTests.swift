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

/// A pretend mouse service: stores what's written (unless `keeps` is false, like the trackpad, which reports
/// success and ignores the values) and counts writes.
@MainActor
final class FakePointerAccess: PointerServiceAccess {
    var services: [UInt64: PointerProperties] = [:]
    var keeps = true
    var writes = 0

    func currentIDs() -> Set<UInt64> { Set(services.keys) }
    func read(_ id: UInt64) -> PointerProperties? { services[id] }
    func write(_ p: PointerProperties, to id: UInt64) -> Bool {
        guard var s = services[id] else { return false }
        writes += 1
        guard keeps else { return true }
        if let t = p.type { s.type = t }
        if let m = p.mouseAcceleration { s.mouseAcceleration = m }
        if let v = p.pointerAcceleration { s.pointerAcceleration = v }
        services[id] = s
        return true
    }
}

@Suite("Pointer tuner")
@MainActor
struct PointerTunerTests {
    static let system = PointerProperties(type: "HIDMouseAcceleration", mouseAcceleration: 196_608, pointerAcceleration: 45_056)
    let journal = FileManager.default.temporaryDirectory.appendingPathComponent("pointer-\(UUID().uuidString).json")

    func make(_ fake: FakePointerAccess, speed: Double = 3) -> PointerTuner {
        PointerTuner(journalURL: journal, access: fake, systemSpeed: { speed })
    }

    @Test("Writes once, journals first, and doesn't write again while nothing changed")
    func writesOnlyWhenNeeded() {
        let fake = FakePointerAccess()
        fake.services[7] = Self.system
        let tuner = make(fake)
        tuner.apply([(senderIDs: [7], settings: PointerSettings(acceleration: .on, speed: 1))])
        #expect(fake.services[7]?.type == "HIDPointerAcceleration")
        #expect(fake.services[7]?.pointerAcceleration == 65_536)
        #expect(FileManager.default.fileExists(atPath: journal.path))
        let after = fake.writes
        for _ in 0..<5 { tuner.apply([(senderIDs: [7], settings: PointerSettings(acceleration: .on, speed: 1))]) }
        #expect(fake.writes == after)

        tuner.restoreAll()
        #expect(fake.services[7] == Self.system)
        #expect(!FileManager.default.fileExists(atPath: journal.path))
    }

    @Test("A mouse whose service shows up late gets its settings on the next check")
    func lateService() {
        let fake = FakePointerAccess()
        let tuner = make(fake)
        tuner.apply([(senderIDs: [7], settings: PointerSettings(acceleration: .off))])
        #expect(tuner.appliedIDs.isEmpty)
        fake.services[7] = Self.system
        tuner.restoreAll()   // nothing applied yet, nothing to undo
        tuner.apply([(senderIDs: [7], settings: PointerSettings(acceleration: .off))])
        #expect(fake.services[7]?.mouseAcceleration == -65_536)
        tuner.restoreAll()
    }

    @Test("Values written over by System Settings are applied again, and the new ones are restored later")
    func overwritten() {
        let fake = FakePointerAccess()
        fake.services[7] = Self.system
        let tuner = make(fake)
        let on = PointerSettings(acceleration: .on, speed: 1)
        tuner.apply([(senderIDs: [7], settings: on)])
        // System Settings: new speed 2, type back to mouse.
        fake.services[7]?.type = "HIDMouseAcceleration"
        fake.services[7]?.mouseAcceleration = 131_072
        fake.services[7]?.pointerAcceleration = 131_072
        tuner.apply([(senderIDs: [7], settings: on)])
        #expect(fake.services[7]?.type == "HIDPointerAcceleration")
        #expect(fake.services[7]?.pointerAcceleration == 65_536)
        tuner.restoreAll()
        #expect(fake.services[7]?.type == "HIDMouseAcceleration")
        #expect(fake.services[7]?.pointerAcceleration == 131_072)
        #expect(fake.services[7]?.mouseAcceleration == 131_072)  // Glyo never wrote it, so System Settings' value stays
    }

    @Test("A tracking speed changed in System Settings while acceleration is On stays after Glyo lets go")
    func newTrackingSpeedSurvives() {
        let fake = FakePointerAccess()
        fake.services[7] = Self.system
        let tuner = make(fake)
        tuner.apply([(senderIDs: [7], settings: PointerSettings(acceleration: .on, speed: 1))])
        fake.services[7]?.mouseAcceleration = 65_536   // only this key: Glyo doesn't use it in this mode
        tuner.restoreAll()
        #expect(fake.services[7] == PointerProperties(type: Self.system.type, mouseAcceleration: 65_536, pointerAcceleration: Self.system.pointerAcceleration))
    }

    @Test("Switching from On to Off and back still restores everything")
    func onThenOff() {
        let fake = FakePointerAccess()
        fake.services[7] = Self.system
        let tuner = make(fake)
        for mode in [PointerSettings.Acceleration.on, .off, .on] {
            tuner.apply([(senderIDs: [7], settings: PointerSettings(acceleration: mode, speed: 1))])
        }
        tuner.restoreAll()
        #expect(fake.services[7] == Self.system)
    }

    @Test("On without its own speed follows a new System Settings speed")
    func followsSystemSpeed() {
        let fake = FakePointerAccess()
        fake.services[7] = Self.system
        var speed = 3.0
        let tuner = PointerTuner(journalURL: journal, access: fake, systemSpeed: { speed })
        tuner.apply([(senderIDs: [7], settings: PointerSettings(acceleration: .on))])
        #expect(fake.services[7]?.pointerAcceleration == 196_608)
        speed = 1
        tuner.apply([(senderIDs: [7], settings: PointerSettings(acceleration: .on))])
        #expect(fake.services[7]?.pointerAcceleration == 65_536)
        tuner.restoreAll()
    }

    @Test("A service that doesn't keep the values is left alone after a few tries, until the settings change")
    func givesUp() {
        let fake = FakePointerAccess()
        fake.services[7] = Self.system
        fake.keeps = false
        let tuner = make(fake)
        let off = PointerSettings(acceleration: .off)
        for _ in 0..<10 { tuner.apply([(senderIDs: [7], settings: off)]) }
        let writes = fake.writes
        #expect(writes <= PointerTuner.maxRewrites + 3)
        #expect(tuner.appliedIDs.isEmpty)
        for _ in 0..<10 { tuner.apply([(senderIDs: [7], settings: off)]) }
        #expect(fake.writes == writes)
        tuner.apply([(senderIDs: [7], settings: PointerSettings(acceleration: .on))])
        #expect(fake.writes > writes)
        tuner.restoreAll()
    }

    @Test("After a crash, the next launch restores from the journal")
    func crashRecovery() {
        let fake = FakePointerAccess()
        fake.services[7] = Self.system
        fake.services[8] = Self.system
        do {
            let crashed = make(fake)
            crashed.apply([(senderIDs: [7, 8], settings: PointerSettings(acceleration: .off))])
            #expect(fake.services[7]?.mouseAcceleration == -65_536)
        }
        fake.services[8] = nil   // that one reconnected (new service) meanwhile
        make(fake).restoreFromJournal()
        #expect(fake.services[7] == Self.system)
        #expect(!FileManager.default.fileExists(atPath: journal.path))
    }
}
