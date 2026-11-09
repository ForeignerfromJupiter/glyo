import Foundation
import HIDPP
import IOKit
import os

/// Runs every HID++ conversation for DeviceKit on one serial background queue. It never touches
/// the main thread or the RT thread. Results are reported through callbacks, which the monitor
/// hops onto the main thread.
final class LogitechProber: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.foreignerfromjupiter.Glide.hidpp-probe", qos: .utility)
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glide", category: "hidpp")
    /// Open receiver channels, kept open for connection notifications. Only touched on `queue`.
    private var receiverChannels: [String: (channel: IOHIDChannel, family: LogitechReceiverFamily)] = [:]
    private var pendingSlotRefresh: [String: DispatchWorkItem] = [:]

    var onDirectResult: (@Sendable (_ key: String, _ details: HIDPPDetails?) -> Void)?
    var onReceiverResult: (@Sendable (_ key: String, _ info: ReceiverInfo) -> Void)?

    // MARK: Direct devices (Bluetooth, wired)

    /// Asks a direct Logitech device for its name, protocol version and feature list, then closes the channel.
    func probeDirect(key: String, service: io_service_t) {
        IOObjectRetain(service)
        queue.async { [self] in
            defer { IOObjectRelease(service) }
            guard let io = IOHIDChannel.open(service: service, label: "direct") else {
                log.notice("HID++ channel unavailable for \(key, privacy: .public)")
                onDirectResult?(key, nil)
                return
            }
            defer { io.close() }
            let endpoint = HIDPPEndpoint.direct(io.channel, timeout: 1.0)
            let details = readDetails(endpoint)
            log.info("Direct HID++ device \(key, privacy: .public): \(Self.summary(details), privacy: .public)")
            onDirectResult?(key, details)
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
            io.channel.notificationHandler = { [weak self] report in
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

    /// Must run on `queue`.
    private func readReceiver(key: String) {
        guard let (io, family) = receiverChannels[key] else { return }
        let receiver = HIDPPEndpoint.receiver(io.channel)
        var slots: [ReceiverSlotInfo] = []
        for slotNumber in HIDPP.receiverSlots {
            var slot = ReceiverSlotInfo(slot: slotNumber)
            if family.supportsPairingRegisters {
                // Pairing registers say who is paired, even if switched off.
                guard let pairing = try? receiver.pairing(slot: slotNumber) else { continue }
                slot.wirelessPID = pairing.wirelessPID
                slot.kind = pairing.kind
                slot.pairedName = try? receiver.pairedName(slot: slotNumber)
            }
            // Asking the device itself tells us whether it's online, plus its name and features.
            let endpoint = HIDPPEndpoint.slot(slotNumber, on: io.channel, timeout: 0.5)
            if let details = readDetails(endpoint) {
                slot.online = true
                slot.hidpp = details
            } else if !family.supportsPairingRegisters {
                continue   // Bolt: no pairing registers, and no answer means nothing usable in this slot.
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
        return details
    }
}
