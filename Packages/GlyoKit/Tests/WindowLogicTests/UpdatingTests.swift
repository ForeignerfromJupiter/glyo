import DeviceDatabase
@testable import DeviceKit
import Foundation
import GlyoModel
import Profiles
import Testing
@testable import WindowLogic

/// Coming from 1.0.5. The files were written by 1.0.5's own code (tag v1.0.5), with one setting of every kind in them.
@Suite struct UpdatingTests {
    private let folder = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("from-1.0.5")

    /// Everything in `old` is in `new` too, with the same value. What's only in `new` comes back.
    private func missing(_ old: Any, in new: Any?, at path: String = "", added: inout [String]) -> [String] {
        switch (old, new) {
        case let (old as [String: Any], new as [String: Any]):
            added += new.keys.filter { old[$0] == nil }.map { path + "/" + $0 }
            return old.keys.sorted().flatMap { missing(old[$0]!, in: new[$0], at: path + "/" + $0, added: &added) }
        // The two buttons of a pair are a set: saved in any order.
        case let (old as [Int], new as [Int]): return Set(old) == Set(new) ? [] : [path]
        case let (old as [Any], new as [Any]) where old.count == new.count:
            return zip(old, new).enumerated().flatMap { missing($1.0, in: $1.1, at: path + "/\($0)", added: &added) }
        case let (old as NSObject, new as NSObject): return old == new ? [] : [path]
        default: return [path]
        }
    }

    @Test func settingsStayExactlyAsTheyWere() throws {
        let file = try Data(contentsOf: folder.appendingPathComponent("settings.json"))
        let loaded = GlyoSettings.load(file)
        #expect(loaded.complete)
        var added: [String] = []
        let saved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(loaded.settings))
        #expect(missing(try JSONSerialization.jsonObject(with: file), in: saved, added: &added) == [])
        // What's new since then, and it does nothing until someone picks something.
        #expect(Set(added) == ["/offMice", "/pointerLook"])
        #expect(loaded.settings.offMice.isEmpty)
        #expect(loaded.settings.pointerLook == PointerLook())
        // Spot checks, so an empty file couldn't pass.
        #expect(loaded.settings.profiles.map(\.name) == ["Figma", "Parallels", "Desk mouse", "Studio Display"])
        #expect(loaded.settings.devices.count == 2 && loaded.settings.buttons.count == 5 && loaded.settings.chords.count == 2)
        #expect(loaded.settings.ring.slots.count == 6 && loaded.settings.profiles[0].ring?.size == .small)
    }

    /// Opening the window changes nothing by itself: the places it shows are the ones that were there.
    @Test func theWindowReadsThemAsTheyAre() throws {
        let settings = GlyoSettings.load(try Data(contentsOf: folder.appendingPathComponent("settings.json"))).settings
        for target in [Scope.Target.every] + settings.profiles.map({ .profile($0.id) }) {
            #expect(Scope(settings, target).settings == settings)
        }
        // Filling the starting ring with apps leaves a ring of your own alone.
        #expect(settings.ring.seedingApps(["/Applications/Safari.app"]) == settings.ring)
    }

    @Test func savedProfilesLoad() throws {
        let settings = GlyoSettings.load(try Data(contentsOf: folder.appendingPathComponent("settings.json"))).settings
        let file = try ProfileTransfer.preview(Data(contentsOf: folder.appendingPathComponent("everything.glyoprofile")), into: [])
        let loaded = ProfileTransfer.merging(file, keepRisky: true, into: [])
        #expect(loaded.map(\.name) == settings.profiles.map(\.name) && loaded.map(\.match) == settings.profiles.map(\.match))
        #expect(loaded.map(\.overrides) == settings.profiles.map(\.overrides) && loaded.map(\.ring) == settings.profiles.map(\.ring))
        #expect(loaded.map(\.glyoOff) == settings.profiles.map(\.glyoOff))
    }

    /// A mouse Glyo knows, and one set up with 1.0.5's setup, never count as new. One nobody set up does.
    @Test func noMouseIsNewAgain() throws {
        let database = try DeviceDatabase.bundled(userDirectory: folder.appendingPathComponent("devices"))
        func isNew(_ product: UInt16, _ vendor: UInt16, _ transport: String = "USB", in database: DeviceDatabase) throws -> Bool {
            let record = HIDDeviceRecord(registryID: 1, vendorID: vendor, productID: product, product: "Mouse", manufacturer: nil, transport: transport,
                                         serial: nil, locationID: 0x0010_0000, primaryUsagePage: 1, primaryUsage: 2, maxOutputReportSize: 0, builtIn: false)
            return OpensByItself.Mouse(try #require(DeviceAssembler.assemble(records: [record], directHIDPP: [:], receivers: [:], database: database).first)) != nil
        }
        #expect(try !isNew(0x0001, 0x1234, in: database))
        #expect(try isNew(0x0001, 0x1234, in: DeviceDatabase.bundled(userDirectory: nil)))
        #expect(try isNew(0x0003, 0x1234, in: database))
        // The MX Master 3S over Bluetooth.
        #expect(try !isNew(0xB034, 0x046D, "Bluetooth Low Energy", in: database))
    }
}
