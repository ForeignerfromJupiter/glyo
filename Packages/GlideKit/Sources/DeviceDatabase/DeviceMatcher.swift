import Foundation

/// What Glide knows about a connected device when it looks it up (PRD F1 identification tiers).
public struct DeviceQuery: Equatable, Sendable {
    public enum Transport: Equatable, Sendable {
        case usb
        case bluetooth
        /// Behind a Logitech receiver, in a known slot.
        case receiver
        /// Built-in or anything else.
        case other
    }

    public var transport: Transport
    public var vendorID: UInt16
    public var productID: UInt16
    /// Wireless PID reported by a receiver's pairing info.
    public var wirelessPID: UInt16?
    /// Name read over HID++ (tier 2).
    public var hidppName: String?

    public init(transport: Transport, vendorID: UInt16, productID: UInt16, wirelessPID: UInt16? = nil, hidppName: String? = nil) {
        self.transport = transport
        self.vendorID = vendorID
        self.productID = productID
        self.wirelessPID = wirelessPID
        self.hidppName = hidppName
    }
}

public struct DeviceMatch: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// Tier 1: exact USB or Bluetooth vendor + product ID.
        case productID
        /// Tier 1 behind a receiver: the receiver's pairing info gave the wireless PID.
        case wirelessPID
        /// Tier 2: the name the device reported over HID++.
        case hidppName
    }

    public let entry: DeviceEntry
    public let reason: Reason
}

/// Finds the device file for a connected device.
///
/// Order, most specific first:
/// 1. Exact product ID for the device's transport (USB, Bluetooth).
/// 2. Behind a receiver: the HID++ name first, because some models share a wireless PID
///    (the G304 and G305 do), then the wireless PID.
/// 3. Any transport: the HID++ name, so unlisted connections of a known Logitech model still match.
public enum DeviceMatcher {
    public static func match(_ query: DeviceQuery, in entries: [DeviceEntry]) -> DeviceMatch? {
        let withRules = entries.compactMap { entry in entry.match.map { (entry, $0) } }

        switch query.transport {
        case .usb, .bluetooth:
            let wanted: DeviceEntry.MatchRule.Transport = query.transport == .usb ? .usb : .bluetooth
            for (entry, rules) in withRules where rules.contains(where: {
                $0.transport == wanted && $0.vendorID == query.vendorID && $0.productID == query.productID
            }) {
                return DeviceMatch(entry: entry, reason: .productID)
            }
        case .receiver:
            if let name = query.hidppName, let hit = matchName(name, transport: .hidppReceiver, in: withRules) {
                return hit
            }
            if let wpid = query.wirelessPID {
                for (entry, rules) in withRules where rules.contains(where: {
                    $0.transport == .hidppReceiver && $0.wirelessPID == wpid && ($0.vendorID == nil || $0.vendorID == query.vendorID)
                }) {
                    return DeviceMatch(entry: entry, reason: .wirelessPID)
                }
            }
        case .other:
            break
        }

        if let name = query.hidppName {
            return matchName(name, transport: nil, in: withRules)
        }
        return nil
    }

    private static func matchName(
        _ name: String, transport: DeviceEntry.MatchRule.Transport?, in withRules: [(DeviceEntry, [DeviceEntry.MatchRule])]
    ) -> DeviceMatch? {
        let wanted = normalize(name)
        guard !wanted.isEmpty else { return nil }
        for (entry, rules) in withRules where rules.contains(where: {
            (transport == nil || $0.transport == transport) && $0.hidppName.map(normalize) == wanted
        }) {
            return DeviceMatch(entry: entry, reason: .hidppName)
        }
        return nil
    }

    /// "Logitech MX Master 3S", "MX Master 3S" and "mx-master 3s" all compare equal.
    public static func normalize(_ name: String) -> String {
        var lower = name.lowercased()
        if lower.hasPrefix("logitech ") { lower.removeFirst("logitech ".count) }
        return String(lower.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}
