import DeviceKit
import GlideModel
import HIDPP
import SwiftUI

/// Settings → Devices: every connected pointing device, what it is, how it's connected, what Glide is
/// doing with it right now, and its Logitech hardware settings (PRD F1, F8, F9).
struct DevicesView: View {
    let monitor: DeviceMonitor
    @Bindable var store: SettingsStore
    let live: LiveInput
    let runtime: RuntimeStatus

    @State private var selectedID: String?

    private var selected: PointingDevice? {
        monitor.devices.first { $0.id == selectedID } ?? monitor.configurableDevices.first ?? monitor.devices.first
    }

    var body: some View {
        if monitor.devices.isEmpty {
            ContentUnavailableView("No mouse detected", systemImage: "computermouse",
                                   description: Text("Connect a mouse by USB, Bluetooth or a receiver. It shows up here right away."))
        } else {
            HStack(spacing: 0) {
                deviceList
                    .frame(width: 220)
                Divider()
                if let device = selected {
                    DeviceDetailView(device: device, monitor: monitor, store: store, live: live, runtime: runtime)
                        .id(device.id)
                }
            }
        }
    }

    private var deviceList: some View {
        List(selection: Binding(get: { selected?.id }, set: { selectedID = $0 })) {
            let configurable = monitor.devices.filter { !$0.isUntouched }
            let untouched = monitor.devices.filter(\.isUntouched)
            if !configurable.isEmpty {
                Section("Mice") {
                    ForEach(configurable) { DeviceRow(device: $0, logitech: monitor.logitech[$0.id]).tag($0.id) }
                }
            }
            if !untouched.isEmpty {
                Section("Left untouched") {
                    ForEach(untouched) { DeviceRow(device: $0, logitech: nil).tag($0.id) }
                }
            }
        }
        .listStyle(.sidebar)
    }
}

private struct DeviceRow: View {
    let device: PointingDevice
    let logitech: LogitechDeviceState?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: device.isUntouched ? (device.connection == .builtIn ? "rectangle.and.hand.point.up.left" : "magicmouse") : "computermouse")
                .font(.title3)
                .frame(width: 24)
                .foregroundStyle(device.isOnline ? .primary : .tertiary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var parts = [device.isOnline ? device.connection.rawValue : "Off or asleep"]
        if let battery = logitech?.battery { parts.append(battery.text) } else if let percent = device.batteryPercent { parts.append("\(percent)%") }
        return parts.joined(separator: " · ")
    }
}

/// Everything about one mouse.
private struct DeviceDetailView: View {
    let device: PointingDevice
    let monitor: DeviceMonitor
    @Bindable var store: SettingsStore
    let live: LiveInput
    let runtime: RuntimeStatus

