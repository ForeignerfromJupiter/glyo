import Foundation
import GlyoModel
import Testing
@testable import DeviceKit
@testable import HIDPP

/// Replays HID++ traffic recorded from a real MX Master 3S (Bluetooth) on Nov 9, 2026. Requests that were
/// recorded get their recorded reply. Anything else (writes) gets an echo, like the real mouse.
final class ReplayDevice: HIDPPDeviceIO, @unchecked Sendable {
    let maxOutputReportSize = 20
    private var replies: [String: [UInt8]]
    private let lock = NSLock()
    private var _sent: [[UInt8]] = []
    weak var channel: HIDPPChannel?
    /// Called with each sent report before it's answered (to check ordering, like the journal).
    var onSend: (([UInt8]) -> Void)?

    init(fixture: Fixture, overrides: [String: String] = [:]) {
        var map: [String: [UInt8]] = [:]
        var lastOut: String?
        for exchange in fixture.exchanges {
            if exchange.dir == "out" { lastOut = exchange.hex } else if let out = lastOut { map[out] = Self.bytes(exchange.hex); lastOut = nil }
        }
        for (out, reply) in overrides { map[out] = Self.bytes(reply) }
        replies = map
    }

    var sent: [[UInt8]] { lock.withLock { _sent } }

    /// What it doesn't answer: feature indexes, as if it fell asleep in between. Nil: everything.
    var deaf: Set<UInt8>? = []

    func send(_ report: [UInt8]) throws(HIDPPError) {
        if deaf?.contains(report[2]) != false { throw .timeout }
        lock.withLock { _sent.append(report) }
        onSend?(report)
        let key = report.map { String(format: "%02x", $0) }.joined(separator: " ")
        let reply = lock.withLock { replies[key] }
        channel?.receive(reply ?? report)
    }

    /// The mouse changed by itself (for example its wheel-mode button was pressed): answer `request` differently from now on.
    func setReply(_ request: String, _ reply: String) { lock.withLock { replies[request] = Self.bytes(reply) } }

    static func bytes(_ hex: String) -> [UInt8] { hex.split(separator: " ").map { UInt8($0, radix: 16)! } }

    struct Fixture: Decodable {
        struct Exchange: Decodable { var dir: String; var hex: String }
        var features: [String]
        var exchanges: [Exchange]
    }

    /// `overrides`: request hex → reply hex, to replay the same mouse in another state.
    static func mxMaster(overrides: [String: String] = [:]) throws -> (ReplayDevice, HIDPPChannel, [UInt16]) {
        let url = try #require(Bundle.module.url(forResource: "mx-master-3s-bluetooth-m4", withExtension: "json", subdirectory: "Fixtures"))
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let device = ReplayDevice(fixture: fixture, overrides: overrides)
        let channel = try HIDPPChannel(io: device)
        device.channel = channel
        return (device, channel, fixture.features.compactMap { UInt16($0, radix: 16) })
    }
}

private final class PostedButtons: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []
    func add(_ s: String) { lock.withLock { list.append(s) } }
    var all: [String] { lock.withLock { list } }
}

