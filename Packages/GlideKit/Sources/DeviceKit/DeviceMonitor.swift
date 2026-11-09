import AppKit
import DeviceDatabase
import Foundation
import HIDPP
import IOKit.hid
import Observation
import os

/// Finds every pointing device, identifies it (tiers 1 to 3), and keeps the list current through
/// hot-plug, sleep and wake (PRD F1).
///
/// Discovery runs on its own queue, and HID++ runs on the prober's queue. This type lives on the
/// main thread and only receives finished facts.
@MainActor
@Observable
public final class DeviceMonitor {
    public private(set) var devices: [PointingDevice] = []
    /// Called after the device list changes (the app rebuilds the RT snapshot then).
    @ObservationIgnored public var onChange: (() -> Void)?

    @ObservationIgnored private let database: DeviceDatabase
    @ObservationIgnored private let discovery = HIDDiscovery()
    @ObservationIgnored private let prober = LogitechProber()
    @ObservationIgnored private var records: [UInt64: HIDDeviceRecord] = [:]
    @ObservationIgnored private var directHIDPP: [String: HIDPPDetails] = [:]
    @ObservationIgnored private var directProbing: Set<String> = []
    @ObservationIgnored private var receivers: [String: ReceiverInfo] = [:]
    /// Retained IOKit services for Logitech records, needed to open HID++ channels later.
    @ObservationIgnored private var services: [UInt64: io_service_t] = [:]
    @ObservationIgnored private var attachedReceivers: Set<String> = []
    /// Direct devices already asked once (answered or not), so they aren't asked again on every change.
    @ObservationIgnored private var directProbed: Set<String> = []
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glide", category: "devices")

    public init(database: DeviceDatabase) {
        self.database = database
    }

    /// Mice you can configure, without Apple devices.
    public var configurableDevices: [PointingDevice] { devices.filter { !$0.isUntouched } }

