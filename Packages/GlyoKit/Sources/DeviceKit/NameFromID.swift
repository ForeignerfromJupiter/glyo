import DeviceDatabase
import Foundation

extension PointingDevice {
    /// What a mouse that isn't connected is called, from nothing but its ID (`DeviceAssembler.groupingKey`): its model, or
    /// who makes it. Behind a receiver the ID is the receiver's, so that's only who makes it.
    public static func name(fromID id: String, database: DeviceDatabase) -> String? {
        guard let hex = id.range(of: "-[0-9a-f]{4}-[0-9a-f]{4}-", options: .regularExpression) else { return nil }
        let numbers = id[hex].split(separator: "-").compactMap { UInt16($0, radix: 16) }, transport = id[..<hex.lowerBound].lowercased()
        guard numbers.count == 2 else { return nil }
        let isBluetooth = transport.contains("bluetooth"), isBehindReceiver = id.range(of: "-slot[0-9]+$", options: .regularExpression) != nil
        if !isBehindReceiver, isBluetooth || transport == "usb" {
            let query = DeviceQuery(transport: isBluetooth ? .bluetooth : .usb, vendorID: numbers[0], productID: numbers[1])
            if let match = DeviceMatcher.match(query, in: database.entries) { return match.entry.name }
        }
        let usb = database.brand(vendorID: numbers[0], fromBluetoothSIG: false)
        guard isBluetooth else { return usb.map { "\($0) mouse" } }
        // A Bluetooth mouse can have its maker's number from either list, and the ID doesn't say which. Half of the numbers
        // are in both, for two companies. Then only a maker whose mice Glyo knows is sure.
        if usb != nil, database.entries.contains(where: { $0.match?.contains { $0.vendorID == numbers[0] } == true }) { return usb.map { "\($0) mouse" } }
        let sig = database.brand(vendorID: numbers[0], fromBluetoothSIG: true)
        if let usb, let sig, usb != sig { return "Bluetooth mouse" }
        return (usb ?? sig).map { "\($0) mouse" }
    }
}
