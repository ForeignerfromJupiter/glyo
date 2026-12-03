import Foundation
import Testing
@testable import DeviceDatabase

@Suite struct BundledDatabaseTests {
    /// The CI-style schema check: every bundled device file must pass validation.
    @Test func everyBundledDeviceFileIsValid() throws {
        let files = try DeviceDatabase.bundledDeviceFiles()
        #expect(files.count > 100, "expected the libratbag import plus curated files")
        var problems: [String] = []
        var entries: [(entry: DeviceEntry, curated: Bool)] = []
        for (url, curated) in files {
            let data = try Data(contentsOf: url)
            problems += DeviceValidation.problems(inJSON: data, fileName: url.lastPathComponent)
            if let entry = try? JSONDecoder().decode(DeviceEntry.self, from: data) { entries.append((entry, curated)) }
        }
        problems += DeviceValidation.crossFileProblems(entries)
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test func loadsAndPrefersHandWrittenFiles() throws {
        let db = try DeviceDatabase.bundled()
        let master = try #require(db.entries.first { $0.id == "logitech-mx-master-3s" })
        #expect(master.controls?.count == 9, "the curated MX Master 3S file must win over the libratbag one")
        #expect(db.entries.contains { $0.id == "logitech-g304" })
        #expect(Set(db.entries.map(\.id)).count == db.entries.count)
    }

    @Test func vendorNamesComeFromBundledLists() throws {
        let db = try DeviceDatabase.bundled()
        #expect(db.brand(vendorID: 0x046D, fromBluetoothSIG: false) == "Logitech")
        #expect(db.brand(vendorID: 0x05AC, fromBluetoothSIG: false) == "Apple")
        #expect(db.brand(vendorID: 0x004C, fromBluetoothSIG: true) == "Apple")
        #expect(db.brand(vendorID: 0x093A, fromBluetoothSIG: false) == "Pixart Imaging", "chip-maker name shown until renamed (PRD F1)")
    }
}

/// Checks hand-written device files against what real mice reported (recorded fixtures).
@Suite struct LiveFixtureTests {
    struct Fixture: Decodable {
        let hidppName: String
        let features: [String]
    }

    @Test func mxMaster3SFileExpectsOnlyFeaturesTheRealMouseHas() throws {
        let url = try #require(Bundle.module.url(forResource: "Fixtures/mx-master-3s-bluetooth", withExtension: "json"))
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let db = try DeviceDatabase.bundled()
        let entry = try #require(db.entries.first { $0.id == "logitech-mx-master-3s" })
        let live = Set(fixture.features)
        for feature in entry.hidpp?.expectFeatures ?? [] {
            #expect(live.contains(feature), "device file expects \(feature), but the real MX Master 3S doesn't report it")
        }
        let match = DeviceMatcher.match(.init(transport: .receiver, vendorID: 0x046D, productID: 0xC548, hidppName: fixture.hidppName), in: db.entries)
        #expect(match?.entry.id == "logitech-mx-master-3s", "the name the mouse reports must match its file over a receiver too")
    }
}

@Suite struct DeviceMatcherTests {
    private let entries: [DeviceEntry] = {
        func rule(_ t: DeviceEntry.MatchRule.Transport, v: String? = "0x046d", p: String? = nil, w: String? = nil, n: String? = nil) -> DeviceEntry.MatchRule {
            .init(transport: t, vendorId: v, productId: p, wirelessPid: w, hidppName: n)
        }
        func entry(_ id: String, _ rules: [DeviceEntry.MatchRule]) -> DeviceEntry {
            DeviceEntry(id: id, name: id, brand: "Logitech", match: rules, source: "test")
        }
        return [
            entry("mx-master-3s", [rule(.bluetooth, p: "0xb034"), rule(.hidppReceiver, n: "MX Master 3S")]),
            entry("g305", [rule(.hidppReceiver, w: "0x4074")]),
            entry("g304", [rule(.hidppReceiver, n: "G304")]),
            entry("wired", [rule(.usb, p: "0xc08b")]),
            DeviceEntry(id: "template-basic", name: "Basic", brand: "-", match: nil, template: "basic", source: "test"),
        ]
    }()

    @Test func tier1ByBluetoothProductID() {
        let hit = DeviceMatcher.match(.init(transport: .bluetooth, vendorID: 0x046D, productID: 0xB034), in: entries)
        #expect(hit?.entry.id == "mx-master-3s")
        #expect(hit?.reason == .productID)
    }

