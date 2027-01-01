#if DEBUG
import DeviceKit
import GlyoModel
import HIDPP
import SwiftUI

/// Settings → Buttons (PRD F4, F5, F6): the selected mouse, big, with a card for every control. Click a
/// card or ring, or just press the real button, and its editor pops out right next to it.
struct ButtonsView: View {
    @Bindable var store: SettingsStore
    let devices: DeviceMonitor
    let live: LiveInput
    @State private var selectedID: String?
    /// The button whose editor is open.
    @State private var editingButton: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var mice: [PointingDevice] { devices.configurableDevices }
    private var selected: PointingDevice? { mice.first { $0.id == selectedID } ?? mice.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let device = selected {
                    let buttons = Self.buttons(for: device)
                    header(device)
                    ProfileEditingBanner(store: store)
                    stage(device, buttons: buttons)
                    ChordsCard(store: store, buttons: buttons.filter { $0.number != VirtualButton.thumbTouch })
                } else {
                    ContentUnavailableView("No mouse connected", systemImage: "computermouse",
                                           description: Text("Connect a mouse to set up its buttons."))
                        .frame(maxWidth: .infinity, minHeight: 400)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 22)
        }
        .onChange(of: live.lastPressed?.at) { _, _ in
            // Pressing a real button opens its editor.
            guard let device = selected, let pressed = live.lastPressed?.button,
                  Self.buttons(for: device).contains(where: { $0.number == pressed }) else { return }
            editingButton = pressed
        }
        .onChange(of: selectedID) { _, _ in editingButton = nil }
        .task {
            // Developer shortcut: `-GlyoOpenButton 25` opens that button's editor once the page has laid out.
            #if DEBUG
            let number = UserDefaults.standard.integer(forKey: "GlyoOpenButton")
            #else
            let number = 0
            #endif
            guard number > 0 else { return }
            try? await Task.sleep(for: .milliseconds(400))
            editingButton = number
        }
    }

    private func header(_ device: PointingDevice) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(store.displayName(device))
                    .font(.title2.weight(.semibold))
                Text("Click a button on the drawing, or press it on your mouse, to change what it does.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            ProfileScopeBar(store: store)
            if mice.count > 1 {
                Picker("Mouse", selection: Binding(get: { selected?.id }, set: { selectedID = $0 })) {
                    ForEach(mice) { Text(store.displayName($0)).tag(Optional($0.id)) }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    private func stage(_ device: PointingDevice, buttons: [ButtonInfo]) -> some View {
        let editingID = editingButton.flatMap { DeviceDiagram.controlID(forButton: $0, device: device) }
        let info = editingButton.flatMap { number in buttons.first { $0.number == number } }
        // Opening a button fades the cards out, slides the mouse aside and docks the editor next to it,
        // so the drawing stays in view while you edit. Its rings stay clickable to switch buttons.
        return HStack(spacing: 0) {
            LiveCalloutView(
                device: device, store: store, live: live,
                selected: editingID,
                onSelectButton: { number in editingButton = (editingButton == number ? nil : number) },
                selectableButtons: Set(buttons.map(\.number)),
                showsCards: info == nil
            )
            .padding(.vertical, 22)
            .padding(.horizontal, 6)
            if let info, let editingID {
                ButtonEditor(store: store, device: device, monitor: devices, live: live, button: info, spotID: editingID,
                             onClose: { editingButton = nil })
                    .id(info.number)
                    .padding(10)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .move(edge: .trailing).combined(with: .opacity)))
            }
        }
        .frame(height: 580)
        .overlayPreferenceValue(ConnectorAnchors.self) { anchors in
            if info != nil {
                EditorConnector(anchors: anchors, key: editingButton)
            }
        }
        .background(StageBackground())
        .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85), value: editingButton)
        .onExitCommand { editingButton = nil }
    }

    struct ButtonInfo {
        let number: Int
        let name: String
        var isVirtual: Bool { VirtualButton.isVirtual(number) }
    }

    /// The buttons Glyo can remap on this mouse. Left and right are never offered. Logitech-only buttons
    /// (gesture, SmartShift, thumb wheel touch) appear when the mouse speaks HID++ and has them.
    static func buttons(for device: PointingDevice) -> [ButtonInfo] {
        let controls = device.entry?.controls ?? []
        var result = controls.compactMap { control -> ButtonInfo? in
            guard control.kind == .button, control.hardwareOnly != true, let cg = control.cgButton, cg >= 2,
                  cg < 24 || control.keyCode != nil else { return nil }
            let base = control.label ?? name(controlID: control.id, number: cg)
            return ButtonInfo(number: cg, name: control.keyCode.map { "\(base) (sends \(KeyNames.name(keyCode: $0)))" } ?? base)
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
            result.append(ButtonInfo(number: VirtualButton.thumbTouch, name: "Thumb wheel"))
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

/// The soft stage the mouse sits on: a rounded panel with a faint glow behind the drawing.
private struct StageBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        shape
            .fill(Color.primary.opacity(scheme == .dark ? 0.035 : 0.025))
            .overlay(
                RadialGradient(colors: [Color.accentColor.opacity(scheme == .dark ? 0.14 : 0.08), .clear],
                               center: .center, startRadius: 10, endRadius: 360)
                    .clipShape(shape)
            )
            .overlay(shape.strokeBorder(Color.primary.opacity(0.07)))
    }
}

/// Two buttons pressed together (PRD F5), as a card under the mouse.
private struct ChordsCard: View {
    @Bindable var store: SettingsStore
    let buttons: [ButtonsView.ButtonInfo]

    var body: some View {
        EditorGroup("Chords · two buttons together", symbol: "rectangle.and.hand.point.up.left") {
            if store.chords.isEmpty {
                Text("Press two buttons at once to trigger an action, for example Back + Forward for Mission Control.")
                    .foregroundStyle(.secondary)
            }
            ForEach(store.chords.indices, id: \.self) { index in
                let chord = store.chords[index]
                HStack {
                    Text(chord.buttons.sorted().map { number in buttons.first { $0.number == number }?.name ?? ButtonNames.name(for: number) }
                        .joined(separator: " + "))
                    Spacer()
                    ActionMenu(action: Binding(
                        get: { chord.action },
                        set: { value in
                            if let value { store.chords[index].action = value } else { store.chords.remove(at: index) }
                        }), noneTitle: "Remove") {
                        Text(chord.action.title)
                    }
                    .fixedSize()
                }
                if index < store.chords.count - 1 { Divider() }
            }
            if buttons.count >= 2 {
                Menu {
                    ForEach(pairs, id: \.0) { pair in
                        Button("\(pair.1.name) + \(pair.2.name)") {
                            store.chords.append(ChordBinding(pair.1.number, pair.2.number, action: .system(.missionControl)))
                        }
                    }
                } label: {
                    Label("Add chord", systemImage: "plus")
                }
                .fixedSize()
                .disabled(pairs.isEmpty)
            }
        }
    }

    private var pairs: [(String, ButtonsView.ButtonInfo, ButtonsView.ButtonInfo)] {
        var result: [(String, ButtonsView.ButtonInfo, ButtonsView.ButtonInfo)] = []
        for (i, a) in buttons.enumerated() {
            for b in buttons[(i + 1)...] where !store.chords.contains(where: { $0.buttons == [a.number, b.number] }) {
                result.append(("\(a.number)-\(b.number)", a, b))
            }
        }
        return result
    }
}
#endif
