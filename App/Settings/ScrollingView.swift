#if DEBUG
import DeviceKit
import GlyoModel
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

    @State private var tab: Tab = {
        #if DEBUG
        // Developer shortcut: `-GlyoOpenPlayground Compare` (or another surface) opens straight on it.
        if UserDefaults.standard.string(forKey: "GlyoOpenPlayground") != nil { return .playground }
        #endif
        return .feel
    }()

    private var tabPicker: some View {
        PillPicker(selection: $tab, options: Tab.allCases.map { ($0, $0.rawValue) })
            .frame(width: 240)
    }

    var body: some View {
        switch tab {
        case .feel:
            SettingsPage("Scrolling", subtitle: "How your mouse wheel feels. Changes apply right away.") {
                HStack(spacing: 10) {
                    ProfileScopeBar(store: store)
                    tabPicker
                }
            } content: {
                ProfileEditingBanner(store: store)
                FeelSettings(store: store, devices: devices)
            }
        case .playground:
            VStack(spacing: 12) {
                PageHeader("Scrolling", subtitle: "Try your settings on a long list or a canvas.") { tabPicker }
                    .padding([.horizontal, .top], 22)
                PlaygroundView(store: store, recorder: recorder)
            }
        }
    }
}

private struct FeelSettings: View {
    @Bindable var store: SettingsStore
    let devices: DeviceMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            presets
            curveGroup
            EditorGroup("Hold a key while scrolling", symbol: "command") {
                modifierPicker("Precision (smaller steps)", \.precision)
                modifierPicker("Turbo (bigger steps)", \.turbo)
                modifierPicker("Scroll horizontally", \.horizontal)
                GroupNote("The key is only used by Glyo while you scroll, so apps don't also react to it.")
            }
            perMouseGroup
        }
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Feel", systemImage: "sparkles")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: ScrollPreset.allCases.count), spacing: 10) {
                ForEach(ScrollPreset.allCases) { preset in
                    PresetCard(preset: preset, isSelected: store.scrolling.preset == preset,
                               isTuned: store.scrolling.preset == preset && !store.scrolling.matchesPreset) {
                        withAnimation(motion(.snappy(duration: 0.25))) { store.choose(preset) }
                    }
                }
            }
        }
    }

    private var curveGroup: some View {
        EditorGroup("Curve", symbol: "chart.xyaxis.line") {
            CurvePreview(parameters: ScrollParameters.from(store.scrolling.tuning))
                .frame(height: 150)
                .accessibilityLabel("Acceleration curve")
                .accessibilityValue(curveDescription)
            Divider()
            slider("Speed", value: \.speed, range: ScrollTuning.speedRange,
                   help: "How far one gentle click of the wheel moves.")
            slider("Acceleration", value: \.acceleration, range: ScrollTuning.accelerationRange,
                   help: "How much faster spinning covers more ground.")
            EditorToggle("Glide after scrolling", isOn: tuningBinding(\.momentum))
            if store.scrolling.tuning.momentum {
                slider("Glide length", value: \.glide, range: ScrollTuning.glideRange,
                       help: "How long the page keeps moving after a quick scroll.")
                    .transition(.opacity.combined(with: .move(edge: .top)))
                EditorRow("Slow-down") {
                    PillPicker(selection: Binding(get: { store.scrolling.glideCurve }, set: { store.scrolling.glideCurve = $0 }),
                               options: GlideCurve.allCases.map { ($0, $0.displayName) })
                        .frame(width: 200)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Slow-down")
                }
                GroupNote("\(store.scrolling.glideCurve.summary) Not sure? Playground → Compare lets you try both without knowing which is which.")
            }
            if !store.scrolling.matchesPreset {
                Button {
                    withAnimation(motion(.snappy)) { store.choose(store.scrolling.preset) }
                } label: {
                    Label("Reset to \(store.scrolling.preset.displayName)", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
            }
        }
        .animation(motion(.snappy(duration: 0.25)), value: store.scrolling.tuning.momentum)
    }

    private var perMouseGroup: some View {
        EditorGroup("Per mouse", symbol: "computermouse") {
            let mice = devices.configurableDevices
            if mice.isEmpty {
                Text("No mouse connected.").foregroundStyle(.secondary)
            }
            ForEach(Array(mice.enumerated()), id: \.element.id) { index, device in
                if index > 0 { Divider() }
                DeviceScrollRow(device: device, store: store)
            }
            GroupNote("Trackpads and the Magic Mouse already scroll natively, so Glyo leaves them alone. Reverse works independently of the system's natural scrolling setting.")
            Divider()
            EditorToggle("Thumb wheel seeks in videos", isOn: Binding(
                get: { store.settings.mediaSeek }, set: { store.settings.mediaSeek = $0 }))
            GroupNote("While a video is open in YouTube, Netflix, Hotstar, Prime Video or IINA, the horizontal wheel jumps back and forward (← →). On their browse and search pages, and everywhere else, it scrolls sideways as usual.")
            EditorToggle("Wheel turns the volume over a video", isOn: Binding(
                get: { store.settings.mediaVolume }, set: { store.settings.mediaVolume = $0 }))
            GroupNote("With the pointer over a playing video in the browser, scrolling up and down changes the volume. Move off the video and the page scrolls as usual.")
            if store.settings.mediaVolume {
                EditorToggle("Finish scrolling the page first", isOn: Binding(
                    get: { store.settings.mediaVolumeWaits }, set: { store.settings.mediaVolumeWaits = $0 }))
                GroupNote("If a video slides under the pointer while you scroll, the page keeps scrolling. Pause for a moment, or move the pointer, and the wheel turns the volume.")
            }
            AddressPermissionRow()
        }
    }

    private func modifierPicker(_ title: String, _ keyPath: WritableKeyPath<ScrollModifiers, ScrollModifierKey?>) -> some View {
        EditorRow(title) { Picker(title, selection: Binding(
            get: { store.scrolling.modifiers[keyPath: keyPath] },
            set: { key in
                var modifiers = store.scrolling.modifiers
                // One key, one layer: taking a key away from another layer.
                for other in [\ScrollModifiers.precision, \.turbo, \.horizontal] where other != keyPath && modifiers[keyPath: other] == key && key != nil {
                    modifiers[keyPath: other] = nil
                }
                modifiers[keyPath: keyPath] = key
                store.scrolling.modifiers = modifiers
            })) {
            Text("None").tag(ScrollModifierKey?.none)
            ForEach(ScrollModifierKey.allCases, id: \.self) { Text($0.symbol).tag(Optional($0)) }
        } }
    }

    private var curveDescription: String {
        let p = ScrollParameters.from(store.scrolling.tuning)
        return String(format: "A slow click moves %.0f points, fast spinning up to %.0f points per click.", p.baseDistance, p.distancePerTick(atRate: 40))
    }

    private func tuningBinding<T>(_ keyPath: WritableKeyPath<ScrollTuning, T>) -> Binding<T> {
        Binding(get: { store.scrolling.tuning[keyPath: keyPath] },
                set: { value in store.update { $0[keyPath: keyPath] = value } })
    }

    private func slider(_ title: String, value: WritableKeyPath<ScrollTuning, Double>, range: ClosedRange<Double>, help: String) -> some View {
        let current = store.scrolling.tuning[keyPath: value]
        let fraction = (current - range.lowerBound) / max(range.upperBound - range.lowerBound, 0.0001)
        let percent = Int((fraction * 100).rounded())
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(percent)%")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            Slider(value: tuningBinding(value), in: range)
                .accessibilityLabel(title)
                .accessibilityValue("\(percent) percent")
            Text(help).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct DeviceScrollRow: View {
    let device: PointingDevice
    @Bindable var store: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "computermouse.fill")
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor.opacity(0.15)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.displayName(device)).font(.callout.weight(.semibold))
                    Text(summary).font(.caption).foregroundStyle(.secondary)
                }
            }
            EditorToggle("Smooth scrolling", isOn: binding(\.smoothScrolling))
            EditorToggle("Reverse vertical", isOn: binding(\.reverseVertical))
            EditorToggle("Reverse horizontal (thumb wheel)", isOn: binding(\.reverseHorizontal))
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
            let maxDistance = max(parameters.distancePerTick(atRate: maxRate), parameters.baseDistance) * 1.3
            var path = Path()
            for step in 0...60 {
                let rate = Double(step) / 60 * maxRate
                let point = CGPoint(x: size.width * rate / maxRate,
                                    y: size.height * (1 - parameters.distancePerTick(atRate: rate) / maxDistance))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            var area = path
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(Gradient(colors: [Color.accentColor.opacity(0.3), Color.accentColor.opacity(0.02)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            for i in 1...3 {
                let y = size.height * CGFloat(i) / 4
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) },
                               with: .color(.primary.opacity(0.06)), lineWidth: 1)
            }
            context.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            context.draw(Text("slow").font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: 18, y: size.height - 8))
            context.draw(Text("fast spin").font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: size.width - 30, y: size.height - 8))
            context.draw(Text("distance per click").font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: 52, y: 8))
        }
        .padding(.vertical, 4)
    }
}