    @Test func transportMatters() {
        #expect(DeviceMatcher.match(.init(transport: .usb, vendorID: 0x046D, productID: 0xB034), in: entries) == nil)
        #expect(DeviceMatcher.match(.init(transport: .usb, vendorID: 0x046D, productID: 0xC08B), in: entries)?.entry.id == "wired")
    }

    @Test func receiverPrefersNameOverSharedWirelessPID() {
        let g304 = DeviceMatcher.match(.init(transport: .receiver, vendorID: 0x046D, productID: 0xC539, wirelessPID: 0x4074, hidppName: "G304"), in: entries)
        #expect(g304?.entry.id == "g304")
        #expect(g304?.reason == .hidppName)
        let g305 = DeviceMatcher.match(.init(transport: .receiver, vendorID: 0x046D, productID: 0xC539, wirelessPID: 0x4074, hidppName: "G305"), in: entries)
        #expect(g305?.entry.id == "g305")
        #expect(g305?.reason == .wirelessPID)
    }

    @Test func tier2NameMatchesAnyTransport() {
        let viaBolt = DeviceMatcher.match(.init(transport: .receiver, vendorID: 0x046D, productID: 0xC548, wirelessPID: 0xB034, hidppName: "Logitech MX Master 3S"), in: entries)
        #expect(viaBolt?.entry.id == "mx-master-3s")
        let unknownUSB = DeviceMatcher.match(.init(transport: .usb, vendorID: 0x046D, productID: 0xC999, hidppName: "MX Master 3S"), in: entries)
        #expect(unknownUSB?.reason == .hidppName)
    }

    @Test func unknownDevicesDoNotMatch() {
        #expect(DeviceMatcher.match(.init(transport: .usb, vendorID: 0x093A, productID: 0x2510), in: entries) == nil)
        #expect(DeviceMatcher.match(.init(transport: .receiver, vendorID: 0x046D, productID: 0xC539, wirelessPID: 0x9999), in: entries) == nil)
    }

    @Test func nameNormalization() {
        #expect(DeviceMatcher.normalize("Logitech MX Master 3S") == DeviceMatcher.normalize("mx-master 3s"))
        #expect(DeviceMatcher.normalize("") == "")
    }
}

@Suite struct DeviceValidationTests {
    private func problems(_ json: String) -> [String] {
        DeviceValidation.problems(inJSON: Data(json.utf8), fileName: "test.json")
    }

    @Test func acceptsAMinimalFile() {
        #expect(problems(#"{"id":"acme-m1","name":"M1","brand":"Acme","match":[{"transport":"usb","vendorId":"0x1234","productId":"0xabcd"}],"source":"me"}"#).isEmpty)
    }

    @Test func rejectsCommonMistakes() {
        #expect(!problems(#"{"id":"Acme M1","name":"M1","brand":"Acme","source":"me"}"#).isEmpty, "bad id")
        #expect(!problems(#"{"id":"a","name":"M1","brand":"Acme","source":"me","colour":"red"}"#).isEmpty, "unknown key")
        #expect(!problems(#"{"id":"a","name":"M1","brand":"Acme","source":"me","match":[{"transport":"usb","vendorId":"0x1234"}]}"#).isEmpty, "missing productId")
        #expect(!problems(#"{"id":"a","name":"M1","brand":"Acme","source":"me","match":[{"transport":"usb","vendorId":"0X1234","productId":"0xABCD"}]}"#).isEmpty, "uppercase hex")
        #expect(!problems(#"{"id":"a","name":"M1","brand":"Acme","source":"me","controls":[{"id":"w","kind":"wheel"}]}"#).isEmpty, "wheel without axis")
        #expect(!problems(#"{"id":"a","name":"M1","brand":"Acme","source":"me","template":"fancy"}"#).isEmpty, "unknown template")
        #expect(!problems("not json").isEmpty)
    }
}

@Suite struct BrandNameTests {
    @Test func cleansRegistryNames() {
        #expect(BrandName.clean("Logitech, Inc.") == "Logitech")
        #expect(BrandName.clean("Apple, Inc.") == "Apple")
        #expect(BrandName.clean("Pixart Imaging, Inc.") == "Pixart Imaging")
        #expect(BrandName.clean("SHARKOON Technologies GmbH") == "SHARKOON")
        #expect(BrandName.clean("Texas Instruments Inc.") == "Texas Instruments")
        #expect(BrandName.clean("Holtek Semiconductor, Inc.") == "Holtek Semiconductor")
        #expect(BrandName.clean("AXsensor AB (publ)") == "AXsensor")
        #expect(!BrandName.clean("Inc.").isEmpty, "never cleans a name down to nothing")
        #expect(BrandName.clean("   ") == "   ", "keeps the raw text when nothing useful is left")
    }
}
