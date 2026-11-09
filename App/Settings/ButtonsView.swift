import DeviceKit
import GlideModel
import HIDPP
import SwiftUI

/// Settings → Buttons (PRD F4, F5, F6): a drawing of the selected mouse at the top. Click a part, or
/// just press the real button, and its settings show below.
struct ButtonsView: View {
    @Bindable var store: SettingsStore
    let devices: DeviceMonitor
    let live: LiveInput
    @State private var selectedID: String?
    @State private var selectedButton: Int?

    private var mice: [PointingDevice] { devices.configurableDevices }
    private var selected: PointingDevice? { mice.first { $0.id == selectedID } ?? mice.first }

    var body: some View {
        Form {
            if mice.count > 1 {
                Picker("Mouse", selection: Binding(get: { selected?.id }, set: { selectedID = $0 })) {
                    ForEach(mice) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            if let device = selected {
                let buttons = Self.buttons(for: device)
                let current = buttons.first { $0.number == selectedButton } ?? buttons.first
                Section {
                    LiveMouseView(
                        layout: Self.layout(for: device),
                        live: live,
                        selected: current.flatMap { ButtonNames.controlID(for: $0.number) },
                        onSelect: { spot in
                            if let number = spot.button, buttons.contains(where: { $0.number == number }) { selectedButton = number }
                        }
                    )
                    .padding(.vertical, 6)
                    Picker("Button", selection: Binding(get: { current?.number }, set: { selectedButton = $0 })) {
                        ForEach(buttons, id: \.number) { button in
                            Text(button.name + (store.settings.binding(for: button.number).isEmpty ? "" : " •")).tag(Optional(button.number))
                        }
                    }
                } footer: {
                    Text("Left and right click are never changed. A dot means the button has actions set.")
                }
                if let current {
                    ButtonSection(store: store, button: current)
                }
                if current?.number == VirtualButton.thumbTouch || buttons.contains(where: { $0.number == VirtualButton.thumbTouch }) {
                    ThumbWheelSection(store: store)
                }
                ChordsSection(store: store, buttons: buttons.filter { $0.number != VirtualButton.thumbTouch })
            } else {
                Text("Connect a mouse to set up its buttons.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: live.lastPressed?.at) { _, _ in
            // Pressing a real button jumps to its settings.
            guard let device = selected, let pressed = live.lastPressed?.button,
                  Self.buttons(for: device).contains(where: { $0.number == pressed }) else { return }
            selectedButton = pressed
        }
    }

    struct ButtonInfo {
        let number: Int
        let name: String
        var isVirtual: Bool { VirtualButton.isVirtual(number) }
    }

    static func layout(for device: PointingDevice) -> MouseLayout {
        MouseLayout.make(template: device.entry?.template, controls: device.entry.map { Set(($0.controls ?? []).map(\.id)) })
    }

    /// The buttons Glide can remap on this mouse. Left and right are never offered. Logitech-only buttons
    /// (gesture, SmartShift, thumb wheel touch) appear when the mouse speaks HID++ and has them.
    static func buttons(for device: PointingDevice) -> [ButtonInfo] {
        let controls = device.entry?.controls ?? []
        var result = controls.compactMap { control -> ButtonInfo? in
            guard control.kind == .button, control.hardwareOnly != true, let cg = control.cgButton, cg >= 2, cg < 24 else { return nil }
            return ButtonInfo(number: cg, name: name(controlID: control.id, number: cg))
        }
        if result.isEmpty {
            // Unknown layout until setup (M5): the usual extra buttons.
            result = [2, 3, 4].map { ButtonInfo(number: $0, name: name(controlID: nil, number: $0)) }
        }
        if device.hidpp?.has(.reprogControlsV4) == true {
            for control in controls where control.kind == .button {
                guard let cid = control.hidppControlId.flatMap({ UInt16($0.dropFirst(2), radix: 16) }),
                      let number = VirtualButton.number(forControlID: cid) else { continue }
                result.append(ButtonInfo(number: number, name: ButtonNames.name(for: number)))
            }
        }
        if device.hidpp?.has(.thumbWheel) == true, controls.contains(where: { $0.kind == .wheel && $0.touch == true }) {
            result.append(ButtonInfo(number: VirtualButton.thumbTouch, name: "Thumb wheel touch"))
        }
        return result
    }

    static func name(controlID: String?, number: Int) -> String {
        switch controlID ?? "" {
        case "middle": return "Middle button (wheel click)"
        case "back": return "Back button"
        case "forward": return "Forward button"
        default:
            switch number {
            case 2: return "Middle button (wheel click)"
            case 3: return "Back button"
            case 4: return "Forward button"
            default: return "Button \(number + 1)"
            }
        }
    }
}

private struct ButtonSection: View {
    @Bindable var store: SettingsStore
    let button: ButtonsView.ButtonInfo

    private var number: Int { button.number }
    private var binding: ButtonBinding { store.settings.binding(for: number) }

    var body: some View {
        Section {
            if number == VirtualButton.thumbTouch {
                wheelLayerPicker("While your thumb rests on the thumb wheel, the main wheel does")
            } else {
                ActionPicker(title: "Click", action: field(\.click), noneTitle: button.isVirtual ? "Nothing" : "Normal")
                ActionPicker(title: "Double-click", action: field(\.doubleClick), noneTitle: "Nothing extra")
                ActionPicker(title: "Hold", action: field(\.hold), noneTitle: "Nothing extra")

                Toggle("Click and drag for gestures", isOn: Binding(
                    get: { binding.hasGestures },
                    set: { on in
                        store.updateButton(number) { b in
                            if on {
                                b.dragUp = .system(.missionControl)
                                b.dragDown = .system(.appExpose)
                                b.dragLeft = .system(.spaceLeft)
                                b.dragRight = .system(.spaceRight)
                                b.dragToPan = false
                            } else {
                                b.dragUp = nil; b.dragDown = nil; b.dragLeft = nil; b.dragRight = nil
                            }
                        }
                    }))
                if binding.hasGestures {
                    GestureCross(binding: binding)
                    ActionPicker(title: "Drag up", action: field(\.dragUp), noneTitle: "Nothing")
                    ActionPicker(title: "Drag down", action: field(\.dragDown), noneTitle: "Nothing")
                    ActionPicker(title: "Drag left", action: field(\.dragLeft), noneTitle: "Nothing")
                    ActionPicker(title: "Drag right", action: field(\.dragRight), noneTitle: "Nothing")
                }

                Toggle("Hold and move to pan", isOn: Binding(
                    get: { binding.dragToPan },
                    set: { on in store.updateButton(number) { $0.dragToPan = on } }))
                    .disabled(binding.hasGestures)
                    .help(binding.hasGestures ? "Turn off gestures to use this button for panning." : "")

                wheelLayerPicker("Hold and scroll")
            }
        } header: {
            Text(button.name)
        } footer: {
            footer
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch number {
        case VirtualButton.modeShift:
            Text("Giving this button an action replaces its usual job, switching the wheel between ratchet and free-spin. To keep that, pick Logitech → Switch ratchet / free-spin for one of its triggers.")
        case VirtualButton.gesture:
            Text("Glide takes this button over from the mouse only while it has an action, and gives it back when Glide pauses or quits.")
        case VirtualButton.thumbTouch:
            Text("The MX Master senses your thumb on the thumb wheel. For example, pick Zoom: rest your thumb there and scroll to zoom.")
        default:
            Text("Button settings apply to every mouse for now. Per-mouse and per-app profiles arrive in M6.")
        }
    }

    private func wheelLayerPicker(_ title: String) -> some View {
        Picker(title, selection: Binding(
            get: { binding.wheelLayer },
            set: { layer in store.updateButton(number) { $0.wheelLayer = layer } })) {
            Text("Nothing").tag(WheelLayer?.none)
            ForEach(WheelLayer.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
        }
    }

    private func field(_ keyPath: WritableKeyPath<ButtonBinding, GlideAction?>) -> Binding<GlideAction?> {
        Binding(get: { binding[keyPath: keyPath] },
                set: { value in store.updateButton(number) { $0[keyPath: keyPath] = value } })
    }
}

/// A small cross showing which action each drag direction triggers.
private struct GestureCross: View {
    let binding: ButtonBinding

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 6) {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                cell(binding.dragUp, arrow: "arrow.up")
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            }
            GridRow {
                cell(binding.dragLeft, arrow: "arrow.left")
                Image(systemName: "hand.point.up.left.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                cell(binding.dragRight, arrow: "arrow.right")
            }
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                cell(binding.dragDown, arrow: "arrow.down")
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Gesture directions")
    }

    private func cell(_ action: GlideAction?, arrow: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: arrow).foregroundStyle(Color.accentColor)
            Text(action?.title ?? "Nothing")
                .font(.caption)
                .foregroundStyle(action == nil ? .secondary : .primary)
                .lineLimit(1)
        }
        .frame(width: 130)
    }
}

/// What turning the thumb wheel does (PRD F3).
private struct ThumbWheelSection: View {
    @Bindable var store: SettingsStore

    var body: some View {
        Section {
            Picker("Turning the thumb wheel", selection: Binding(get: { store.settings.thumbWheel }, set: { store.settings.thumbWheel = $0 })) {
                Text("Scrolls sideways").tag(WheelLayer?.none)
                ForEach(WheelLayer.allCases.filter { $0 != .horizontalScroll }, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
        } header: {
            Text("Thumb wheel")
        }
    }
}

private struct ChordsSection: View {
    @Bindable var store: SettingsStore
    let buttons: [ButtonsView.ButtonInfo]

    var body: some View {
        Section {
            ForEach(store.settings.chords.indices, id: \.self) { index in
                let chord = store.settings.chords[index]
                HStack {
                    Text(chord.buttons.sorted().map { number in buttons.first { $0.number == number }?.name ?? ButtonNames.name(for: number) }
                        .joined(separator: " + "))
                    Spacer()
                    ActionPicker(title: "", action: Binding(
                        get: { chord.action },
                        set: { value in
                            if let value { store.settings.chords[index].action = value } else { store.settings.chords.remove(at: index) }
                        }), noneTitle: "Remove")
                }
            }
            if buttons.count >= 2 {
                Menu("Add chord") {
                    ForEach(pairs, id: \.0) { pair in
                        Button("\(pair.1.name) + \(pair.2.name)") {
                            store.settings.chords.append(ChordBinding(pair.1.number, pair.2.number, action: .system(.missionControl)))
                        }
                    }
                }
            }
        } header: {
            Text("Chords (two buttons together)")
        }
    }

    private var pairs: [(String, ButtonsView.ButtonInfo, ButtonsView.ButtonInfo)] {
        var result: [(String, ButtonsView.ButtonInfo, ButtonsView.ButtonInfo)] = []
        for (i, a) in buttons.enumerated() {
            for b in buttons[(i + 1)...] where !store.settings.chords.contains(where: { $0.buttons == [a.number, b.number] }) {
                result.append(("\(a.number)-\(b.number)", a, b))
            }
        }
        return result
    }
}