/// One scrolling preset as a selectable card.
private struct PresetCard: View {
    let preset: ScrollPreset
    let isSelected: Bool
    /// Picked, then fine-tuned with the sliders.
    let isTuned: Bool
    let choose: () -> Void
    @State private var hovered = false

    private var symbol: String {
        switch preset {
        case .precise: "scope"
        case .natural: "hand.draw"
        case .fast: "hare"
        case .noGlide: "pause.circle"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.accentColor.opacity(0.15))))
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.accentColor)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text(preset.displayName + (isTuned ? " · tuned" : "")).font(.callout.weight(.semibold))
                Text(preset.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3, reservesSpace: true)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(hovered ? 0.07 : 0.045)))
            .overlay(shape.strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 1))
            .shadow(color: isSelected ? Color.accentColor.opacity(0.3) : .clear, radius: 10, y: 2)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(motion(.snappy(duration: 0.18)), value: hovered)
        .accessibilityLabel("\(preset.displayName): \(preset.summary)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Telling a player page from a browse page needs the tab's address, which macOS only lets Glyo read once you
/// allow it for that browser. Shows an Allow button for each open browser that hasn't been asked yet.
private struct AddressPermissionRow: View {
    @State private var waiting: [String] = []
    @State private var refresh = 0

    private var browsers: [NSRunningApplication] {
        _ = refresh
        return NSWorkspace.shared.runningApplications.filter { app in
            guard let id = app.bundleIdentifier, BrowserTabs.supports(id) else { return false }
            return BrowserTabs.permission(id) != .granted
        }
    }

    var body: some View {
        ForEach(browsers, id: \.processIdentifier) { app in
            let id = app.bundleIdentifier ?? ""
            let name = app.localizedName ?? "the browser"
            HStack(spacing: 10) {
                Text(BrowserTabs.permission(id) == .denied
                     ? "\(name) isn't allowed, so Glyo goes by the page title there and seeks on browse pages too. Allow it in System Settings → Privacy & Security → Automation → Glyo."
                     : "Allow Glyo to read \(name)'s page address, so it seeks only on player pages.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if BrowserTabs.permission(id) == .notAsked {
                    Button(waiting.contains(id) ? "Asking…" : "Allow \(name)") {
                        waiting.append(id)
                        BrowserTabs.requestPermission(id) { _ in
                            waiting.removeAll { $0 == id }
                            refresh += 1
                            (NSApp.delegate as? AppDelegate)?.mediaContext.refresh()
                        }
                    }
                    .disabled(waiting.contains(id))
                }
            }
        }
    }
}
#endif