    public func start() {
        prober.onDirectResult = { [weak self] key, details in
            Task { @MainActor in self?.directResult(key: key, details: details) }
        }
        prober.onReceiverResult = { [weak self] key, info in
            Task { @MainActor in self?.receiverResult(key: key, info: info) }
        }
        discovery.onAdded = { [weak self] record, service in
            IOObjectRetain(service)
            Task { @MainActor in
                defer { IOObjectRelease(service) }
                self?.added(record, service: service)
            }
        }
        discovery.onRemoved = { [weak self] registryID in
            Task { @MainActor in self?.removed(registryID) }
        }
        discovery.start()

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.didWake() }
        }
    }

    // MARK: Events

    private func added(_ record: HIDDeviceRecord, service: io_service_t) {
        records[record.registryID] = record
        if record.vendorID == HIDPP.logitechVendorID, services[record.registryID] == nil {
            IOObjectRetain(service)
            services[record.registryID] = service
        }
        linkLogitechDevices()
        rebuild()
        if !record.isHIDPPVendorChannel {
            log.info("Added \(record.product ?? "device", privacy: .public) (\(record.transport ?? "?", privacy: .public))")
        }
    }

    /// Starts HID++ work for any Logitech device that doesn't have it yet. It's idempotent and runs after
    /// every change, because IOKit can report a receiver's HID++ interface before or after its mouse interface.
    private func linkLogitechDevices() {
        let logitech = records.values.filter { $0.vendorID == HIDPP.logitechVendorID }
        for pointing in logitech where !pointing.isHIDPPVendorChannel {
            let key = DeviceAssembler.groupingKey(pointing)
            let channel = logitech.first { $0.isHIDPPVendorChannel && $0.locationID != nil && $0.locationID == pointing.locationID }
            if let family = LogitechReceiverFamily.family(forProductID: pointing.productID) {
                guard !attachedReceivers.contains(key) else { continue }
                if let channel, let service = services[channel.registryID] {
                    attachedReceivers.insert(key)
                    prober.attachReceiver(key: key, service: service, family: family)
                } else if !family.isQueryable {
                    attachedReceivers.insert(key)
                    receivers[key] = ReceiverInfo(family: family, status: .unavailable("Glide can't query this older receiver yet."))
                }
                continue
            }
            guard directHIDPP[key] == nil, !directProbing.contains(key), !directProbed.contains(key) else { continue }
            // Wired Logitech mice talk HID++ on a separate vendor interface, and Bluetooth mice on their own interface.
            let target = channel ?? (pointing.maxOutputReportSize >= HIDPP.shortReportLength ? pointing : nil)
            guard let target, let service = services[target.registryID] else { continue }
            directProbing.insert(key)
            prober.probeDirect(key: key, service: service)
        }
    }

    private func removed(_ registryID: UInt64) {
        guard let record = records.removeValue(forKey: registryID) else { return }
        if let service = services.removeValue(forKey: registryID) { IOObjectRelease(service) }
        let key = DeviceAssembler.groupingKey(record)
        if record.isHIDPPVendorChannel {
            // The receiver's HID++ interface went away: forget what it told us.
            for pointing in records.values where pointing.locationID == record.locationID && !pointing.isHIDPPVendorChannel {
                let pointingKey = DeviceAssembler.groupingKey(pointing)
                prober.detachReceiver(key: pointingKey)
                receivers.removeValue(forKey: pointingKey)
                attachedReceivers.remove(pointingKey)
            }
        } else if !records.values.contains(where: { DeviceAssembler.groupingKey($0) == key }) {
            directHIDPP.removeValue(forKey: key)
            directProbing.remove(key)
            directProbed.remove(key)
            prober.detachReceiver(key: key)
            receivers.removeValue(forKey: key)
            attachedReceivers.remove(key)
            log.info("Removed \(record.product ?? "device", privacy: .public)")
        }
        rebuild()
    }

    private func directResult(key: String, details: HIDPPDetails?) {
        directProbing.remove(key)
        directProbed.insert(key)
        if let details { directHIDPP[key] = details }
        rebuild()
    }

    private func receiverResult(key: String, info: ReceiverInfo) {
        receivers[key] = info
        rebuild()
    }

    private func didWake() {
        log.info("Wake: re-reading Logitech devices")
        // Give Bluetooth and receivers a moment to reconnect.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.prober.refreshAllReceivers()
                // Direct devices may have changed (for example the MX Master switched Easy-Switch channel).
                self.directHIDPP.removeAll()
                self.directProbed.removeAll()
                self.linkLogitechDevices()
                self.rebuild()
            }
        }
    }

    // MARK: Helpers

    private func rebuild() {
        let next = DeviceAssembler.assemble(
            records: Array(records.values), directHIDPP: directHIDPP, directProbing: directProbing,
            receivers: receivers, database: database
        )
        if next != devices {
            devices = next
            onChange?()
        }
    }
}

