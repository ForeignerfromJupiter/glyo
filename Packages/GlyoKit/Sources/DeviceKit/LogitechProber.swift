import Foundation
import GlyoModel
import HIDPP
import IOKit
import os

/// Runs every HID++ conversation on one serial background queue. It never touches the main thread or
/// the RT thread. Results are reported through callbacks, which the monitor hops onto the main thread.
///
/// M1 used it to identify mice. From M4 it also keeps a long-lived `LogitechSession` per Logitech mouse
/// that has settings Glyo controls: direct (Bluetooth or wired) mice keep their channel open, and mice
/// behind a receiver share the receiver's channel.
final class LogitechProber: @unchecked Sendable {
    let queue = DispatchQueue(label: "io.github.foreignerfromjupiter.Glyo.hidpp-probe", qos: .utility)
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "hidpp")
    /// Open receiver channels, kept open for connection notifications. Only touched on `queue`.
    private var receiverChannels: [String: (channel: IOHIDChannel, family: LogitechReceiverFamily)] = [:]
    private var pendingSlotRefresh: [String: DispatchWorkItem] = [:]
    /// Direct devices whose channel stays open for their session. Only touched on `queue`.
    private var directChannels: [String: IOHIDChannel] = [:]
    /// Sessions by device ID (the `PointingDevice.id`). Only touched on `queue`.
    private var sessions: [String: LogitechSession] = [:]
    /// Receiver slot sessions are found by device index when a notification comes in.
    private let slotRoutes = SlotRoutes()
    private var desired: [String: LogitechDesired] = [:]
    /// One sender ID per device grouping key, so virtual buttons can say which mouse they came from.
    private var senders: [String: UInt64] = [:]
    private var lastActiveID: String?
    /// Wheel values to put back once a mouse that's away connects again (Undo while it was off).
    private var oldWheels: [String: LogitechDeviceState.Wheel] = [:]
    private var oldSensors: [String: LogitechDeviceState.Sensor] = [:]
    private let journal: DivertJournal
    private let backups: LogitechBackupStore
    private let supportDirectory: URL

    var onDirectResult: (@Sendable (_ key: String, _ details: HIDPPDetails?) -> Void)?
    var onReceiverResult: (@Sendable (_ key: String, _ info: ReceiverInfo) -> Void)?
    /// Logitech state for a device ID, or nil when its session ended.
    var onLogitechState: (@Sendable (_ id: String, _ state: LogitechDeviceState?) -> Void)?

    init(supportDirectory: URL) {
        journal = DivertJournal(directory: supportDirectory)
        backups = LogitechBackupStore(directory: supportDirectory)
        self.supportDirectory = supportDirectory
    }

    /// Device IDs a previous run left with diverted controls (crash recovery, for the log).
    var leftoverDiverts: [String] { Array(journal.all.keys) }

    // MARK: Direct devices (Bluetooth, wired)

    /// Asks a direct Logitech device for its name, protocol version and feature list. If it has settings
    /// Glyo controls, the channel stays open and a session starts. Otherwise the channel closes.
    func probeDirect(key: String, service: io_service_t) {
        IOObjectRetain(service)
        queue.async { [self] in
            defer { IOObjectRelease(service) }
            endSession(key)
            directChannels.removeValue(forKey: key)?.close()
            guard let io = IOHIDChannel.open(service: service, label: "direct") else {
                log.notice("HID++ channel unavailable for \(key, privacy: .public)")
                onDirectResult?(key, nil)
                return
            }
            let endpoint = HIDPPEndpoint.direct(io.channel, timeout: 1.0)
            let details = readDetails(endpoint)
            log.info("Direct HID++ device \(key, privacy: .public): \(Self.summary(details), privacy: .public)")
            onDirectResult?(key, details)
            if let details, Self.wantsSession(details) {
                directChannels[key] = io
                let session = LogitechSession(id: key, endpoint: endpoint, name: details.name)
                io.channel.notificationHandler = { [weak session] report in session?.router.handle(report) }
                startSession(session, features: details.features)
                io.capture?.write(name: details.name ?? key, to: supportDirectory)
            } else {
                io.close()
            }
        }
    }

    func detachDirect(key: String) {
        queue.async { [self] in
            endSession(key)
            directChannels.removeValue(forKey: key)?.close()
        }
    }

    // MARK: Receivers

    /// Opens the receiver's HID++ channel, keeps it open for connection notifications, and reads every slot.
    func attachReceiver(key: String, service: io_service_t, family: LogitechReceiverFamily) {
        IOObjectRetain(service)
        queue.async { [self] in
            defer { IOObjectRelease(service) }
            if receiverChannels[key] != nil { return }
            onReceiverResult?(key, ReceiverInfo(family: family, status: .identifying))
            guard family.isQueryable, let io = IOHIDChannel.open(service: service, label: "receiver") else {
                onReceiverResult?(key, ReceiverInfo(family: family, status: .unavailable("The receiver didn't open for HID++.")))
                return
            }
            receiverChannels[key] = (io, family)
            let routes = slotRoutes
            io.channel.notificationHandler = { [weak self] report in
                // A device's own notifications (buttons, battery) go to its session first.
                if let router = routes.router(receiver: key, slot: report.deviceIndex), router.handle(report) { return }
                guard let event = ReceiverConnectionEvent(report) else { return }
                self?.scheduleRefresh(key: key, reason: "slot \(event.slot) \(event.connected ? "connected" : "disconnected")")
            }
            let receiver = HIDPPEndpoint.receiver(io.channel)
            do {
                try receiver.enableConnectionNotifications()
            } catch {
                log.notice("Receiver \(key, privacy: .public): notifications not enabled (\(String(describing: error), privacy: .public))")
            }
            readReceiver(key: key)
        }
    }

    func detachReceiver(key: String) {
        queue.async { [self] in
            pendingSlotRefresh.removeValue(forKey: key)?.cancel()
            for slot in HIDPP.receiverSlots { endSession(Self.slotID(key, slot)) }
            receiverChannels.removeValue(forKey: key)?.channel.close()
        }
    }

    /// Re-reads every receiver (after wake: receivers can forget notification flags).
    func refreshAllReceivers() {
        queue.async { [self] in
            for (key, entry) in receiverChannels {
                try? HIDPPEndpoint.receiver(entry.channel.channel).enableConnectionNotifications()
                readReceiver(key: key)
            }
        }
    }

    /// Connection notifications often arrive in bursts, so wait a moment and read once.
    private func scheduleRefresh(key: String, reason: String) {
        queue.async { [self] in
            pendingSlotRefresh[key]?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.log.info("Receiver \(key, privacy: .public): \(reason, privacy: .public)")
                self?.readReceiver(key: key)
            }
            pendingSlotRefresh[key] = work
            queue.asyncAfter(deadline: .now() + 0.4, execute: work)
        }
    }

    static func slotID(_ receiverKey: String, _ slot: UInt8) -> String { "\(receiverKey)-slot\(slot)" }

    /// Must run on `queue`.
    private func readReceiver(key: String) {
        guard let (io, family) = receiverChannels[key] else { return }
        let receiver = HIDPPEndpoint.receiver(io.channel)
        var slots: [ReceiverSlotInfo] = []
        for slotNumber in HIDPP.receiverSlots {
            let id = Self.slotID(key, slotNumber)
            var slot = ReceiverSlotInfo(slot: slotNumber)
            if family.supportsPairingRegisters {
                // Pairing registers say who is paired, even if switched off.
                guard let pairing = try? receiver.pairing(slot: slotNumber) else { endSession(id); continue }
                slot.wirelessPID = pairing.wirelessPID
                slot.kind = pairing.kind
                slot.pairedName = try? receiver.pairedName(slot: slotNumber)
            }
            // Asking the device itself tells us whether it's online, plus its name and features.
            let endpoint = HIDPPEndpoint.slot(slotNumber, on: io.channel, timeout: 0.5)
            if let details = readDetails(endpoint) {
                slot.online = true
                slot.hidpp = details
                if (slot.kind.isPointing || slot.kind == .unknown), Self.wantsSession(details), sessions[id] == nil {
                    // Reconnects of a live session come through its wireless-status event instead.
                    let session = LogitechSession(id: id, endpoint: endpoint, name: details.name)
                    slotRoutes.set(session.router, receiver: key, slot: slotNumber)
                    startSession(session, features: details.features)
                    io.capture?.write(name: "\(details.name ?? id) receiver", to: supportDirectory)
                }
            } else {
                endSession(id)
                if !family.supportsPairingRegisters { continue }   // Bolt: nothing usable in this slot.
            }
            slots.append(slot)
        }
        log.info("Receiver \(key, privacy: .public): \(slots.count) paired, \(slots.filter(\.online).count) online")
        for slot in slots {
            let wpid = slot.wirelessPID.map { String(format: "0x%04X", $0) } ?? "-"
            log.info("  slot \(slot.slot): wpid \(wpid, privacy: .public), kind \(String(describing: slot.kind), privacy: .public), paired name \(slot.pairedName ?? "-", privacy: .public), \(Self.summary(slot.hidpp), privacy: .public)")
        }
        onReceiverResult?(key, ReceiverInfo(family: family, status: .ready, slots: slots))
    }

    // MARK: Sessions

    static func wantsSession(_ details: HIDPPDetails) -> Bool {
        let interesting: [HIDPPFeature] = [.reprogControlsV4, .smartShift, .smartShiftEnhanced, .thumbWheel, .adjustableDPI,
                                           .reportRate, .unifiedBattery, .batteryStatus]
        return interesting.contains { details.has($0) }
    }

    /// Must run on `queue`.
    /// The sender ID each device's events carry (DeviceMonitor knows them). Per-mouse profiles then reach that
    /// mouse's Logitech buttons too.
    func setSenders(_ byKey: [String: UInt64]) {
        queue.async { [self] in
            senders = byKey
            for session in sessions.values { applySender(to: session) }
        }
    }

    /// Must run on `queue`.
    private func applySender(to session: LogitechSession) {
        let sender = senders[Self.groupingKey(forSessionID: session.id)] ?? 0
        session.router.configure { $0.senderID = sender }
    }

    /// Direct sessions use the device's grouping key as their ID; receiver slots add "-slotN" to the receiver's.
    static func groupingKey(forSessionID id: String) -> String {
        guard let range = id.range(of: "-slot", options: .backwards),
              !id[range.upperBound...].isEmpty, id[range.upperBound...].allSatisfy(\.isNumber) else { return id }
        return String(id[..<range.lowerBound])
    }

    private func startSession(_ session: LogitechSession, features: [UInt16]) {
        sessions[session.id] = session
        applySender(to: session)
        session.router.onBattery = { [weak self, weak session] reading in
            self?.queue.async {
                guard let self, let session, self.sessions[session.id] === session else { return }
                session.setBattery(reading)
                self.publish(session)
            }
        }
        session.router.onReconnect = { [weak self, weak session] in
            self?.queue.asyncAfter(deadline: .now() + 0.3) {
                guard let self, let session, self.sessions[session.id] === session else { return }
                self.log.info("\(session.id, privacy: .public): reconnected, applying settings again")
                session.forgetDiverts()
                session.readBattery()
                session.apply(self.desired[session.id] ?? self.standAsideDefault, journal: self.journal, backups: self.backups)
                self.putBack(session)
                self.publish(session)
            }
        }
        session.router.onWheelModeChanged = { [weak self, weak session] in
            self?.queue.async {
                guard let self, let session, self.sessions[session.id] === session else { return }
                let before = session.state.wheel
                session.readWheel()
                if session.state.wheel != before { self.publish(session) }
            }
        }
        session.router.onActivity = { [weak self, weak session] in
            guard let id = session?.id else { return }
            self?.queue.async { self?.lastActiveID = id }
        }
        session.attach(features: features, journal: journal, backups: backups,
                       standAside: (desired[session.id] ?? standAsideDefault).standAside)
        session.apply(desired[session.id] ?? standAsideDefault, journal: journal, backups: backups)
        putBack(session)
        publish(session)
    }

    /// What a mouse gets before the app has said anything about it.
    private var standAsideDefault: LogitechDesired { standAsideAll ? .handsOff : LogitechDesired() }
    private var standAsideAll = false

    /// Logi Options+ started or stopped: stand aside for every mouse, including ones that connect later.
    func setStandAside(_ on: Bool) {
        queue.async { [self] in standAsideAll = on }
    }

    /// Must run on `queue`.
    private func endSession(_ id: String) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        session.router.releaseAll()
        slotRoutes.remove(router: session.router)
        onLogitechState?(id, nil)
    }

    private func publish(_ session: LogitechSession) {
        onLogitechState?(session.id, session.state)
    }

    /// What every mouse should look like now. Applies right away; mice that connect later get it on connect.
    func setDesired(_ all: [String: LogitechDesired]) {
        queue.async { [self] in
            // The wheel was set again since: that wins over old values that are still waiting.
            for id in oldWheels.keys where !Self.sameWheel(desired[id]?.settings, all[id]?.settings) { oldWheels[id] = nil }
            for id in oldSensors.keys where desired[id]?.settings.dpi != all[id]?.settings.dpi || desired[id]?.settings.reportRateMs != all[id]?.settings.reportRateMs { oldSensors[id] = nil }
            desired = all
            for (id, session) in sessions {
                session.apply(all[id] ?? standAsideDefault, journal: journal, backups: backups)
                publish(session)
            }
        }
    }

    private static func sameWheel(_ a: LogitechSettings?, _ b: LogitechSettings?) -> Bool {
        a?.wheelMode == b?.wheelMode && a?.smartShiftThreshold == b?.smartShiftThreshold && a?.smartShiftTorque == b?.smartShiftTorque
    }

    /// Undo: the wheel as it was before the last change. Waits if the mouse is away.
    func restoreWheel(id: String, _ wheel: LogitechDeviceState.Wheel) {
        queue.async { [self] in
            guard let session = sessions[id] else { oldWheels[id] = wheel; return }
            // Asleep: it gets them when it wakes up and connects again.
            oldWheels[id] = session.writeWheel(wheel) ? nil : wheel
            publish(session)
        }
    }

    /// Undo: the sensor as it was before the last change. Waits if the mouse is away.
    func restoreSensor(id: String, _ sensor: LogitechDeviceState.Sensor) {
        queue.async { [self] in
            guard let session = sessions[id] else { oldSensors[id] = sensor; return }
            oldSensors[id] = session.writeSensor(sensor) ? nil : sensor
            publish(session)
        }
    }

    /// Old values that waited for the mouse to come back.
    private func putBack(_ session: LogitechSession) {
        if let old = oldWheels.removeValue(forKey: session.id) { session.writeWheel(old) }
        if let old = oldSensors.removeValue(forKey: session.id) { session.writeSensor(old) }
    }

    /// The mouse's own button changes its wheel without telling Glyo, so a page that shows it asks first.
    func refreshWheel(id: String) {
        queue.async { [self] in
            guard let session = sessions[id], session.hasWheel else { return }
            session.readWheel()
            publish(session)
        }
    }

    func restoreDefaults(id: String) {
        queue.async { [self] in
            guard let session = sessions[id] else { return }
            desired[id]?.settings = .init()
            session.restoreDefaults(backups: backups)
            publish(session)
        }
    }

    /// A Logitech action from a button: goes to the mouse that sent the last diverted input, or the first that can do it.
    func perform(_ action: LogitechActionKind) {
        queue.async { [self] in
            let candidates = sessions.values.sorted { ($0.id == lastActiveID ? 0 : 1, $0.id) < ($1.id == lastActiveID ? 0 : 1, $1.id) }
            switch action {
            case .toggleWheelMode:
                guard let session = candidates.first(where: \.hasWheel) else { return }
                session.toggleWheelMode(backups: backups)
                publish(session)
            case .nextDPI:
                guard let session = candidates.first(where: \.hasDPI) else { return }
                session.nextDPI(backups: backups)
                publish(session)
            }
        }
    }

    /// Quit and emergency off: give every control back to the mice, waiting at most `timeout`.
    func releaseAllAndWait(timeout: TimeInterval) {
        let done = DispatchSemaphore(value: 0)
        queue.async { [self] in
            for (id, session) in sessions {
                let d = desired[id] ?? standAsideDefault
                session.apply(d.standAside ? d : d.releasingInput, journal: journal, backups: backups)
            }
            done.signal()
        }
        _ = done.wait(timeout: .now() + timeout)
    }

    // MARK: Shared

    /// One log line describing what a device said (names and feature IDs only, never input).
    static func summary(_ details: HIDPPDetails?) -> String {
        guard let details else { return "no HID++ answer" }
        let features = details.features.map { String(format: "%04X", $0) }.joined(separator: " ")
        return "\"\(details.name ?? "?")\" HID++ \(details.protocolVersion ?? "?"), features [\(features)]"
    }

    /// Name, version and features. Returns nil if the device doesn't answer (off, asleep, or not HID++ 2.0).
    private func readDetails(_ endpoint: HIDPPEndpoint) -> HIDPPDetails? {
        guard let version = try? endpoint.protocolVersion(), version.major >= 2 else { return nil }
        var details = HIDPPDetails(protocolVersion: "\(version.major).\(version.minor)")
        details.name = try? endpoint.deviceName()
        details.features = (try? endpoint.features().map(\.id)) ?? []
        if details.features.isEmpty {
            // The mouse can be busy answering another app (Logi Options+); ask once more after a moment.
            Thread.sleep(forTimeInterval: 0.5)
            details.features = (try? endpoint.features().map(\.id)) ?? []
            if details.features.isEmpty { log.notice("HID++ feature list unavailable after a retry") }
        }
        return details
    }
}

/// Which Logitech action to perform (mirrors GlyoModel's `LogitechAction` without the dependency on Codable).
public enum LogitechActionKind: Sendable {
    case toggleWheelMode, nextDPI
}

/// Receiver slot → session router, read on the receiver's input queue.
private final class SlotRoutes: @unchecked Sendable {
    private let lock = NSLock()
    private var routes: [String: SessionInputRouter] = [:]

    func set(_ router: SessionInputRouter, receiver: String, slot: UInt8) {
        lock.withLock { routes["\(receiver)#\(slot)"] = router }
    }

    func router(receiver: String, slot: UInt8) -> SessionInputRouter? {
        lock.withLock { routes["\(receiver)#\(slot)"] }
    }

    func remove(router: SessionInputRouter) {
        lock.withLock { routes = routes.filter { $0.value !== router } }
    }
}