private func tempDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("glyo-tests-\(UUID().uuidString)")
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

    /// Undo in the main window: a wheel setting that was never chosen means "leave the wheel alone", so taking a change
    /// back in the settings writes nothing. The wheel's own old values are written instead.
    @Test func theWheelGetsItsOldValuesBack() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let journal = DivertJournal(directory: dir), backups = LogitechBackupStore(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        let before = try #require(session.state.wheel)

        let write: [UInt8] = [0xFF, 0x0E, 0x1A]

        // Nothing changed on the mouse: nothing to write.
        session.writeWheel(before)
        #expect(!containsRequest(device.sent, write))

        // "Always clicks", and how the mouse reports it afterwards.
        session.apply(LogitechDesired(settings: .init(wheelMode: .ratchet)), journal: journal, backups: backups)
        #expect(containsRequest(device.sent, write + [0x02, 0xFF]))
        let zeros = String(repeating: " 00", count: 12)
        device.setReply("11 ff 0e 0a 00 00 00 00" + zeros, "11 ff 0e 0a 02 ff 0a 00" + zeros)
        session.readWheel()
        #expect(session.state.wheel?.mode == .ratchet)

        // Taking it back in the settings alone writes nothing.
        let count = device.sent.count
        session.apply(LogitechDesired(), journal: journal, backups: backups)
        #expect(!containsRequest(Array(device.sent.dropFirst(count)), write))
        #expect(session.writeWheel(before))
        #expect(containsRequest(Array(device.sent.dropFirst(count)), write + [0x02, 12]))
    }

    /// "Put the mouse back": what the mouse didn't take stays saved, and it says so.
    @Test func putBackKeepsWhatTheMouseDidNotTake() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let journal = DivertJournal(directory: dir), backups = LogitechBackupStore(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        session.apply(LogitechDesired(settings: .init(wheelMode: .ratchet, dpi: 1000)), journal: journal, backups: backups)
        let saved = try #require(backups.backup(for: "MX Master 3S"))
        #expect(saved.wheelMode != nil && saved.dpi == 2350)
        session.apply(LogitechDesired(), journal: journal, backups: backups)

        // Asleep: nothing was written, so nothing is thrown away.
        device.deaf = nil
        #expect(!session.restoreDefaults(backups: backups))
        #expect(backups.backup(for: "MX Master 3S") == saved)
        #expect(session.state.hasBackup && session.state.problem != nil)
        // It still says so after the next app switch.
        device.deaf = []
        session.apply(LogitechDesired(), journal: journal, backups: backups)
        #expect(session.state.problem != nil)

        // Only the sensor (index 0x0D) doesn't answer: the wheel is done, the sensor's old speed stays.
        device.deaf = [0x0D]
        #expect(!session.restoreDefaults(backups: backups))
        #expect(backups.backup(for: "MX Master 3S") == .init(dpi: 2350))
        #expect(LogitechBackupStore(directory: dir).backup(for: "MX Master 3S") == .init(dpi: 2350))

        device.deaf = []
        #expect(session.restoreDefaults(backups: backups))
        #expect(backups.backup(for: "MX Master 3S") == nil)
        #expect(!session.state.hasBackup && session.state.problem == nil)
    }

    /// The mouse answers, but keeps its own speed: that isn't put back either.
    @Test func putBackNoticesASpeedTheMouseKept() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let journal = DivertJournal(directory: dir), backups = LogitechBackupStore(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        backups.record(for: "MX Master 3S") { $0.dpi = 2350 }
        device.setReply("11 ff 0d 2a" + String(repeating: " 00", count: 16), "11 ff 0d 2a 00 03 e8 03 e8" + String(repeating: " 00", count: 11))
        #expect(!session.restoreDefaults(backups: backups))
        #expect(backups.backup(for: "MX Master 3S")?.dpi == 2350)
    }

    @Test func nothingIsPutBackWhileStandingAside() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let journal = DivertJournal(directory: dir), backups = LogitechBackupStore(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        backups.record(for: "MX Master 3S") { $0.dpi = 1000 }
        let wheel = LogitechDeviceState.Wheel(freeSpinning: true, autoDisengage: 12)
        session.apply(.handsOff, journal: journal, backups: backups)
        let count = device.sent.count
        #expect(!session.restoreDefaults(backups: backups))
        // Not done: the old values have to wait.
        #expect(!session.writeWheel(wheel))
        #expect(!session.writeSensor(.init(dpi: 1000, reportRateMs: nil)))
        #expect(device.sent.count == count)
        #expect(backups.backup(for: "MX Master 3S")?.dpi == 1000)
    }

    /// Undo while the mouse was away or asleep: its old values wait until it really took them.
    @Test func oldValuesWaitUntilTheMouseTookThem() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let journal = DivertJournal(directory: dir), backups = LogitechBackupStore(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        session.apply(LogitechDesired(), journal: journal, backups: backups)
        let old = LogitechDeviceState.Wheel(freeSpinning: true, autoDisengage: 12)
        func wheelWrites() -> Int { device.sent.filter { $0[2] == 0x0E && $0[3] >> 4 == 1 }.count }

        var waiting = WaitingValues()
        waiting.put(wheel: old, sensor: .init(dpi: 1000, reportRateMs: nil), for: "mx")
        device.deaf = nil
        waiting.give(to: session)
        #expect(waiting.wheels["mx"] == old && waiting.sensors["mx"]?.dpi == 1000)
        // Another mouse app took over and left again, with the same settings: still waiting.
        var aside = LogitechDesired(); aside.standAside = true
        waiting.settingsChanged(from: LogitechDesired(), to: aside, for: "mx")
        waiting.settingsChanged(from: aside, to: LogitechDesired(), for: "mx")
        #expect(waiting.wheels["mx"] == old)

        device.deaf = []
        waiting.give(to: session)
        #expect(waiting.wheels.isEmpty && waiting.sensors.isEmpty)
        #expect(wheelWrites() == 1)

        // Set again since: that wins, and the sensor's old speed still waits.
        waiting.put(wheel: old, sensor: .init(dpi: 1000, reportRateMs: nil), for: "mx")
        waiting.settingsChanged(from: LogitechDesired(), to: LogitechDesired(settings: .init(wheelMode: .ratchet)), for: "mx")
        #expect(waiting.wheels.isEmpty && waiting.sensors["mx"] != nil)
    }

    /// The same for the sensor: Undo writes the speed the mouse had, because "never chosen" writes nothing.
    @Test func theSensorGetsItsOldSpeedBack() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let journal = DivertJournal(directory: dir), backups = LogitechBackupStore(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        let before = session.state.sensor
        #expect(before == .init(dpi: 2350, reportRateMs: nil))
        let write: [UInt8] = [0xFF, 0x0D, 0x3A, 0x00]

        #expect(session.writeSensor(before))
        #expect(!containsRequest(device.sent, write))

        let ask = "11 ff 0d 2a" + String(repeating: " 00", count: 16)
        device.setReply(ask, "11 ff 0d 2a 00 03 e8 03 e8" + String(repeating: " 00", count: 11))
        session.apply(LogitechDesired(settings: .init(dpi: 1000)), journal: journal, backups: backups)
        #expect(session.state.dpi?.current == 1000)

        let count = device.sent.count
        session.apply(LogitechDesired(), journal: journal, backups: backups)
        #expect(!containsRequest(Array(device.sent.dropFirst(count)), write))
        device.setReply(ask, "11 ff 0d 2a 00 09 2e 03 e8" + String(repeating: " 00", count: 11))
        #expect(session.writeSensor(before))
        #expect(containsRequest(Array(device.sent.dropFirst(count)), write + [0x09, 0x2E]))
        #expect(session.state.dpi?.current == 2350)
    }

    /// Per-app settings give a button back when the app in front changes. If it's held right then, the mouse never
    /// reports its release to Glyo, so Glyo must end the press itself, even with other buttons still taken over.
    @Test func aHeldButtonThatIsGivenBackIsReleased() throws {
        let (_, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let journal = DivertJournal(directory: dir), backups = LogitechBackupStore(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        let posted = PostedButtons()
        session.router.postButton = { number, down, _ in posted.add("\(number) \(down ? "down" : "up")") }
        session.apply(LogitechDesired(divert: [0x00C3: true, 0x00C4: false]), journal: journal, backups: backups)

        let press = HIDPPReport(bytes: ReplayDevice.bytes("11 FF 09 00 00 C3 00 00 00 00 00 00 00 00 00 00 00 00 00 00"))!
        #expect(session.router.handle(press))
        session.apply(LogitechDesired(divert: [0x00C4: false]), journal: journal, backups: backups)
        #expect(posted.all == ["24 down", "24 up"])

        // Taken over again later, its next press counts as a new one.
        session.apply(LogitechDesired(divert: [0x00C3: true, 0x00C4: false]), journal: journal, backups: backups)
        _ = session.router.handle(press)
        #expect(posted.all == ["24 down", "24 up", "24 down"])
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

    /// Nov 11, 2026: Options+ was uninstalled and the MX was left in free-spin (recorded reply 01 12 0a). Glyo's saved
    /// "SmartShift (auto)" must switch it back to ratchet when the mouse connects.
    @Test func savedSmartShiftPutsAFreeSpinningWheelBackInRatchet() throws {
        let zeros = " 00 00 00 00 00 00 00 00 00 00 00 00"   // pads to 20 bytes
        let (device, channel, features) = try ReplayDevice.mxMaster(overrides: [
            "11 ff 0e 0a 00 00 00 00" + zeros: "11 ff 0e 0a 01 12 0a 00" + zeros,
        ])
        let dir = tempDirectory()
        let backups = LogitechBackupStore(directory: dir)
        let journal = DivertJournal(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        #expect(session.state.wheel?.freeSpinning == true)
        session.apply(LogitechDesired(settings: LogitechSettings(wheelMode: .smartShift, smartShiftThreshold: 18)),
                      journal: journal, backups: backups)
        // 0x2110 (index 0x0E) function 1: mode 2 (ratchet), threshold unchanged (already 18).
        #expect(containsRequest(device.sent, [0xFF, 0x0E, 0x1A, 0x02, 0x00]))
    }

    /// The mouse's own wheel-mode button must keep its choice: re-applying the same saved settings (which the app
    /// does on every settings or device change) writes nothing. A reconnect writes the saved settings again.
    @Test func sameSavedSettingsAreNotWrittenAgainUntilTheMouseReconnects() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()   // recorded: ratchet, threshold 12
        let dir = tempDirectory()
        let backups = LogitechBackupStore(directory: dir)
        let journal = DivertJournal(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        let wanted = LogitechDesired(settings: LogitechSettings(wheelMode: .smartShift, smartShiftThreshold: 18, dpi: 2650))
        func writes() -> Int { device.sent.filter { ($0[2] == 0x0E && $0[3] >> 4 == 1) || ($0[2] == 0x0D && $0[3] >> 4 == 3) }.count }

        session.apply(wanted, journal: journal, backups: backups)
        #expect(writes() == 2, "threshold 18 and 2650 DPI are written once")
        // The replayed mouse still reports threshold 12 and 2350 DPI, like a mouse whose button was just pressed.
        session.apply(wanted, journal: journal, backups: backups)
        session.apply(wanted, journal: journal, backups: backups)
        #expect(writes() == 2, "re-applying the same settings leaves the mouse's own choice alone")

        session.forgetDiverts()   // the mouse reconnected
        session.apply(wanted, journal: journal, backups: backups)
        #expect(writes() == 4, "after a reconnect the saved settings are written again")
    }

    /// Nov 11, 2026: the button behind the wheel switched the MX to free-spin, and the mouse sent no notification
    /// (its wheel isn't diverted). Picking a mode in Glyo must still switch it back: Glyo reads the wheel fresh and
    /// always writes the chosen mode.
    @Test func choosingAModeWorksAfterTheButtonChangedItSilently() throws {
        let zeros = " 00 00 00 00 00 00 00 00 00 00 00 00"
        let (device, channel, features) = try ReplayDevice.mxMaster()   // recorded: ratchet, threshold 12
        let dir = tempDirectory()
        let backups = LogitechBackupStore(directory: dir)
        let journal = DivertJournal(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        session.apply(LogitechDesired(settings: LogitechSettings(wheelMode: .smartShift, smartShiftThreshold: 12)), journal: journal, backups: backups)
        #expect(session.state.wheel?.freeSpinning == false)

        device.setReply("11 ff 0e 0a 00 00 00 00" + zeros, "11 ff 0e 0a 01 0c 0a 00" + zeros)   // button pressed: free-spin
        let before = device.sent.count
        session.apply(LogitechDesired(settings: LogitechSettings(wheelMode: .ratchet, smartShiftThreshold: 12)), journal: journal, backups: backups)
        let wheelWrites = device.sent.dropFirst(before).filter { $0[2] == 0x0E && $0[3] >> 4 == 1 }
        #expect(wheelWrites.count == 1)
        #expect(wheelWrites.first.map { Array($0[4...5]) } == [0x02, 0xFF], "mode 2 (ratchet) is sent, with SmartShift off")
    }

    /// Logi Options+ running: Glyo writes nothing, not even crash recovery or handing buttons back.
    @Test func standingAsideWritesNothingToTheMouse() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let journal = DivertJournal(directory: dir)
        journal.set(.init(controls: [0x00C3], thumbWheel: true), for: "mx")
        let backups = LogitechBackupStore(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups, standAside: true)
        session.apply(.handsOff, journal: journal, backups: backups)
        // Only reads: every function number used is a getter for its feature (no fn 3 on 0x1B04, no fn 2 on 0x2150, no fn 1 on 0x2110).
        let writes = device.sent.filter { r in
            (r[2] == 0x09 && r[3] >> 4 == 3) || (r[2] == 0x10 && r[3] >> 4 == 2) || (r[2] == 0x0E && r[3] >> 4 == 1) || (r[2] == 0x0D && r[3] >> 4 == 3)
        }
        #expect(writes.isEmpty)
        #expect(session.state.problem?.contains("Another mouse app") == true)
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

    @Test func sessionIDsMapBackToTheirDevice() {
        #expect(LogitechProber.groupingKey(forSessionID: "0x14100000") == "0x14100000")
        #expect(LogitechProber.groupingKey(forSessionID: "receiver-0x14100000-slot2") == "receiver-0x14100000")
        #expect(LogitechProber.groupingKey(forSessionID: LogitechProber.slotID("abc", 1)) == "abc")
        #expect(LogitechProber.groupingKey(forSessionID: "name-slotted") == "name-slotted", "only a numeric slot suffix")
    }

    /// Finer wheel steps: the main wheel (0x2121, index 0x0F on the recorded MX) is diverted in high resolution,
    /// listed in the crash note first, and given back in normal resolution.
    @Test func finerWheelStepsDivertTheMainWheelAndGiveItBack() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        let journal = DivertJournal(directory: dir)
        let backups = LogitechBackupStore(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: backups)
        #expect(session.state.hiRes?.multiplier == 15)

        var journalAtDivert: DivertJournal.Entry?
        device.onSend = { report in
            // setWheelMode (index 0x0F, function 2) with the divert bit.
            if report[2] == 0x0F, report[3] >> 4 == 2, report[4] & 0x01 != 0 { journalAtDivert = journal.entry(for: "mx") }
        }
        session.apply(LogitechDesired(divertMainWheel: true), journal: journal, backups: backups)
        #expect(containsRequest(device.sent, [0xFF, 0x0F, 0x2A, 0x03]), "divert + high resolution")
        #expect(journalAtDivert?.mainWheel == true, "in the crash note before the divert")
        #expect(session.state.hiRes?.enabled == true)

        session.apply(LogitechDesired(), journal: journal, backups: backups)
        #expect(containsRequest(device.sent, [0xFF, 0x0F, 0x2A, 0x00]), "back to macOS, normal resolution")
        #expect(journal.entry(for: "mx") == nil)
    }

    @Test func aMainWheelLeftDivertedByACrashIsGivenBack() throws {
        let (device, channel, features) = try ReplayDevice.mxMaster()
        let dir = tempDirectory()
        DivertJournal(directory: dir).set(.init(mainWheel: true), for: "mx")
        let journal = DivertJournal(directory: dir)
        let session = LogitechSession(id: "mx", endpoint: .direct(channel), name: "MX Master 3S")
        session.attach(features: features, journal: journal, backups: LogitechBackupStore(directory: dir))
        #expect(containsRequest(device.sent, [0xFF, 0x0F, 0x2A, 0x00]))
        #expect(journal.entry(for: "mx") == nil)
    }

    @Test func olderCrashNotesWithoutTheMainWheelStillLoad() throws {
        let dir = tempDirectory()
        let url = dir.appendingPathComponent("diverts-active.json")
        try Data(#"{"mx":{"controls":[195],"thumbWheel":false}}"#.utf8).write(to: url)
        #expect(DivertJournal(directory: dir).entry(for: "mx")?.controls == [0x00C3])
    }
}

