import DeviceKit
import GlideModel
import SwiftUI

/// The pop-out editor for one control, shown right next to its card on the mouse drawing (Settings → Buttons).
/// Everything a button can do lives here, grouped by how you use it: press it, drag with it, scroll with it.
struct ButtonEditor: View {
    @Bindable var store: SettingsStore
    let device: PointingDevice
    let monitor: DeviceMonitor
    let live: LiveInput
    let button: ButtonsView.ButtonInfo
    let spotID: String
    var onClose: (() -> Void)?

    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var number: Int { button.number }
    private var binding: ButtonBinding { store.settings.binding(for: number) }
    private var isPressed: Bool { live.pressedButtons.contains(number) }
    private var wheel: LogitechDeviceState.Wheel? { monitor.logitech[device.id]?.wheel }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(16)
            Divider()
            // Short editors hug their content; long ones (SmartShift's) scroll inside the stage.
            ViewThatFits(in: .vertical) {
                body(of: groups)
                ScrollView { body(of: groups) }
                    .scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(width: 400)
        .background(.regularMaterial, in: shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
        .anchorPreference(key: ConnectorAnchors.self, value: .bounds) { ConnectorAnchors(panel: $0) }
        .frame(maxHeight: .infinity, alignment: .center)
        .animation(.snappy(duration: 0.22), value: binding)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3).delay(0.12)) { appeared = true }
        }
    }

    private func body(of content: some View) -> some View {
        content
            .padding(16)
            // Content settles in just after the panel slides into place.
            .opacity(appeared || reduceMotion ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 8)
    }

    private var groups: some View {
            VStack(alignment: .leading, spacing: 14) {
                // The SmartShift button is mostly about the wheel, so its feel comes first.
                if number == VirtualButton.modeShift, wheel != nil {
                    wheelFeelGroup
                }
                if number == VirtualButton.thumbTouch {
                    thumbWheelGroups
                } else {
                    pressGroup
                    dragGroup
                    scrollGroup
                }
                if spotID == "middle", wheel != nil {
                    wheelFeelGroup
                }
                if let note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            ControlIcon(id: spotID, size: 36, active: isPressed)
            VStack(alignment: .leading, spacing: 2) {
                Text(button.name).font(.headline)
                HStack(spacing: 5) {
                    Circle()
                        .fill(isPressed ? Color.accentColor : Color.secondary.opacity(0.4))
                        .frame(width: 6, height: 6)
                    Text(isPressed ? "Pressed" : "Press it on your mouse to test")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .animation(.easeOut(duration: 0.12), value: isPressed)
            }
            Spacer()
            if !binding.isEmpty {
                Button("Reset") { store.updateButton(number) { $0 = ButtonBinding(button: number) } }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help("Go back to what this button normally does")
            }
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("Close (Esc)")
                .accessibilityLabel("Close")
            }
        }
    }

    // MARK: Groups

    private var pressGroup: some View {
        EditorGroup("Press", symbol: "hand.tap") {
            ActionPicker(title: "Click", action: field(\.click), noneTitle: button.isVirtual ? "Nothing" : "Normal")
            ActionPicker(title: "Double-click", action: field(\.doubleClick), noneTitle: "Nothing extra")
            ActionPicker(title: "Hold", action: field(\.hold), noneTitle: "Nothing extra")
        }
    }

    private var dragGroup: some View {
        EditorGroup("Drag", symbol: "hand.draw") {
            EditorToggle("Click and drag for gestures", isOn: Binding(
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
                GestureCross(up: field(\.dragUp), down: field(\.dragDown), left: field(\.dragLeft), right: field(\.dragRight))
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
            EditorToggle("Hold and move to pan", isOn: Binding(
                get: { binding.dragToPan },
                set: { on in store.updateButton(number) { $0.dragToPan = on } }))
                .disabled(binding.hasGestures)
                .help(binding.hasGestures ? "Turn off gestures to use this button for panning." : "")
        }
    }

    private var scrollGroup: some View {
        EditorGroup("Scroll", symbol: "arrow.up.and.down") {
            layerRow("Hold and scroll", selection: Binding(
                get: { binding.wheelLayer },
                set: { layer in store.updateButton(number) { $0.wheelLayer = layer } }), none: "Nothing")
        }
    }

    @ViewBuilder
    private var thumbWheelGroups: some View {
        EditorGroup("Turn", symbol: "arrow.left.and.right") {
            EditorRow("Turning it") {
                Picker("Turning the thumb wheel", selection: Binding(get: { store.settings.thumbWheel }, set: { store.settings.thumbWheel = $0 })) {
                    Text("Scrolls sideways").tag(WheelLayer?.none)
                    ForEach(WheelLayer.allCases.filter { $0 != .horizontalScroll }, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
            }
        }
        EditorGroup("Touch", symbol: "hand.point.up") {
            layerRow("Thumb resting on it + main wheel", selection: Binding(
                get: { binding.wheelLayer },
                set: { layer in store.updateButton(number) { $0.wheelLayer = layer } }), none: "Nothing")
        }
    }

    private var wheelFeelGroup: some View {
        EditorGroup("Wheel feel", symbol: "dial.medium") {
            if let wheel {
                PillPicker(selection: Binding(get: { wheel.mode }, set: { mode in updateLogitech { $0.wheelMode = mode } }),
                           options: LogitechSettings.WheelMode.allCases.map { ($0, $0.shortTitle) })
                // Always shown: moving it turns SmartShift on, whatever mode the wheel is in now.
                let settings = store.settings.logitech(for: device.id)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Spins free on a flick")
                    Slider(value: Binding(
                        get: { Double(settings.smartShiftThreshold ?? LogitechWheelMath.threshold(fromAutoDisengage: wheel.autoDisengage)) },
                        set: { v in updateLogitech { $0.wheelMode = .smartShift; $0.smartShiftThreshold = Int(v.rounded()) } }), in: 1...100)
                        .accessibilityLabel("Spins free on a flick")
                    HStack {
                        Text("gentle")
                        Spacer()
                        Text("hard")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                if wheel.mode != .smartShift {
                    GroupNote(wheel.mode == .freeSpin
                              ? "The wheel is spinning freely, so it can't release on a flick right now. Pick SmartShift, move the slider, or press this button on your mouse."
                              : "The wheel always clicks right now. Pick SmartShift, or move the slider, to let it spin free on a flick.")
                }
            }
        }
    }

    // MARK: Pieces

    private var note: String? {
        switch number {
        case VirtualButton.modeShift:
            "Giving this button a click action replaces its usual job, switching the wheel between ratchet and free-spin. To keep that, pick Logitech → Switch ratchet / free-spin."
        case VirtualButton.gesture:
            "Glide takes this button over only while it has an action, and gives it back when Glide pauses or quits."
        case VirtualButton.thumbTouch:
            "The MX Master senses your thumb on the thumb wheel. Pick Zoom, for example, then rest your thumb there and scroll to zoom."
        default:
            nil
        }
    }

    private func layerRow(_ title: String, selection: Binding<WheelLayer?>, none: String) -> some View {
        EditorRow(title) {
            Picker(title, selection: selection) {
                Text(none).tag(WheelLayer?.none)
                ForEach(WheelLayer.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
        }
    }

    private func field(_ keyPath: WritableKeyPath<ButtonBinding, GlideAction?>) -> Binding<GlideAction?> {
        Binding(get: { binding[keyPath: keyPath] },
                set: { value in store.updateButton(number) { $0[keyPath: keyPath] = value } })
    }

    private func updateLogitech(_ change: (inout LogitechSettings) -> Void) {
        store.updateDevice(device.id) { device in
            var logitech = device.logitech ?? LogitechSettings()
            change(&logitech)
            device.logitech = logitech
        }
    }
}

private extension LogitechSettings.WheelMode {
    var shortTitle: String {
        switch self {
        case .smartShift: "SmartShift"
        case .freeSpin: "Free-spin"
        case .ratchet: "Ratchet"
        }
    }
}

/// One row in an editor group: the title on the left, its control hugging the right edge.
struct EditorRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: Control

    init(_ title: String, @ViewBuilder control: () -> Control) {
        self.title = title
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
            Spacer(minLength: 8)
            control
                .labelsHidden()
                .fixedSize()
        }
    }
}

/// A switch row laid out like `EditorRow`.
struct EditorToggle: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        self._isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) { Text(title) }
            .toggleStyle(SoftSwitch())
    }
}

/// A titled group inside the editor: a small heading and a softly filled card holding its rows.
struct EditorGroup<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: Content

    init(_ title: String, symbol: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .toggleStyle(SoftSwitch())
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
        }
    }
}

