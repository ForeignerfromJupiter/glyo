import DeviceDatabase
import Foundation
import HIDPP

/// Turns raw IOKit records plus HID++ findings into the device list. A pure function with no OS
/// calls, so all of the identification logic (tiers 1 to 3) is unit-tested.
public enum DeviceAssembler {
    public static let appleUSBVendorID: UInt16 = 0x05AC
    public static let appleBluetoothCompanyID: UInt16 = 0x004C

    public enum Transport: Equatable, Sendable {
        case usb, bluetooth, builtIn, other
    }

    public static func transport(of record: HIDDeviceRecord) -> Transport {
        if record.builtIn { return .builtIn }
        let raw = (record.transport ?? "").lowercased()
        if raw.contains("bluetooth") { return .bluetooth }
        if raw == "usb" { return .usb }
        if ["spi", "fifo", "i2c", "aid", "internal"].contains(raw) { return .builtIn }
        return .other
    }

    public static func isApple(_ record: HIDDeviceRecord) -> Bool {
        record.vendorID == appleUSBVendorID || (record.vendorIDSource == 1 && record.vendorID == appleBluetoothCompanyID)
    }

    /// Records that are the same physical device (several HID interfaces) share this key.
    public static func groupingKey(_ record: HIDDeviceRecord) -> String {
        let place = record.locationID.map { String(format: "%08x", $0) } ?? record.serial ?? String(record.registryID)
        return String(format: "%@-%04x-%04x-", record.transport ?? "?", record.vendorID, record.productID) + place
    }

    /// Keyboards often include a mouse section in their HID description (for media keys or a
    /// pointing stick). They identify as keyboards first, and keyboards are a v1 non-goal, so they're
    /// left out of the mouse list. A receiver's mouse interface identifies as a mouse, so it stays.
    public static func isPrimarilyKeyboard(_ record: HIDDeviceRecord) -> Bool {
        (record.primaryUsagePage == 0x01 && (record.primaryUsage == 0x06 || record.primaryUsage == 0x07))
            || record.primaryUsagePage == 0x0C
    }

    /// Non-Logitech wireless dongles: there's no reliable ID for them, so we go by the name they report.
    public static func looksLikeDongle(_ record: HIDDeviceRecord) -> Bool {
        let name = "\(record.product ?? "") \(record.manufacturer ?? "")".lowercased()
        return ["receiver", "dongle", "2.4g", "wireless"].contains { name.contains($0) }
    }

    /// - Parameters:
    ///   - records: every matched HID device, pointing devices and Logitech vendor channels.
    ///   - directHIDPP: HID++ findings for direct Logitech devices, keyed by `groupingKey`.
    ///   - receivers: receiver findings, keyed by `groupingKey` of the receiver's pointing interface.
    public static func assemble(
        records: [HIDDeviceRecord],
        directHIDPP: [String: HIDPPDetails],
        directProbing: Set<String> = [],
        receivers: [String: ReceiverInfo],
        database: DeviceDatabase
    ) -> [PointingDevice] {
        var seen = Set<String>()
        var result: [PointingDevice] = []
        var sendersByKey: [String: [UInt64]] = [:]
        for record in records where !record.isHIDPPVendorChannel {
            sendersByKey[groupingKey(record), default: []] += record.senderIDs
        }

        for record in records.sorted(by: { $0.registryID < $1.registryID }) where !record.isHIDPPVendorChannel && !isPrimarilyKeyboard(record) {
            let key = groupingKey(record)
            guard seen.insert(key).inserted else { continue }
            let transport = transport(of: record)
            let brand = brandName(for: record, database: database)

            // Apple devices are left alone (PRD F1).
            if isApple(record) || transport == .builtIn {
                result.append(PointingDevice(
                    id: key, name: record.product ?? (transport == .builtIn ? "Built-in trackpad" : "Apple device"),
                    brand: "Apple", connection: transport == .builtIn ? .builtIn : (transport == .bluetooth ? .bluetooth : .usb),
                    identification: .appleUntouched, batteryPercent: record.batteryPercent, isOnline: true,
                    vendorID: record.vendorID, productID: record.productID, transport: record.transport
                ))
                continue
            }

            // Logitech receivers: one row per pointing device paired to it.
            if record.vendorID == HIDPP.logitechVendorID, transport == .usb,
               let family = LogitechReceiverFamily.family(forProductID: record.productID) {
                var rows = receiverRows(record: record, key: key, family: family, info: receivers[key], database: database)
                for i in rows.indices { rows[i].isOnUnreadReceiver = receivers[key]?.status != .ready }
                result += rows
                continue
            }

            // Everything else: one row.
            let details = directHIDPP[key]
            let query = DeviceQuery(
                transport: transport == .bluetooth ? .bluetooth : (transport == .usb ? .usb : .other),
                vendorID: record.vendorID, productID: record.productID, hidppName: details?.name
            )
            let match = DeviceMatcher.match(query, in: database.entries)
            let identification: PointingDevice.Identification
            if let match {
                identification = .known(entryID: match.entry.id, reason: match.reason)
            } else if details?.name != nil {
                identification = .hidppOnly
            } else if record.vendorID == HIDPP.logitechVendorID, directProbing.contains(key) {
                identification = .identifying
            } else {
                identification = .needsSetup
            }
            let connection: ConnectionKind = switch transport {
            case .bluetooth: .bluetooth
            case .usb: looksLikeDongle(record) ? .wirelessDongle : .usb
            case .builtIn: .builtIn
            case .other: .other
            }
            result.append(PointingDevice(
                id: key,
                name: match?.entry.name ?? details?.name.map(stripBrand) ?? record.product ?? "Unknown mouse",
                brand: match?.entry.brand ?? brand,
                connection: connection, identification: identification,
                batteryPercent: record.batteryPercent, isOnline: true,
                vendorID: record.vendorID, productID: record.productID,
                transport: record.transport, hidpp: details, entry: match?.entry
            ))
        }
        let locations = Dictionary(records.map { (groupingKey($0), $0.locationID) }, uniquingKeysWith: { a, _ in a })
        for i in result.indices {
            let key = result[i].receiverSlot == nil ? result[i].id : receiverKey(fromRowID: result[i].id)
            result[i].senderIDs = sendersByKey[key] ?? []
            result[i].locationID = locations[key] ?? nil
            if let id = result[i].entry?.id { result[i].isUserDefined = database.userEntryIDs.contains(id) }
        }
        return result.sorted(by: displayOrder)
    }

