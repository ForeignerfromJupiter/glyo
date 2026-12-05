import DeviceKit
import GlyoModel
import HIDPP
import SwiftUI

/// Settings → Devices: every connected pointing device, what it is, how it's connected, what Glyo is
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
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                let configurable = monitor.devices.filter { !$0.isUntouched }
                let untouched = monitor.devices.filter(\.isUntouched)
                if !configurable.isEmpty {
                    listHeading("Mice")
                    ForEach(configurable) { tile($0, name: store.displayName($0), logitech: monitor.logitech[$0.id]) }
                }
                if !untouched.isEmpty {
                    listHeading("Left untouched").padding(.top, 10)
                    ForEach(untouched) { tile($0, name: $0.name, logitech: nil) }
                }
            }
            .padding(12)
        }
    }

    private func listHeading(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.horizontal, 6)
    }

    private func tile(_ device: PointingDevice, name: String, logitech: LogitechDeviceState?) -> some View {
        let isSelected = selected?.id == device.id
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button {
            withAnimation(.snappy(duration: 0.2)) { selectedID = device.id }
        } label: {
            DeviceRow(device: device, name: name, logitech: logitech, isSelected: isSelected)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(shape.fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.0001)))
                .overlay(shape.strokeBorder(isSelected ? Color.accentColor.opacity(0.7) : .clear, lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct DeviceRow: View {
    let device: PointingDevice
    let name: String
    let logitech: LogitechDeviceState?
    var isSelected = false

    var body: some View {
        HStack(spacing: 10) {
            DeviceIcon(device: device, size: 34, highlighted: isSelected)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).lineLimit(1)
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
                    EditorGroup("Try it: press buttons and scroll", symbol: "hand.tap") {
                        LiveCalloutView(device: device, store: store, live: live, showsCards: false)
                            .frame(height: 380)
                    }
                }
                if !device.isUntouched {
                    PointerPanel(device: device, store: store, dpi: logitech?.dpi.flatMap { $0.choices.count > 1 ? $0 : nil })
                }
                if let logitech, device.isOnline {
                    LogitechPanel(device: device, state: logitech, monitor: monitor, store: store)
                } else if device.vendorID == HIDPP.logitechVendorID, device.hidpp != nil, !device.isOnline {
                    Text("Turn the mouse on to see its Logitech settings.").foregroundStyle(.secondary)
                }
                EditorGroup("Details", symbol: "info.circle") {
                    DeviceFacts(device: device)
                }
            }
            .padding(22)
        }
    }

    /// The live event list and the signal path, tucked behind two small icons next to the status badge.
    private var insightButtons: some View {
        HStack(spacing: 6) {
            if !device.isUntouched {
                IconPopoverButton(symbol: "dot.radiowaves.left.and.right", title: "Live activity",
                                  pulseKey: live.events.first.map { AnyHashable($0.id) }, showsTitle: false) {
                    LiveActivityView(live: live)
                        .padding(16)
                        .frame(width: 400)
                }
            }
            IconPopoverButton(symbol: "point.3.connected.trianglepath.dotted", title: "What's happening") {
                SignalPathView(stages: SignalPathView.stages(
                    device: device, logitech: logitech, glyoActive: runtime.isActive && !device.isUntouched,
                    smoothScrolling: store.deviceSettings(device.id).smoothScrolling,
                    remappedButtons: store.settings.buttons.filter { !$0.isEmpty }.count
                ), pulse: live.events.first?.id ?? 0)
                .padding(20)
                .frame(width: 660)
            }
        }
    }

    @State private var renaming = false
    @State private var newName = ""
    @Environment(\.openSetup) private var openSetup

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                DeviceIcon(device: device, size: 52, highlighted: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.displayName(device)).font(.title2.weight(.semibold))
                    Text([store.displayName(device) == device.name ? nil : device.name, device.brand, device.connection.rawValue]
                        .compactMap { $0 }.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                insightButtons
                StatusBadge(device: device)
            }
            if !device.isUntouched {
                HStack(spacing: 8) {
                    Button {
                        newName = store.displayName(device)
                        renaming = true
                    } label: {
                        Label("Rename…", systemImage: "pencil")
                    }
                    Button { openSetup(device.id) } label: {
                        Label(device.identification == .needsSetup ? "Set Up This Mouse…" : "Run Setup Again…", systemImage: "wand.and.stars")
                    }
                    if device.identification == .needsSetup {
                        Label("Glyo doesn't know this mouse yet. Setup takes about a minute.", systemImage: "questionmark.circle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
        }
        .alert("Rename \(device.name)", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Rename") { store.rename(device, to: newName) }
            Button("Use Original Name") { store.rename(device, to: "") }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The name is used only inside Glyo.")
        }
    }
}

/// State is shown by icon and text together, never by color alone (PRD accessibility).
private struct StatusBadge: View {
    let device: PointingDevice

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.callout.weight(.medium))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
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
        EditorGroup("Logitech hardware", symbol: "cpu") {
                if let battery = state.battery {
                    EditorRow("Battery") {
                        BatteryGauge(battery: battery)
                    }
                }
                if let wheel = state.wheel {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Wheel")
                        PillPicker(selection: Binding(get: { wheel.mode }, set: { mode in update { $0.wheelMode = mode } }),
                                   options: LogitechSettings.WheelMode.allCases.map { ($0, $0.title) })
                    }
                    // Always shown: moving it turns SmartShift on, whatever mode the wheel is in now.
                    sliderRow("Spins free on a flick", value: settings.smartShiftThreshold ?? LogitechWheelMath.threshold(fromAutoDisengage: wheel.autoDisengage),
                              low: "gentle", high: "hard") { v in update { $0.wheelMode = .smartShift; $0.smartShiftThreshold = v } }
                    if wheel.mode != .smartShift {
                        GroupNote(wheel.mode == .freeSpin
                                  ? "The wheel is spinning freely, so it can't release on a flick right now. Pick SmartShift above, move the slider, or press the button behind the wheel."
                                  : "The wheel always clicks right now. Pick SmartShift above, or move the slider, to let it spin free on a flick.")
                    }
                    if wheel.supportsTorque, wheel.mode != .freeSpin, let torque = wheel.torque {
                        sliderRow("Ratchet strength", value: settings.smartShiftTorque ?? torque, low: "light", high: "firm") { v in
                            update { $0.smartShiftTorque = v }
                        }
                    }
                }
                if let hiRes = state.hiRes, hiRes.multiplier > 1 {
                    EditorToggle("Finer wheel steps (experimental)", isOn: Binding(
                        get: { settings.hiResWheel == true },
                        set: { on in update { $0.hiResWheel = on ? true : nil } }))
                    GroupNote(store.settings.deviceSettings(for: device.id).smoothScrolling
                              ? "The wheel reports each notch in \(hiRes.multiplier) small steps, so slow scrolling is smoother and more exact. The speed stays the same."
                              : "Needs smooth scrolling on for this mouse (Scrolling → Per mouse).")
                }
                if let dpi = state.dpi, dpi.choices.count > 1 {
                    DPIRow(dpi: dpi) { value in update { $0.dpi = value } }
                }
                if let rate = state.reportRate, rate.choicesMs.count > 1 {
                    EditorRow("Report rate") {
                        Picker("Report rate", selection: Binding(get: { rate.currentMs }, set: { ms in update { $0.reportRateMs = ms } })) {
                            ForEach(rate.choicesMs, id: \.self) { ms in Text("\(1000 / max(ms, 1)) Hz").tag(ms) }
                        }
                    }
                }
                if !state.controls.isEmpty {
                    EditorRow("Taken over by Glyo") {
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
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .disabled(!state.hasBackup && settings.isEmpty)
                }
        }
        .confirmationDialog("Restore \(device.name) to how it was before Glyo changed it?", isPresented: $confirmRestore) {
            Button("Restore Defaults", role: .destructive) {
                store.updateDevice(device.id) { $0.logitech = nil }
                monitor.restoreLogitechDefaults(deviceID: device.id)
            }
        } message: {
            Text("This puts back the wheel mode, DPI and report rate Glyo saved the first time it changed them.")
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
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Slider(value: Binding(get: { Double(value) }, set: { set(Int($0.rounded())) }), in: 1...100)
                    .accessibilityLabel(title)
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

/// Pointer speed and acceleration for this mouse (Dec 4). macOS does the moving; Glyo sets this mouse's own
/// values, and System Settings' come back when Glyo pauses or quits.
private struct PointerPanel: View {
    let device: PointingDevice
    @Bindable var store: SettingsStore
    /// The mouse's DPI, when it has a DPI slider under Logitech hardware (which sets the speed when
    /// acceleration is off).
    let dpi: LogitechDeviceState.DPI?
    private var hasDPI: Bool { dpi != nil }

    /// Above this the sensor picks up hand tremor: with acceleration on, the pointer shivers and seems to leave a
    /// trail (Ashik's MX at 2650, Dec 5). Mice ship at 800–1000.
    static let steadyDPILimit = 1600
    static let steadyDPI = 1000
    @State private var dragging: Double?

    private enum Choice: Hashable { case system, on, off }

    private var settings: PointerSettings { store.settings.pointer(for: device.id) }
    private var choice: Choice {
        switch settings.acceleration {
        case nil: .system
        case .on: .on
        case .off: .off
        }
    }
    private var speed: Double { dragging ?? settings.speed ?? PointerPlan.systemSpeed }

    var body: some View {
        EditorGroup("Pointer", symbol: "cursorarrow.motionlines") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Acceleration")
                PillPicker(selection: Binding(get: { choice }, set: { pick($0) }),
                           options: [(.system, "System setting"), (.on, "On"), (.off, "Off")])
            }
            if choice == .on {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Speed")
                        Spacer()
                        Text(speed.formatted(.number.precision(.fractionLength(1))))
                            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    // Applied when you let go, so the pointer doesn't change speed under the drag.
                    Slider(value: Binding(get: { speed }, set: { dragging = $0 }), in: PointerSettings.speedRange) { editing in
                        if !editing, let dragging {
                            update { $0.speed = (dragging * 10).rounded() / 10 }
                            self.dragging = nil
                        }
                    }
                    .accessibilityLabel("Pointer speed")
                    .accessibilityValue(speed.formatted(.number.precision(.fractionLength(1))) + " of 3")
                    HStack {
                        Text("slow")
                        Spacer()
                        Text("fast")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
            GroupNote(note)
            if let dpi, dpi.current > Self.steadyDPILimit, choice != .off {
                highDPIHint(dpi)
            }
        }
    }

    /// A high sensor speed undoes the steadiness acceleration gives: offer the one-click fix.
    private func highDPIHint(_ dpi: LogitechDeviceState.DPI) -> some View {
        let target = dpi.choices.min { abs($0 - Self.steadyDPI) < abs($1 - Self.steadyDPI) } ?? Self.steadyDPI
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "hand.raised")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Sensor speed is \(dpi.current) DPI, so the mouse picks up the small shakes of your hand and the pointer jitters. Around \(target) DPI keeps it steady; set how fast with Speed above.")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Use \(target) DPI") {
                    store.updateDevice(device.id) { device in
                        var logitech = device.logitech ?? LogitechSettings()
                        logitech.dpi = target
                        device.logitech = logitech
                    }
                }
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private var note: String {
        switch choice {
        case .system:
            let tracking = PointerPlan.systemSpeed.formatted(.number.precision(.fractionLength(0...2)))
            return PointerPlan.systemAccelerationOff
                ? "Follows System Settings, where pointer acceleration is off: the pointer moves \(tracking)× as far as the mouse, so small shakes of your hand move it too. Pick On to steady it for this mouse."
                : "Follows System Settings → Mouse (tracking speed \(tracking), acceleration on)."
        case .on:
            return "Small, slow movements are slowed down so you can aim; quick ones travel further. This mouse keeps it even when acceleration is off in System Settings."
        case .off:
            return "No acceleration: the pointer moves exactly as far as the mouse does, so the same movement always lands in the same place. "
                + (hasDPI ? "Set how fast with DPI under Logitech hardware." : "How fast it goes then depends on the mouse's own DPI.")
        }
    }

    private func pick(_ choice: Choice) {
        store.updateDevice(device.id) { device in
            switch choice {
            case .system: device.pointer = nil
            case .on: device.pointer = PointerSettings(acceleration: .on, speed: device.pointer?.speed)
            case .off: device.pointer = PointerSettings(acceleration: .off, speed: device.pointer?.speed)
            }
        }
    }

    private func update(_ change: (inout PointerSettings) -> Void) {
        store.updateDevice(device.id) { device in
            var pointer = device.pointer ?? PointerSettings(acceleration: .on)
            change(&pointer)
            device.pointer = pointer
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
        VStack(alignment: .leading, spacing: 4) {
            Text("Sensor speed (DPI)")
            HStack {
                Slider(value: Binding(get: { dragging ?? index }, set: { dragging = $0 }),
                       in: 0...Double(dpi.choices.count - 1), step: 1) { editing in
                    if !editing, let dragging {
                        set(dpi.choices[Int(dragging.rounded())])
                        self.dragging = nil
                    }
                }
                .accessibilityLabel("Sensor speed")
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
            row("How Glyo knows it", identificationText)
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
        case .known(_, .productID): "Matched in Glyo's device list by its product ID."
        case .known(_, .wirelessPID): "Matched by the ID its receiver reported."
        case .known(_, .hidppName): "The mouse told Glyo its name over HID++."
        case .hidppOnly: "The mouse told Glyo its name over HID++. It isn't in the device list yet."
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

/// The device's picture as a tinted tile: a mouse, the trackpad or a Magic Mouse.
private struct DeviceIcon: View {
    let device: PointingDevice
    var size: CGFloat = 34
    var highlighted = false

    var body: some View {
        let symbol = device.isUntouched ? (device.connection == .builtIn ? "rectangle.and.hand.point.up.left" : "magicmouse") : "computermouse.fill"
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(highlighted ? Color.white : (device.isOnline ? Color.accentColor : Color.secondary))
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(highlighted ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.accentColor.opacity(device.isOnline ? 0.15 : 0.06))))
            .opacity(device.isOnline ? 1 : 0.6)
            .accessibilityHidden(true)
    }
}

/// A round icon button that opens its content in a popover. With `pulseKey`, it flashes whenever the key
/// changes (a new live event), so you can tell something happened without opening it.
private struct IconPopoverButton<Content: View>: View {
    let symbol: String
    let title: String
    var pulseKey: AnyHashable? = nil
    var showsTitle = true
    @ViewBuilder var content: () -> Content

    @State private var open = false
    @State private var hovered = false
    @State private var flash = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(open || flash ? Color.accentColor : Color.secondary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(open || flash ? Color.accentColor.opacity(0.18) : Color.primary.opacity(hovered ? 0.12 : 0.07)))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .onHover { hovered = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                if showsTitle {
                    Text(title)
                        .font(.headline)
                        .padding([.horizontal, .top], 16)
                }
                content()
            }
        }
        .onChange(of: pulseKey) { _, _ in
            guard !reduceMotion, !open else { return }
            withAnimation(.easeOut(duration: 0.12)) { flash = true }
            withAnimation(.easeIn(duration: 0.6).delay(0.25)) { flash = false }
        }
    }
}