/// IOHIDManager wrapper: matches pointing devices and Logitech HID++ vendor channels on its own queue.
final class HIDDiscovery: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.foreignerfromjupiter.Glide.hid-discovery", qos: .utility)
    private var manager: IOHIDManager?
    var onAdded: (@Sendable (HIDDeviceRecord, io_service_t) -> Void)?
    var onRemoved: (@Sendable (UInt64) -> Void)?

    static var matching: [[String: Any]] { [
        [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse],
        [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Pointer],
        [kIOHIDVendorIDKey: Int(HIDPP.logitechVendorID), kIOHIDPrimaryUsagePageKey: 0xFF00, kIOHIDPrimaryUsageKey: 0x01],
    ] }

    func start() {
        queue.async { [self] in
            let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
            IOHIDManagerSetDeviceMatchingMultiple(manager, Self.matching as CFArray)
            let context = Unmanaged.passUnretained(self).toOpaque()
            IOHIDManagerRegisterDeviceMatchingCallback(manager, HIDDiscoveryCallbacks.matched, context)
            IOHIDManagerRegisterDeviceRemovalCallback(manager, HIDDiscoveryCallbacks.removed, context)
            IOHIDManagerSetDispatchQueue(manager, queue)
            IOHIDManagerActivate(manager)
            self.manager = manager
        }
    }

    /// Reports every currently matched device again (used after wake).
    func rescan() {
        queue.async { [self] in
            guard let manager, let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return }
            for device in devices { handleMatched(device) }
        }
    }

    fileprivate func handleMatched(_ device: IOHIDDevice) {
        let service = IOHIDDeviceGetService(device)
        guard service != IO_OBJECT_NULL, let record = Self.record(for: device, service: service) else { return }
        onAdded?(record, service)
    }

    fileprivate func handleRemoved(_ device: IOHIDDevice) {
        var id: UInt64 = 0
        let service = IOHIDDeviceGetService(device)
        guard service != IO_OBJECT_NULL, IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS else { return }
        onRemoved?(id)
    }

    static func record(for device: IOHIDDevice, service: io_service_t) -> HIDDeviceRecord? {
        var registryID: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(service, &registryID) == KERN_SUCCESS else { return nil }
        func int(_ key: String) -> Int? { IOHIDDeviceGetProperty(device, key as CFString) as? Int }
        func string(_ key: String) -> String? {
            (IOHIDDeviceGetProperty(device, key as CFString) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        }
        return HIDDeviceRecord(
            registryID: registryID,
            vendorID: UInt16(truncatingIfNeeded: int(kIOHIDVendorIDKey) ?? 0),
            productID: UInt16(truncatingIfNeeded: int(kIOHIDProductIDKey) ?? 0),
            product: string(kIOHIDProductKey),
            manufacturer: string(kIOHIDManufacturerKey),
            transport: string(kIOHIDTransportKey),
            serial: string(kIOHIDSerialNumberKey),
            locationID: int(kIOHIDLocationIDKey).map { UInt32(truncatingIfNeeded: $0) },
            primaryUsagePage: UInt32(truncatingIfNeeded: int(kIOHIDPrimaryUsagePageKey) ?? 0),
            primaryUsage: UInt32(truncatingIfNeeded: int(kIOHIDPrimaryUsageKey) ?? 0),
            maxOutputReportSize: int(kIOHIDMaxOutputReportSizeKey) ?? 0,
            vendorIDSource: int(kIOHIDVendorIDSourceKey),
            batteryPercent: int("BatteryPercent"),
            builtIn: (IOHIDDeviceGetProperty(device, kIOHIDBuiltInKey as CFString) as? Bool) ?? false,
            senderIDs: registryIDs(atAndBelow: service)
        )
    }

    /// The service's own registry ID plus every descendant's. The HID event service that stamps its ID on
    /// scroll events sits below the IOHIDDevice.
    static func registryIDs(atAndBelow service: io_service_t) -> [UInt64] {
        var ids: [UInt64] = []
        var id: UInt64 = 0
        if IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS { ids.append(id) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(service, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else {
            return ids
        }
        defer { IOObjectRelease(iterator) }
        var child = IOIteratorNext(iterator)
        while child != IO_OBJECT_NULL {
            if IORegistryEntryGetRegistryEntryID(child, &id) == KERN_SUCCESS { ids.append(id) }
            IOObjectRelease(child)
            child = IOIteratorNext(iterator)
        }
        return ids
    }
}

/// Outside any actor on purpose (see TapSession.callback).
enum HIDDiscoveryCallbacks {
    static let matched: IOHIDDeviceCallback = { context, _, _, device in
        guard let context else { return }
        Unmanaged<HIDDiscovery>.fromOpaque(context).takeUnretainedValue().handleMatched(device)
    }

    static let removed: IOHIDDeviceCallback = { context, _, _, device in
        guard let context else { return }
        Unmanaged<HIDDiscovery>.fromOpaque(context).takeUnretainedValue().handleRemoved(device)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
