import DeviceKit
import GlideModel
import SwiftUI

/// Settings → Buttons (PRD F4, F5, F6): only the buttons the selected mouse actually has.
struct ButtonsView: View {
    @Bindable var store: SettingsStore
    let devices: DeviceMonitor
    @State private var selectedID: String?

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
                ForEach(Self.buttons(for: device), id: \.number) { button in
                    ButtonSection(store: store, number: button.number, name: button.name)
                }
                if let hidppOnly = Self.hidppButtons(for: device), !hidppOnly.isEmpty {
                    Section {
                        Text("\(hidppOnly.joined(separator: ", ")): these need Logitech's own protocol and arrive in M4.")
                            .foregroundStyle(.secondary)
                    }
                }
                ChordsSection(store: store, buttons: Self.buttons(for: device))
            } else {
                Text("Connect a mouse to set up its buttons.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    struct ButtonInfo { let number: Int; let name: String }

    /// The buttons Glide can remap on this mouse. Left and right are never offered.
    static func buttons(for device: PointingDevice) -> [ButtonInfo] {
        let controls = device.entry?.controls ?? []
        let mapped = controls.compactMap { control -> ButtonInfo? in
            guard control.kind == .button, control.hardwareOnly != true, let cg = control.cgButton, cg >= 2 else { return nil }
            return ButtonInfo(number: cg, name: Self.name(controlID: control.id, number: cg))
        }
        if !mapped.isEmpty { return mapped }
        // Unknown layout until setup (M5): the usual extra buttons.
        return [2, 3, 4].map { ButtonInfo(number: $0, name: Self.name(controlID: nil, number: $0)) }
    }

    static func hidppButtons(for device: PointingDevice) -> [String]? {
        device.entry?.controls?.filter { $0.kind == .button && $0.hidppControlId != nil }.map { $0.id.capitalized }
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
    let number: Int
    let name: String

    private var binding: ButtonBinding { store.settings.binding(for: number) }

    var body: some View {
        Section {
            ActionPicker(title: "Click", action: field(\.click))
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

            Picker("Hold and scroll", selection: Binding(
                get: { binding.wheelLayer },
                set: { layer in store.updateButton(number) { $0.wheelLayer = layer } })) {
                Text("Nothing").tag(WheelLayer?.none)
                ForEach(WheelLayer.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
        } header: {
            Text(name)
        } footer: {
            if number == 3 {
                Text("Button settings apply to every mouse for now. Per-mouse and per-app profiles arrive in M6.")
            }
        }
    }

    private func field(_ keyPath: WritableKeyPath<ButtonBinding, GlideAction?>) -> Binding<GlideAction?> {
        Binding(get: { binding[keyPath: keyPath] },
                set: { value in store.updateButton(number) { $0[keyPath: keyPath] = value } })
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
                    Text(chord.buttons.sorted().map { number in buttons.first { $0.number == number }?.name ?? "Button \(number + 1)" }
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