    /// Receiver rows are "<receiver key>-slotN".
    static func receiverKey(fromRowID id: String) -> String {
        guard let range = id.range(of: "-slot", options: .backwards) else { return id }
        return String(id[..<range.lowerBound])
    }

    private static func receiverRows(
        record: HIDDeviceRecord, key: String, family: LogitechReceiverFamily, info: ReceiverInfo?, database: DeviceDatabase
    ) -> [PointingDevice] {
        let connection = ConnectionKind(family)
        let placeholder = { (identification: PointingDevice.Identification, name: String) in
            [PointingDevice(
                id: key, name: name, brand: "Logitech", connection: connection, identification: identification,
                batteryPercent: nil, isOnline: true, vendorID: record.vendorID, productID: record.productID, transport: record.transport
            )]
        }
        guard let info else { return placeholder(.identifying, "\(family.rawValue) receiver") }
        switch info.status {
        case .identifying where info.slots.isEmpty:
            return placeholder(.identifying, "\(family.rawValue) receiver")
        case .unavailable:
            var unknown = placeholder(.needsSetup, "\(family.rawValue) receiver")
            unknown[0].isUnreadableReceiver = true
            return unknown
        default:
            break
        }

        let pointingSlots = info.slots.filter { $0.kind.isPointing || ($0.kind == .unknown && $0.hidpp != nil) }
        if pointingSlots.isEmpty {
            var empty = placeholder(.needsSetup, "\(family.rawValue) receiver (no mouse paired)")
            empty[0].isEmptyReceiver = true
            return empty
        }
        return pointingSlots.map { slot in
            let hidppName = slot.hidpp?.name ?? slot.pairedName
            let query = DeviceQuery(
                transport: .receiver, vendorID: record.vendorID, productID: record.productID,
                wirelessPID: slot.wirelessPID, hidppName: hidppName
            )
            let match = DeviceMatcher.match(query, in: database.entries)
            let identification: PointingDevice.Identification = match.map { .known(entryID: $0.entry.id, reason: $0.reason) }
                ?? (hidppName != nil ? .hidppOnly : .needsSetup)
            return PointingDevice(
                id: "\(key)-slot\(slot.slot)",
                name: match?.entry.name ?? hidppName.map(stripBrand) ?? "Mouse in slot \(slot.slot)",
                brand: match?.entry.brand ?? "Logitech",
                connection: connection, identification: identification, batteryPercent: nil,
                isOnline: slot.online, vendorID: record.vendorID, productID: record.productID,
                wirelessPID: slot.wirelessPID, receiverSlot: slot.slot, transport: record.transport,
                hidpp: slot.hidpp, entry: match?.entry
            )
        }
    }

    /// The brand shown for a device: from the vendor registries (PRD F1), falling back to the
    /// manufacturer string the device reports about itself.
    public static func brandName(for record: HIDDeviceRecord, database: DeviceDatabase) -> String? {
        let fromBluetoothSIG = record.vendorIDSource == 1
        return database.brand(vendorID: record.vendorID, fromBluetoothSIG: fromBluetoothSIG)
            ?? record.manufacturer.map(BrandName.clean)
    }

    /// "Logitech MX Master 3S" becomes "MX Master 3S" when the brand is shown separately.
    static func stripBrand(_ name: String) -> String {
        name.lowercased().hasPrefix("logitech ") ? String(name.dropFirst("logitech ".count)) : name
    }

    /// Mice you can configure come first, then untouched Apple devices. Within each group,
    /// online devices come first, then by name.
    static func displayOrder(_ a: PointingDevice, _ b: PointingDevice) -> Bool {
        if a.isUntouched != b.isUntouched { return !a.isUntouched }
        if a.isOnline != b.isOnline { return a.isOnline }
        return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
    }
}
