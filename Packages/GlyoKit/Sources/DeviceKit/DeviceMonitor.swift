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
    /// Logitech hardware state by device ID (M4). Kept apart from `devices`, so a battery update
    /// doesn't rebuild the RT snapshot.
    public private(set) var logitech: [String: LogitechDeviceState] = [:]
    /// Called after the device list changes (the app rebuilds the RT snapshot then).
    @ObservationIgnored public var onChange: (() -> Void)?
    /// Called when a Logitech mouse's hardware state changes: device ID, old state, new state.
    @ObservationIgnored public var onLogitechChange: ((String, LogitechDeviceState?, LogitechDeviceState?) -> Void)?

    @ObservationIgnored public private(set) var database: DeviceDatabase
    @ObservationIgnored private let discovery = HIDDiscovery()
    @ObservationIgnored private let prober: LogitechProber
    @ObservationIgnored private var records: [UInt64: HIDDeviceRecord] = [:]
    @ObservationIgnored private var directHIDPP: [String: HIDPPDetails] = [:]
    @ObservationIgnored private var directProbing: Set<String> = []
    @ObservationIgnored private var receivers: [String: ReceiverInfo] = [:]
    /// Retained IOKit services for Logitech records, needed to open HID++ channels later.
    @ObservationIgnored private var services: [UInt64: io_service_t] = [:]
    @ObservationIgnored private var attachedReceivers: Set<String> = []
    /// Direct devices already asked once (answered or not), so they aren't asked again on every change.
    @ObservationIgnored private var directProbed: Set<String> = []
    @ObservationIgnored private var sentSenders: [String: UInt64] = [:]
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "devices")

    /// - Parameter supportDirectory: where the crash-safe divert note and device backups live.
    public init(database: DeviceDatabase, supportDirectory: URL) {
        self.database = database
        prober = LogitechProber(supportDirectory: supportDirectory)
    }

    /// Setup saved or removed a device file: identify every mouse again with the new list (M5).
    public func reload(database: DeviceDatabase) {
        self.database = database
        rebuild()
    }

    // MARK: Logitech (M4)

    /// What each Logitech mouse should look like. Applied on the HID++ queue, and again whenever a mouse connects.
    public func setLogitechDesired(_ desired: [String: LogitechDesired]) {
        prober.setDesired(desired)
    }

    /// Logi Options+ is running: Glyo writes nothing to any Logitech mouse until it stops.
    public func setLogitechStandAside(_ on: Bool) {
        prober.setStandAside(on)
    }

    /// - Parameter onLeft: the mouse didn't take all of it. What's left stays saved, so it can be tried again.
    public func restoreLogitechDefaults(deviceID: String, onLeft: @escaping @MainActor () -> Void = {}) {
        prober.restoreDefaults(id: deviceID) { worked in
            if !worked { Task { @MainActor in onLeft() } }
        }
    }

    /// Undo of a change to the wheel itself. Call after the settings were put back.
    public func restoreWheel(deviceID: String, _ wheel: LogitechDeviceState.Wheel) {
        prober.restoreWheel(id: deviceID, wheel)
    }

    /// Undo of a change to the sensor. Call after the settings were put back.
    public func restoreSensor(deviceID: String, _ sensor: LogitechDeviceState.Sensor) {
        prober.restoreSensor(id: deviceID, sensor)
    }

    /// Asks the mouse how its wheel is set right now. The answer arrives in `logitech`.
    public func refreshWheel(deviceID: String) {
        prober.refreshWheel(id: deviceID)
    }

    public func performLogitech(_ action: LogitechActionKind) {
        prober.perform(action)
    }

    /// Quit: hand every diverted control back to the mice before Glyo exits (bounded wait).
    /// Device IDs a previous run left with controls taken over (they're released when each mouse connects).
    public var leftoverDiverts: [String] { prober.leftoverDiverts }

    public func releaseLogitechInputAndWait() {
        prober.releaseAllAndWait(timeout: 1.5)
    }

    /// Mice you can configure, without Apple devices.
    public var configurableDevices: [PointingDevice] { devices.filter { !$0.isUntouched } }

    #if DEBUG
    /// The stand-in mouse of a recording takes on the sensor speed that's chosen, like a real one.
    public func setDemoDPI(_ dpi: Int?) {
        if let dpi { logitech["demo"]?.dpi?.current = dpi }
    }

    /// For trying the menu (`-GlyoMenu`): stand-ins instead of the mice connected to this Mac. Nothing is opened.
    public func setDemoDevices(_ list: [(PointingDevice, LogitechDeviceState?)]) {
        devices = list.map(\.0)
        logitech = Dictionary(uniqueKeysWithValues: list.compactMap { d in d.1.map { (d.0.id, $0) } })
        onChange?()
    }

    public static func demoDevice(id: String, name: String, connection: ConnectionKind, identification: PointingDevice.Identification,
                                  battery: Int?, online: Bool, senderIDs: [UInt64]) -> PointingDevice {
        PointingDevice(id: id, name: name, connection: connection, identification: identification, batteryPercent: battery,
                       isOnline: online, vendorID: 1, productID: 1, senderIDs: senderIDs)
    }

    /// For trying the new window: a stand-in with everything its device file says it has. Its vendor isn't a real one, so
    /// nothing is ever sent to a mouse for it.
    public static func demoMouse(id: String, name: String, entry: DeviceEntry?, features: [HIDPPFeature], sender: UInt64) -> PointingDevice {
        PointingDevice(id: id, name: name, connection: .bluetooth,
                       identification: entry.map { .known(entryID: $0.id, reason: .productID) } ?? .needsSetup, isOnline: true, vendorID: 1, productID: 1,
                       hidpp: features.isEmpty ? nil : HIDPPDetails(name: name, protocolVersion: "4.5", features: features.map(\.rawValue)),
                       entry: entry, senderIDs: [sender])
    }

    /// For screen recordings only (`-GlyoDemoRing`): a stand-in MX Master 3S from its real device file, instead of the
    /// mice connected to this Mac. Nothing is opened or written.
    public func startWithDemoMouse() {
        let entry = database.entries.first { $0.id == "logitech-mx-master-3s" }
        let features: [HIDPPFeature] = [.unifiedBattery, .reprogControlsV4, .smartShiftEnhanced, .hiResWheel, .thumbWheel, .adjustableDPI]
        var state = LogitechDeviceState()
        state.battery = .init(percent: 80, level: nil, charging: false)
        state.wheel = .init(freeSpinning: false, autoDisengage: 16, autoDisengageDefault: 16)
        state.hiRes = .init(enabled: false, multiplier: 15)
        state.dpi = .init(current: 1000, defaultValue: 1000, choices: Array(stride(from: 200, through: 8000, by: 50)))
        state.thumbWheelTouch = true
        state.controls = [0x52, 0x53, 0x56, 0xC3, 0xC4].map { .init(cid: $0, divertable: true, rawXY: true, diverted: false) }
        devices = [PointingDevice(id: "demo", name: "MX Master 3S", brand: "Logitech", connection: .bluetooth,
                                  identification: .known(entryID: "logitech-mx-master-3s", reason: .productID), batteryPercent: 80,
                                  isOnline: true, vendorID: HIDPP.logitechVendorID, productID: 0xB034,
                                  hidpp: HIDPPDetails(name: "MX Master 3S", protocolVersion: "4.5", features: features.map(\.rawValue)),
                                  entry: entry)]
        logitech = ["demo": state]
        onChange?()
    }
    #endif

    public func start() {
        prober.onDirectResult = { [weak self] key, details in
            Task { @MainActor in self?.directResult(key: key, details: details) }
        }
        prober.onReceiverResult = { [weak self] key, info in
            Task { @MainActor in self?.receiverResult(key: key, info: info) }
        }
        prober.onLogitechState = { [weak self] id, state in
            Task { @MainActor in
                guard let self else { return }
                let old = self.logitech[id]
                guard old != state else { return }
                self.logitech[id] = state
                self.onLogitechChange?(id, old, state)
            }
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

    /// Asks macOS again for the batteries it knows (an external trackpad, other Bluetooth mice). Logitech mice report
    /// changes themselves. Answers off the main thread; `onChange` runs if something changed.
    public func refreshBatteries() {
        discovery.readBatteries { [weak self] percents in
            Task { @MainActor in
                guard let self else { return }
                var changed = false
                for (id, percent) in percents where self.records[id] != nil && self.records[id]?.batteryPercent != percent {
                    self.records[id]?.batteryPercent = percent
                    changed = true
                }
                if changed { self.rebuild() }
            }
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
        if !record.isHIDPPVendorChannel, !DeviceAssembler.isPrimarilyKeyboard(record) {
            log.info("Added \(record.product ?? "device", privacy: .public) (\(record.transport ?? "?", privacy: .public))")
        }
    }

    /// Starts HID++ work for any Logitech device that doesn't have it yet. It's idempotent and runs after
    /// every change, because IOKit can report a receiver's HID++ interface before or after its mouse interface.
    private func linkLogitechDevices() {
        let logitech = records.values.filter { $0.vendorID == HIDPP.logitechVendorID }
        for pointing in logitech where !pointing.isHIDPPVendorChannel && !DeviceAssembler.isPrimarilyKeyboard(pointing) {
            let key = DeviceAssembler.groupingKey(pointing)
            let channel = logitech.first { $0.isHIDPPVendorChannel && $0.locationID != nil && $0.locationID == pointing.locationID }
            if let family = LogitechReceiverFamily.family(forProductID: pointing.productID) {
                guard !attachedReceivers.contains(key) else { continue }
                if let channel, let service = services[channel.registryID] {
                    attachedReceivers.insert(key)
                    prober.attachReceiver(key: key, service: service, family: family)
                } else if !family.isQueryable {
                    attachedReceivers.insert(key)
                    receivers[key] = ReceiverInfo(family: family, status: .unavailable("Glyo can't query this older receiver yet."))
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
            prober.detachDirect(key: key)
            prober.detachReceiver(key: key)
            receivers.removeValue(forKey: key)
            attachedReceivers.remove(key)
            log.info("Removed \(record.product ?? "device", privacy: .public)")
        }
        rebuild()
    }

    private func directResult(key: String, details: HIDPPDetails?) {
        directProbing.remove(key)
        // A late answer for a mouse that has left: don't mark it done, or it would be skipped when it returns.
        guard records.values.contains(where: { DeviceAssembler.groupingKey($0) == key }) else { return }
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
        // Tell Logitech sessions which sender ID their mouse's events carry (virtual buttons need it for
        // per-mouse profiles). Receivers group all their mice under one key, like their scroll events.
        var byKey: [String: UInt64] = [:]
        for record in records.values.sorted(by: { $0.registryID < $1.registryID })
        where !record.isHIDPPVendorChannel && !DeviceAssembler.isPrimarilyKeyboard(record) {
            let key = DeviceAssembler.groupingKey(record)
            if byKey[key] == nil, let first = record.senderIDs.first { byKey[key] = first }
        }
        if byKey != sentSenders {
            sentSenders = byKey
            prober.setSenders(byKey)
        }
    }
}

/// IOHIDManager wrapper: matches pointing devices and Logitech HID++ vendor channels on its own queue.
final class HIDDiscovery: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.foreignerfromjupiter.Glyo.hid-discovery", qos: .utility)
    private var manager: IOHIDManager?
    var onAdded: (@Sendable (HIDDeviceRecord, io_service_t) -> Void)?
    var onRemoved: (@Sendable (UInt64) -> Void)?

    static var matching: [[String: Any]] { [
        [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse],
        [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Pointer],
        [kIOHIDVendorIDKey: Int(HIDPP.logitechVendorID), kIOHIDPrimaryUsagePageKey: 0xFF00, kIOHIDPrimaryUsageKey: 0x01],
        // Keyboard interfaces too: a gaming mouse's key buttons arrive through one. Keyboards themselves are
        // filtered out of the device list (DeviceAssembler.isPrimarilyKeyboard); only their sender IDs are used,
        // and only to tell which mouse sent a keystroke. Key contents are never read here.
        [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard],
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

    func readBatteries(_ done: @escaping @Sendable ([UInt64: Int]) -> Void) {
        queue.async { [self] in
            guard let manager, let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return }
            var percents: [UInt64: Int] = [:]
            for device in devices {
                let service = IOHIDDeviceGetService(device)
                var id: UInt64 = 0
                guard service != IO_OBJECT_NULL, IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS,
                      let percent = Self.batteryPercent(of: device, service: service) else { continue }
                percents[id] = percent
            }
            done(percents)
        }
    }

    /// On the device itself, or on the service macOS puts below it (Apple's trackpads).
    private static func batteryPercent(of device: IOHIDDevice, service: io_service_t) -> Int? {
        let key = "BatteryPercent" as CFString
        if let own = IOHIDDeviceGetProperty(device, key) as? Int { return own }
        return IORegistryEntrySearchCFProperty(service, kIOServicePlane, key, kCFAllocatorDefault,
                                               IOOptionBits(kIORegistryIterateRecursively)) as? Int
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
            batteryPercent: batteryPercent(of: device, service: service),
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
