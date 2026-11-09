import DeviceKit
import HIDPP
import SwiftUI

/// Settings → Devices: every connected pointing device and how Glide identified it (PRD F1).
struct DevicesView: View {
    let monitor: DeviceMonitor

    var body: some View {
        if monitor.devices.isEmpty {
            ContentUnavailableView("No mouse detected", systemImage: "computermouse",
                                   description: Text("Connect a mouse by USB, Bluetooth or a receiver. It shows up here right away."))
        } else {
            List {
                let configurable = monitor.devices.filter { !$0.isUntouched }
                let untouched = monitor.devices.filter(\.isUntouched)
                if !configurable.isEmpty {
                    Section("Mice") {
                        ForEach(configurable) { DeviceRow(device: $0) }
                    }
                }
                if !untouched.isEmpty {
                    Section {
                        ForEach(untouched) { DeviceRow(device: $0) }
                    } header: {
                        Text("Left untouched")
                    } footer: {
                        Text("Apple trackpads and the Magic Mouse already scroll natively, so Glide leaves them alone.")
                    }
                }
            }
        }
    }
}

private struct DeviceRow: View {
    let device: PointingDevice
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            DeviceDetails(device: device)
                .padding(.vertical, 6)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title2)
                    .frame(width: 28)
                    .foregroundStyle(device.isOnline ? .primary : .tertiary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name).font(.headline)
                    Text(subtitle).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                StatusBadge(device: device)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }

    private var symbol: String {
        if device.connection == .builtIn { return "rectangle.and.hand.point.up.left" }
        if device.isUntouched { return "magicmouse" }
        return "computermouse"
    }

    private var subtitle: String {
        var parts = [String]()
        if let brand = device.brand { parts.append(brand) }
        parts.append(device.connection.rawValue)
        if let slot = device.receiverSlot { parts.append("slot \(slot)") }
        if let battery = device.batteryPercent { parts.append("battery \(battery)%") }
        return parts.joined(separator: " · ")
    }
}

/// State is shown by icon and text together, never by color alone (PRD accessibility).
private struct StatusBadge: View {
    let device: PointingDevice

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.callout)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
    }

    private var text: String {
        if !device.isOnline { return "Off or asleep" }
        switch device.identification {
        case .known: return "Recognized"
        case .hidppOnly: return "Identified"
        case .identifying: return "Identifying…"
        case .needsSetup: return "Needs setup"
        case .appleUntouched: return "Untouched"
        }
    }

    private var symbol: String {
        if !device.isOnline { return "moon.zzz" }
        switch device.identification {
        case .known, .hidppOnly: return "checkmark.circle"
        case .identifying: return "hourglass"
        case .needsSetup: return "questionmark.circle"
        case .appleUntouched: return "hand.raised"
        }
    }
}

private struct DeviceDetails: View {
    let device: PointingDevice

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 6) {
            row("How Glide knows it", identificationText)
            row("Connection", device.connection.rawValue + (device.transport.map { " (\($0))" } ?? ""))
            if let slot = device.receiverSlot { row("Receiver slot", "\(slot)") }
            row("Vendor / product ID", String(format: "0x%04X / 0x%04X", device.vendorID, device.productID))
            if let wpid = device.wirelessPID { row("Wireless product ID", String(format: "0x%04X", wpid)) }
            if let hidpp = device.hidpp {
                if let name = hidpp.name { row("Name reported by mouse", name) }
                if let version = hidpp.protocolVersion { row("HID++ version", version) }
                row("Hardware features", featureText(hidpp))
            }
            if let controls = device.entry?.controls, !controls.isEmpty {
                row("Controls", controls.map(\.id).joined(separator: ", "))
            }
            if device.batteryPercent == nil, device.vendorID == HIDPP.logitechVendorID {
                row("Battery", "Arrives in M4")
            }
        }
        .font(.callout)
        .textSelection(.enabled)
    }

    private var identificationText: String {
        switch device.identification {
        case .known(_, .productID): "Matched in Glide's device list by its product ID."
        case .known(_, .wirelessPID): "Matched by the ID its receiver reported."
        case .known(_, .hidppName): "The mouse told Glide its name over HID++."
        case .hidppOnly: "The mouse told Glide its name over HID++. It isn't in the device list yet."
        case .identifying: "Asking the mouse…"
        case .needsSetup: "Unknown model. The setup flow in M5 will learn its buttons."
        case .appleUntouched: "Apple device: left alone by default."
        }
    }

    private func featureText(_ hidpp: HIDPPDetails) -> String {
        let interesting: [HIDPPFeature] = [.reprogControlsV4, .smartShift, .hiResWheel, .thumbWheel, .adjustableDPI,
                                           .reportRate, .unifiedBattery, .batteryStatus, .friendlyName, .changeHost, .onboardProfiles]
        let names = interesting.filter { hidpp.has($0) }.map(\.displayName)
        let total = hidpp.features.count
        return names.isEmpty ? "\(total) features" : names.joined(separator: ", ") + " (\(total) features in total)"
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value)
        }
    }
}