    private var logitech: LogitechDeviceState? { monitor.logitech[device.id] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if !device.isUntouched {
                    GroupBox {
                        LiveMouseView(layout: layout, live: live)
                            .padding(8)
                    } label: {
                        Label("Try it: press buttons and scroll", systemImage: "hand.tap")
                    }
                }
                GroupBox {
                    SignalPathView(stages: SignalPathView.stages(
                        device: device, logitech: logitech, glideActive: runtime.isActive && !device.isUntouched,
                        smoothScrolling: store.deviceSettings(device.id).smoothScrolling,
                        remappedButtons: store.settings.buttons.filter { !$0.isEmpty }.count
                    ), pulse: live.events.first?.id ?? 0)
                    .padding(.vertical, 8)
                } label: {
                    Label("What's happening", systemImage: "point.3.connected.trianglepath.dotted")
                }
                if let logitech, device.isOnline {
                    LogitechPanel(device: device, state: logitech, monitor: monitor, store: store)
                } else if device.vendorID == HIDPP.logitechVendorID, device.hidpp != nil, !device.isOnline {
                    Text("Turn the mouse on to see its Logitech settings.").foregroundStyle(.secondary)
                }
                GroupBox {
                    DeviceFacts(device: device)
                        .padding(6)
                } label: {
                    Label("Details", systemImage: "info.circle")
                }
            }
            .padding(20)
        }
    }

    private var layout: MouseLayout {
        MouseLayout.make(template: device.entry?.template, controls: device.entry.map { Set(($0.controls ?? []).map(\.id)) })
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(device.name).font(.title2.weight(.semibold))
                Text([device.brand, device.connection.rawValue].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            StatusBadge(device: device)
        }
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

/// Logitech hardware settings (PRD F8). Each control writes to the mouse right away.
private struct LogitechPanel: View {
    let device: PointingDevice
    let state: LogitechDeviceState
    let monitor: DeviceMonitor
    @Bindable var store: SettingsStore
    @State private var confirmRestore = false

    private var settings: LogitechSettings { store.settings.logitech(for: device.id) }

    var body: some View {
        GroupBox {
            Form {
                if let battery = state.battery {
                    LabeledContent("Battery") {
                        BatteryGauge(battery: battery)
                    }
                }
                if let wheel = state.wheel {
                    Picker("Wheel", selection: Binding(get: { wheel.mode }, set: { mode in update { $0.wheelMode = mode } })) {
                        ForEach(LogitechSettings.WheelMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if wheel.mode == .smartShift {
                        sliderRow("Free-spin kicks in", value: settings.smartShiftThreshold ?? LogitechWheelMath.threshold(fromAutoDisengage: wheel.autoDisengage),
                                  low: "on a gentle flick", high: "only on a hard flick") { v in update { $0.smartShiftThreshold = v } }
                    }
                    if wheel.supportsTorque, wheel.mode != .freeSpin, let torque = wheel.torque {
                        sliderRow("Ratchet strength", value: settings.smartShiftTorque ?? torque, low: "light", high: "firm") { v in
                            update { $0.smartShiftTorque = v }
                        }
                    }
                }
                if let dpi = state.dpi, dpi.choices.count > 1 {
                    DPIRow(dpi: dpi) { value in update { $0.dpi = value } }
                }
                if let rate = state.reportRate, rate.choicesMs.count > 1 {
                    Picker("Report rate", selection: Binding(get: { rate.currentMs }, set: { ms in update { $0.reportRateMs = ms } })) {
                        ForEach(rate.choicesMs, id: \.self) { ms in Text("\(1000 / max(ms, 1)) Hz").tag(ms) }
                    }
                }
                if !state.controls.isEmpty {
                    LabeledContent("Taken over by Glide") {
                        Text(state.divertedControls.isEmpty ? "Nothing right now" : state.divertedControls.map(\.name).joined(separator: ", "))
                            .foregroundStyle(.secondary)
                    }
                }
                if let problem = state.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                HStack {
                    Spacer()
                    Button("Restore Device Defaults…") { confirmRestore = true }
                        .disabled(!state.hasBackup && settings.isEmpty)
                }
            }
            .formStyle(.columns)
            .padding(8)
        } label: {
            Label("Logitech hardware", systemImage: "cpu")
        }
        .confirmationDialog("Restore \(device.name) to how it was before Glide changed it?", isPresented: $confirmRestore) {
            Button("Restore Defaults", role: .destructive) {
                store.updateDevice(device.id) { $0.logitech = nil }
                monitor.restoreLogitechDefaults(deviceID: device.id)
            }
        } message: {
            Text("This puts back the wheel mode, DPI and report rate Glide saved the first time it changed them.")
        }
    }

    private func update(_ change: (inout LogitechSettings) -> Void) {
        store.updateDevice(device.id) { device in
            var logitech = device.logitech ?? LogitechSettings()
            change(&logitech)
            device.logitech = logitech
        }
    }

    private func sliderRow(_ title: String, value: Int, low: String, high: String, set: @escaping (Int) -> Void) -> some View {
        LabeledContent(title) {
            VStack(alignment: .leading, spacing: 2) {
                Slider(value: Binding(get: { Double(value) }, set: { set(Int($0.rounded())) }), in: 1...100)
                    .frame(minWidth: 220)
                    .accessibilityValue("\(value) of 100")
                HStack {
                    Text(low)
                    Spacer()
                    Text(high)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }
}

/// A DPI slider that snaps to the values the sensor accepts.
private struct DPIRow: View {
    let dpi: LogitechDeviceState.DPI
    let set: (Int) -> Void
    @State private var dragging: Double?

    var body: some View {
        let index = Double(dpi.choices.firstIndex(of: dpi.current) ?? nearest(dpi.current))
        LabeledContent("Pointer speed (DPI)") {
            HStack {
                Slider(value: Binding(get: { dragging ?? index }, set: { dragging = $0 }),
                       in: 0...Double(dpi.choices.count - 1), step: 1) { editing in
                    if !editing, let dragging {
                        set(dpi.choices[Int(dragging.rounded())])
                        self.dragging = nil
                    }
                }
                .frame(minWidth: 200)
                .accessibilityValue("\(shown) DPI")
                Text("\(shown)").monospacedDigit().frame(width: 52, alignment: .trailing)
            }
        }
    }

    private var shown: Int { dragging.map { dpi.choices[Int($0.rounded())] } ?? dpi.current }

    private func nearest(_ value: Int) -> Int {
        dpi.choices.indices.min { abs(dpi.choices[$0] - value) < abs(dpi.choices[$1] - value) } ?? 0
    }
}

/// A small battery picture plus the text, so the state never depends on color alone.
struct BatteryGauge: View {
    let battery: LogitechDeviceState.Battery

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(battery.text.isEmpty ? "Unknown" : battery.text)
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        if battery.charging { return "battery.100percent.bolt" }
        let percent = battery.percent ?? levelPercent
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private var levelPercent: Int {
        switch battery.level {
        case "Critical": 5
        case "Low": 20
        case "Good": 60
        default: 100
        }
    }
}

private struct DeviceFacts: View {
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
        }
        .font(.callout)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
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
        let interesting: [HIDPPFeature] = [.reprogControlsV4, .smartShift, .smartShiftEnhanced, .hiResWheel, .thumbWheel, .adjustableDPI,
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
