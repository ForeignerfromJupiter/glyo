import Foundation
import GlideModel
import Testing
@testable import DeviceKit
@testable import HIDPP

/// Replays HID++ traffic recorded from a real MX Master 3S (Bluetooth) on Nov 9, 2026. Requests that were
/// recorded get their recorded reply. Anything else (writes) gets an echo, like the real mouse.
final class ReplayDevice: HIDPPDeviceIO, @unchecked Sendable {
    let maxOutputReportSize = 20
    private let replies: [String: [UInt8]]
    private let lock = NSLock()
    private var _sent: [[UInt8]] = []
    weak var channel: HIDPPChannel?
    /// Called with each sent report before it's answered (to check ordering, like the journal).
    var onSend: (([UInt8]) -> Void)?

    init(fixture: Fixture) {
        var map: [String: [UInt8]] = [:]
        var lastOut: String?
        for exchange in fixture.exchanges {
            if exchange.dir == "out" { lastOut = exchange.hex } else if let out = lastOut { map[out] = Self.bytes(exchange.hex); lastOut = nil }
        }
        replies = map
    }

    var sent: [[UInt8]] { lock.withLock { _sent } }

    func send(_ report: [UInt8]) throws(HIDPPError) {
        lock.withLock { _sent.append(report) }
        onSend?(report)
        let key = report.map { String(format: "%02x", $0) }.joined(separator: " ")
        channel?.receive(replies[key] ?? report)
    }

    static func bytes(_ hex: String) -> [UInt8] { hex.split(separator: " ").map { UInt8($0, radix: 16)! } }

    struct Fixture: Decodable {
        struct Exchange: Decodable { var dir: String; var hex: String }
        var features: [String]
        var exchanges: [Exchange]
    }

    static func mxMaster() throws -> (ReplayDevice, HIDPPChannel, [UInt16]) {
        let url = try #require(Bundle.module.url(forResource: "mx-master-3s-bluetooth-m4", withExtension: "json", subdirectory: "Fixtures"))
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let device = ReplayDevice(fixture: fixture)
        let channel = try HIDPPChannel(io: device)
        device.channel = channel
        return (device, channel, fixture.features.compactMap { UInt16($0, radix: 16) })
    }
}

private func tempDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("glide-tests-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// True if `sent` contains a report whose bytes 1... start with `prefix` (device index, feature index, function+swID, params).
private func containsRequest(_ sent: [[UInt8]], _ prefix: [UInt8]) -> Bool {
    sent.contains { Array($0.dropFirst().prefix(prefix.count)) == prefix }
}

@Suite("Logitech session (recorded MX Master 3S)")
struct LogitechSessionTests {
    @Test func attachReadsTheLiveMouseState() throws {
        let (_, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: DivertJournal(directory: dir), backups: LogitechBackupStore(directory: dir))
        let state = session.state

        #expect(state.wheel == .init(freeSpinning: false, autoDisengage: 12, autoDisengageDefault: 10))
        #expect(state.wheel?.mode == .smartShift)
        #expect(state.hiRes == .init(enabled: false, multiplier: 15))
        #expect(state.battery?.percent == 55)
        #expect(state.dpi?.current == 2350)
        #expect(state.dpi?.defaultValue == 1000)
        #expect(state.dpi?.choices.first == 200)
        #expect(state.dpi?.choices.last == 8000)
        #expect(state.dpi?.choices.count == 157)   // 200...8000 in steps of 50
        #expect(state.thumbWheelTouch == true)
        // Seven physical controls (the virtual gesture control 0x00D7 is hidden).
        #expect(state.controls.map(\.cid) == [0x0050, 0x0051, 0x0052, 0x0053, 0x0056, 0x00C3, 0x00C4])
        let gesture = try #require(state.controls.first { $0.cid == 0x00C3 })
        #expect(gesture.divertable && gesture.rawXY && !gesture.diverted)
        #expect(state.controls.first { $0.cid == 0x0050 }?.divertable == false)
    }

    @Test func divertWritesTheJournalBeforeTakingOverAndReleasesCleanly() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let journal = DivertJournal(directory: dir)
        let backups = LogitechBackupStore(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)

        var journalAtDivert: DivertJournal.Entry?
        device.onSend = { report in
            // setCidReporting (index 0x09, function 3) with divert on.
            if report[2] == 0x09, report[3] >> 4 == 3, report[6] & 0x01 != 0 { journalAtDivert = journal.entry(for: "mx") }
        }
        session.apply(LogitechDesired(divert: [0x00C3: true]), journal: journal, backups: backups)
        // Divert + raw XY, each with its "valid" bit: 0x33.
        #expect(containsRequest(device.sent, [0xFF, 0x09, 0x3A, 0x00, 0xC3, 0x33]))
        #expect(journalAtDivert?.controls == [0x00C3])
        #expect(session.state.controls.first { $0.cid == 0x00C3 }?.diverted == true)

        session.apply(LogitechDesired(), journal: journal, backups: backups)
        #expect(containsRequest(device.sent, [0xFF, 0x09, 0x3A, 0x00, 0xC3, 0x22]))
        #expect(journal.entry(for: "mx") == nil)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("diverts-active.json").path))
    }

    @Test func leftoverDivertsFromACrashAreReleasedOnAttach() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let crashed = DivertJournal(directory: dir)
        crashed.set(.init(controls: [0x00C3], thumbWheel: true), for: "mx")

        let journal = DivertJournal(directory: dir)   // a fresh launch reads the note from disk
        #expect(journal.entry(for: "mx")?.controls == [0x00C3])
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: LogitechBackupStore(directory: dir))

        #expect(containsRequest(device.sent, [0xFF, 0x09, 0x3A, 0x00, 0xC3, 0x22]))
        // Thumb wheel (index 0x10) back to native reporting, invert unchanged.
        #expect(containsRequest(device.sent, [0xFF, 0x10, 0x2A, 0x00, 0x00]))
        #expect(journal.entry(for: "mx") == nil)
    }

    @Test func wheelModeWritesOnlyWhatChangedAndBacksUpFirst() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let backups = LogitechBackupStore(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        let journal = DivertJournal(directory: dir)
        session.attach(features: features, journal: journal, backups: backups)

        session.apply(LogitechDesired(settings: LogitechSettings(wheelMode: .freeSpin)), journal: journal, backups: backups)
        // SmartShift 0x2110 (index 0x0E) function 1: mode 1 (free-spin), threshold and default unchanged (0).
        #expect(containsRequest(device.sent, [0xFF, 0x0E, 0x1A, 0x01, 0x00, 0x00]))
        let backup = try #require(backups.backup(for: "MX Master 3S"))
        #expect(backup.wheelMode == SmartShift.ratchet)
        #expect(backup.autoDisengage == 12)

        // Nothing to change: no write at all.
        let before = device.sent.count
        session.apply(LogitechDesired(settings: LogitechSettings(dpi: 2350)), journal: journal, backups: backups)
        #expect(!device.sent.dropFirst(before).contains { $0[2] == 0x0D && $0[3] >> 4 == 3 })
    }

    @Test func dpiWriteIsBigEndian() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let backups = LogitechBackupStore(directory: dir)
        let journal = DivertJournal(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        session.apply(LogitechDesired(settings: LogitechSettings(dpi: 1600)), journal: journal, backups: backups)
        #expect(containsRequest(device.sent, [0xFF, 0x0D, 0x3A, 0x00, 0x06, 0x40]))
        #expect(backups.backup(for: "MX Master 3S")?.dpi == 2350)
    }
}
