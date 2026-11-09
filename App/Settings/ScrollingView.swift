import DeviceKit
import GlideModel
import SwiftUI

/// Settings → Scrolling: presets, the editable curve, per-mouse options and the Feel playground (PRD F2, F9).
struct ScrollingView: View {
    @Bindable var store: SettingsStore
    let devices: DeviceMonitor
    let recorder: ReferenceRecorder

    enum Tab: String, CaseIterable, Identifiable {
        case feel = "Feel"
        case playground = "Playground"
        var id: Self { self }
    }

    @State private var tab: Tab = .feel

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 260)
            .padding(.vertical, 10)

            switch tab {
            case .feel: FeelSettings(store: store, devices: devices)
            case .playground: PlaygroundView(store: store, recorder: recorder)
            }
        }
    }
}

private struct FeelSettings: View {
    @Bindable var store: SettingsStore
    let devices: DeviceMonitor

    var body: some View {
        Form {
            Section("Feel") {
                Picker("Preset", selection: Binding(get: { store.settings.scrolling.preset }, set: { store.choose($0) })) {
                    ForEach(ScrollPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                Text(store.settings.scrolling.preset.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                slider("Speed", value: \.speed, range: ScrollTuning.speedRange,
                       help: "How far one gentle click of the wheel moves.")
                slider("Acceleration", value: \.acceleration, range: ScrollTuning.accelerationRange,
                       help: "How much faster spinning covers more ground.")
                Toggle("Glide after scrolling", isOn: tuningBinding(\.momentum))
                if store.settings.scrolling.tuning.momentum {
                    slider("Glide length", value: \.glide, range: ScrollTuning.glideRange,
                           help: "How long the page keeps moving after a quick scroll.")
                }
                CurvePreview(parameters: ScrollParameters.from(store.settings.scrolling.tuning))
                    .frame(height: 120)
                    .accessibilityLabel("Acceleration curve")
                    .accessibilityValue(curveDescription)
                if !store.settings.scrolling.matchesPreset {
                    Button("Reset to \(store.settings.scrolling.preset.displayName)") {
                        store.choose(store.settings.scrolling.preset)
                    }
                }
            } header: {
                Text("Curve")
            } footer: {
                Text("Changes apply right away. Try them in the Playground tab.")
            }

            Section {
                modifierPicker("Precision (smaller steps)", \.precision)
                modifierPicker("Turbo (bigger steps)", \.turbo)
                modifierPicker("Scroll horizontally", \.horizontal)
            } header: {
                Text("Hold a key while scrolling")
            } footer: {
                Text("The key is only used by Glide while you scroll, so apps don't also react to it.")
            }

            Section {
                let mice = devices.configurableDevices
                if mice.isEmpty {
                    Text("No mouse connected.").foregroundStyle(.secondary)
                }
                ForEach(mice) { device in
                    DeviceScrollRow(device: device, store: store)
                }
            } header: {
                Text("Per mouse")
            } footer: {
                Text("Trackpads and the Magic Mouse already scroll natively, so Glide leaves them alone. Reverse works independently of the system's natural scrolling setting.")
            }
        }
        .formStyle(.grouped)
    }

    private func modifierPicker(_ title: String, _ keyPath: WritableKeyPath<ScrollModifiers, ScrollModifierKey?>) -> some View {
        Picker(title, selection: Binding(
            get: { store.settings.scrolling.modifiers[keyPath: keyPath] },
            set: { key in
                var modifiers = store.settings.scrolling.modifiers
                // One key, one layer: taking a key away from another layer.
                for other in [\ScrollModifiers.precision, \.turbo, \.horizontal] where other != keyPath && modifiers[keyPath: other] == key && key != nil {
                    modifiers[keyPath: other] = nil
                }
                modifiers[keyPath: keyPath] = key
                store.settings.scrolling.modifiers = modifiers
            })) {
            Text("None").tag(ScrollModifierKey?.none)
            ForEach(ScrollModifierKey.allCases, id: \.self) { Text($0.symbol).tag(Optional($0)) }
        }
    }

    private var curveDescription: String {
        let p = ScrollParameters.from(store.settings.scrolling.tuning)
        return String(format: "A slow click moves %.0f points, fast spinning up to %.0f points per click.", p.baseDistance, p.distancePerTick(atRate: 40))
    }

    private func tuningBinding<T>(_ keyPath: WritableKeyPath<ScrollTuning, T>) -> Binding<T> {
        Binding(get: { store.settings.scrolling.tuning[keyPath: keyPath] },
                set: { value in store.update { $0[keyPath: keyPath] = value } })
    }

    private func slider(_ title: String, value: WritableKeyPath<ScrollTuning, Double>, range: ClosedRange<Double>, help: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(title) {
                Slider(value: tuningBinding(value), in: range)
                    .frame(minWidth: 220)
                    .accessibilityValue(String(format: "%.0f percent", store.settings.scrolling.tuning[keyPath: value] * 100))
            }
            Text(help).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct DeviceScrollRow: View {
    let device: PointingDevice
    @Bindable var store: SettingsStore

    var body: some View {
        DisclosureGroup {
            Toggle("Smooth scrolling", isOn: binding(\.smoothScrolling))
            Toggle("Reverse vertical", isOn: binding(\.reverseVertical))
            Toggle("Reverse horizontal (thumb wheel)", isOn: binding(\.reverseHorizontal))
        } label: {
            LabeledContent(device.name) {
                Text(summary).foregroundStyle(.secondary)
            }
        }
    }

    private var summary: String {
        let s = store.deviceSettings(device.id)
        var parts = [s.smoothScrolling ? "Smooth" : "Unchanged"]
        if s.reverseVertical { parts.append("reversed") }
        if s.reverseHorizontal { parts.append("horizontal reversed") }
        return parts.joined(separator: ", ")
    }

    private func binding(_ keyPath: WritableKeyPath<DeviceScrollSettings, Bool>) -> Binding<Bool> {
        Binding(get: { store.deviceSettings(device.id)[keyPath: keyPath] },
                set: { value in store.updateDevice(device.id) { $0[keyPath: keyPath] = value } })
    }
}

/// The acceleration curve: points moved per wheel click as the wheel spins faster.
private struct CurvePreview: View {
    let parameters: ScrollParameters

    var body: some View {
        Canvas { context, size in
            let maxRate = 60.0
            let maxDistance = max(parameters.distancePerTick(atRate: maxRate), parameters.baseDistance) * 1.1
            var path = Path()
            for step in 0...60 {
                let rate = Double(step) / 60 * maxRate
                let point = CGPoint(x: size.width * rate / maxRate,
                                    y: size.height * (1 - parameters.distancePerTick(atRate: rate) / maxDistance))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(.accentColor), lineWidth: 2)
            context.draw(Text("slow").font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: 18, y: size.height - 8))
            context.draw(Text("fast spin").font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: size.width - 30, y: size.height - 8))
            context.draw(Text("distance per click").font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: 52, y: 8))
        }
        .padding(.vertical, 4)
    }
}