/// The four drag directions as a cross, each one a menu: tap a direction to pick what it does.
private struct GestureCross: View {
    let up: Binding<GlideAction?>
    let down: Binding<GlideAction?>
    let left: Binding<GlideAction?>
    let right: Binding<GlideAction?>

    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                cell(up, arrow: "arrow.up", name: "Drag up")
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            }
            GridRow {
                cell(left, arrow: "arrow.left", name: "Drag left")
                Image(systemName: "computermouse.fill")
                    .font(.title3)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                cell(right, arrow: "arrow.right", name: "Drag right")
            }
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                cell(down, arrow: "arrow.down", name: "Drag down")
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func cell(_ action: Binding<GlideAction?>, arrow: String, name: String) -> some View {
        // macOS draws a menu's label from its text and icon only, so the tile look goes on the outside.
        ActionMenu(action: action, noneTitle: "Nothing") {
            Label(action.wrappedValue?.title ?? "Nothing", systemImage: arrow)
                .labelStyle(.titleAndIcon)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .font(.caption)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(width: 112, height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(action.wrappedValue == nil ? Color.primary.opacity(0.05) : Color.accentColor.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(action.wrappedValue == nil ? Color.primary.opacity(0.08) : Color.accentColor.opacity(0.35)))
        .accessibilityLabel("\(name): \(action.wrappedValue?.title ?? "Nothing")")
    }
}

/// An SF Symbol for each kind of control, in a tinted rounded tile.
struct ControlIcon: View {
    let id: String
    var size: CGFloat = 28
    var active = false

    static func symbol(for id: String) -> String {
        switch id {
        case "left": "cursorarrow.click"
        case "right": "cursorarrow.click.2"
        case "middle": "arrow.up.and.down.circle"
        case "back": "chevron.backward"
        case "forward": "chevron.forward"
        case "gesture": "hand.draw"
        case "smartshift": "dial.medium"
        case "thumbwheel": "arrow.left.and.right"
        case "dpi": "gauge.with.dots.needle.67percent"
        default: id.hasPrefix("side") ? "square.grid.3x3" : "circle.circle"
        }
    }

    var body: some View {
        Image(systemName: Self.symbol(for: id))
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(active ? Color.white : Color.accentColor)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(active ? Color.accentColor : Color.accentColor.opacity(0.16))
            )
            .accessibilityHidden(true)
    }
}

/// A segmented choice with a highlight that slides to the picked option.
struct PillPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { option in
                let (value, title) = option
                let picked = value == selection
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) { selection = value }
                } label: {
                    Text(title)
                        .font(.callout.weight(picked ? .semibold : .regular))
                        .foregroundStyle(picked ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background {
                            if picked {
                                Capsule().fill(Color.accentColor.gradient)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                                    .shadow(color: Color.accentColor.opacity(0.4), radius: 6, y: 1)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }
}

/// A calmer switch: a dim track when off (instead of the bright system knob), the accent colour when on.
struct SoftSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) { configuration.isOn.toggle() }
        } label: {
            HStack {
                configuration.label
                Spacer(minLength: 8)
                Capsule()
                    .fill(configuration.isOn ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.14)))
                    .frame(width: 36, height: 21)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(configuration.isOn ? Color.white : Color.primary.opacity(0.55))
                            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                            .padding(2.5)
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "on" : "off")
    }
}
