#if DEBUG
import DeviceKit
import GlyoModel
import SwiftUI

/// Settings → Action Ring (M6): which button opens it, a large live preview (click a bubble to edit it,
/// drag bubbles to swap them), and an editor docked beside the preview. Follows the profile switcher, so
/// an app profile can have its own ring.
struct RingPageView: View {
    @Bindable var store: SettingsStore
    let devices: DeviceMonitor
    @State private var preview = RingModel(config: .default)
    @State private var selected: Int?

    var body: some View {
        SettingsPage("Action Ring", subtitle: "Actions that float around the pointer. Hold a button, flick or move toward one, and let go.") {
            ProfileScopeBar(store: store)
        } content: {
            ProfileEditingBanner(store: store)
            OpenWithCard(store: store, devices: devices)
            stage
            AppsCard(store: store)
            ringCard
            tipsCard
        }
        .onAppear { preview.load(store.ring); preview.visible = true }
        .onChange(of: store.ring) { _, ring in
            preview.load(ring)
            preview.highlighted = selected
            preview.visible = true
        }
        .onChange(of: store.editingProfileID) { _, _ in selected = nil }
    }

    // MARK: Preview and slot editor

    private var stage: some View {
        HStack(alignment: .center, spacing: 0) {
            RingView(model: preview,
                     onSlot: { i in select(i) },
                     onCenter: { select(nil) },
                     onSwap: { from, to in swap(from, to) })
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            if let selected, store.ring.slots.indices.contains(selected) {
                SlotEditor(store: store, index: selected, onClose: { select(nil) })
                    .id(selected)
                    .padding(10)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(minHeight: 440)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(RadialGradient(colors: [Color.accentColor.opacity(0.12), Color.primary.opacity(0.03)],
                                     center: .center, startRadius: 20, endRadius: 420))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
        )
        .animation(motion(.spring(response: 0.42, dampingFraction: 0.85)), value: selected)
    }

    private func select(_ i: Int?) {
        selected = (selected == i) ? nil : i
        preview.highlighted = selected
    }

    private func swap(_ a: Int, _ b: Int) {
        var ring = store.ring
        guard ring.slots.indices.contains(a), ring.slots.indices.contains(b) else { return }
        ring.slots.swapAt(a, b)
        store.ring = ring
        selected = b
        preview.highlighted = b
    }

    // MARK: Ring settings

    private var ringCard: some View {
        EditorGroup("Ring", symbol: "circle.circle") {
            HStack {
                Text("Actions")
                Spacer()
                Text("\(store.ring.slots.count)").monospacedDigit().foregroundStyle(.secondary)
                Stepper("Actions", value: Binding(get: { store.ring.slots.count }, set: { setCount($0) }),
                        in: ActionRingConfig.slotRange)
                    .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Size")
                PillPicker(selection: Binding(get: { store.ring.size }, set: { store.ring.size = $0 }),
                           options: ActionRingConfig.Size.allCases.map { ($0, $0.rawValue.capitalized) })
            }
            EditorToggle("Open on what's under the pointer first", isOn: Binding(
                get: { store.ring.contextFirst }, set: { store.ring.contextFirst = $0 }))
            GroupNote("Point at text you selected, or at a link, and the ring opens on Copy, Search, Translate and Define for it. Back shows your usual ring.")
            HStack {
                Button {
                    (NSApp.delegate as? AppDelegate)?.ring.open(store.ring, at: NSPoint(x: NSScreen.main?.frame.midX ?? 600,
                                                                                       y: NSScreen.main?.frame.midY ?? 400), revealNow: true)
                } label: {
                    Label("Try It", systemImage: "play.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                if store.editingProfile != nil, store.editingProfile?.ring != nil {
                    Button("Use the Global Ring") { store.ring = store.settings.ring }
                        .buttonStyle(.borderless)
                }
                Spacer()
                Button("Reset to Default") { store.ring = ActionRingConfig.default.seedingApps(RingApps.suggested()) }
                    .buttonStyle(.borderless)
            }
        }
    }

    private var tipsCard: some View {
        EditorGroup("Tips", symbol: "sparkles") {
            tip("hand.point.up.left", "Flick", "Hold the button, flick toward an action and let go. It runs right away, and the ring never even appears.")
            tip("app.badge", "Apps", "Let go on an app to open it. Rest on it, or keep moving past it, and it fans out: video tabs (YouTube, Netflix), its windows, recent files and New Window. Keep moving outward to pick one.")
            tip("ellipsis.circle", "More", "Groups fan out the same way. Move back toward the middle to fold a fan away.")
            tip("computermouse", "Scroll", "With the ring open, scroll over Volume, Brightness, a track or a Space to turn it like a dial. Anywhere else, scrolling moves the highlight, inside an open fan too.")
            tip("escape", "Cancel", "Let go in the middle, or press Esc.")
        }
    }

    private func tip(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.semibold))
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func setCount(_ n: Int) {
        var ring = store.ring
        if n > ring.slots.count {
            ring.slots += Array(repeating: nil, count: n - ring.slots.count)
        } else {
            ring.slots = Array(ring.slots.prefix(n))
        }
        store.ring = ring
        if let s = selected, s >= n { select(nil) }
    }
}

/// The apps on the ring, with Add App (Ashik, Nov 13: "I should have a way to add more apps"). A new app takes
/// an empty bubble, then a new bubble, then a place inside a group, so the bubbles you know never move.
private struct AppsCard: View {
    @Bindable var store: SettingsStore
    @State private var note: String?

    private var apps: [String] { store.ring.appPaths }

    /// Open apps that aren't on the ring yet, for the Add App menu.
    private var runningApps: [NSRunningApplication] {
        let onRing = Set(apps.map { URL(fileURLWithPath: $0).standardizedFileURL.path })
        let me = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != me }
            .filter { app in
                guard let path = app.bundleURL?.standardizedFileURL.path else { return false }
                return !onRing.contains(path) && seen.insert(path).inserted
            }
            .sorted { ($0.localizedName ?? "") .localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    var body: some View {
        EditorGroup("Apps", symbol: "app.badge") {
            if apps.isEmpty {
                GroupNote("No apps on the ring yet. Add one: let go on it to open it, or rest on it to see its windows, video tabs and New Window.")
            } else {
                FlowRow(spacing: 8) {
                    ForEach(apps, id: \.self) { path in chip(path) }
                }
            }
            HStack(spacing: 12) {
                Menu {
                    ForEach(runningApps, id: \.processIdentifier) { app in
                        Button {
                            if let path = app.bundleURL?.path { add(path) }
                        } label: {
                            Label {
                                Text(app.localizedName ?? "App")
                            } icon: {
                                Image(nsImage: Self.small(app.icon ?? NSWorkspace.shared.icon(for: .application)))
                            }
                        }
                    }
                    if !runningApps.isEmpty { Divider() }
                    Button("Choose from Applications…") { chooseApp() }
                } label: {
                    Label("Add App", systemImage: "plus")
                }
                .fixedSize()
                if let note {
                    Text(note).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
    }

    private func chip(_ path: String) -> some View {
        HStack(spacing: 6) {
            Image(nsImage: Self.small(NSWorkspace.shared.icon(forFile: path)))
            Text(RingItem.appName(path)).font(.callout)
            Button {
                store.ring = store.ring.removingApp(path)
                note = nil
            } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(RingItem.appName(path))")
        }
        .padding(.leading, 6).padding(.trailing, 10).padding(.vertical, 5)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }

    private func add(_ path: String) {
        let result = store.ring.addingApp(path)
        let name = RingItem.appName(path)
        switch result.placement {
        case .bubble:
            store.ring = result.ring
            note = "Added \(name)."
        case let .group(_, group):
            store.ring = result.ring
            note = "The ring is full, so \(name) went into \(group)."
        case .alreadyThere:
            note = "\(name) is already on the ring."
        case .full:
            note = "The ring is full. Empty a bubble or make one a More group, then add \(name)."
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        if panel.runModal() == .OK, let url = panel.url { add(url.path) }
    }

    private static func small(_ image: NSImage) -> NSImage {
        let copy = image.copy() as! NSImage
        copy.size = NSSize(width: 18, height: 18)
        return copy
    }
}

/// Lays chips out left to right, wrapping onto new lines.
private struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (items: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.items.isEmpty {
                rows.append(current)
                current = ([i], size.width, size.height)
            } else {
                current = (current.items + [i], needed, max(current.height, size.height))
            }
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}

/// Which button opens the ring, and how. Writes the same setting as the Buttons page, so both stay in sync.
private struct OpenWithCard: View {
    @Bindable var store: SettingsStore
    let devices: DeviceMonitor

    enum Trigger: String, CaseIterable { case hold = "Hold", click = "Click" }

    private var buttons: [ButtonsView.ButtonInfo] {
        devices.configurableDevices.first.map { ButtonsView.buttons(for: $0) } ?? []
    }

    /// The button (and trigger) that opens the ring now, if any.
    private var current: (button: Int, trigger: Trigger)? {
        for b in buttons {
            let binding = store.binding(for: b.number)
            if binding.hold == .actionRing { return (b.number, .hold) }
            if binding.click == .actionRing { return (b.number, .click) }
        }
        return nil
    }

    var body: some View {
        EditorGroup("Open with", symbol: "computermouse") {
            HStack(spacing: 12) {
                Picker("Button", selection: Binding(get: { current?.button }, set: { set(button: $0, trigger: current?.trigger ?? .hold) })) {
                    Text("No button").tag(Int?.none)
                    Divider()
                    ForEach(buttons, id: \.number) { b in Text(b.name).tag(Optional(b.number)) }
                }
                .labelsHidden()
                .fixedSize()
                if let current {
                    PillPicker(selection: Binding(get: { current.trigger }, set: { set(button: current.button, trigger: $0) }),
                               options: Trigger.allCases.map { ($0, $0.rawValue) })
                        .frame(width: 180)
                }
                Spacer()
            }
            GroupNote(current == nil
                      ? "Pick a button to open the ring. You can also choose Action ring for any button on the Buttons page."
                      : current?.trigger == .hold
                        ? "Hold the button, move toward an action and let go. A quick tap still does the button's normal job."
                        : "Click the button, then click an action. The ring stays open until you choose or press Esc.")
        }
    }

    private func set(button: Int?, trigger: Trigger) {
        // Only one button opens the ring: take it off any other.
        for b in buttons {
            let binding = store.binding(for: b.number)
            if binding.hold == .actionRing || binding.click == .actionRing {
                store.updateButton(b.number) { b in
                    if b.hold == .actionRing { b.hold = nil }
                    if b.click == .actionRing { b.click = nil }
                }
            }
        }
        guard let button else { return }
        store.updateButton(button) { b in
            if trigger == .hold { b.hold = .actionRing } else { b.click = .actionRing }
        }
    }
}

/// Edits one bubble: an action, a "More" group of actions, or empty.
private struct SlotEditor: View {
    @Bindable var store: SettingsStore
    let index: Int
    let onClose: () -> Void

    enum Kind: String, CaseIterable { case action = "Action", group = "More", smart = "Smart", empty = "Empty" }

    private var slot: RingSlot? { store.ring.slots.indices.contains(index) ? store.ring.slots[index] : nil }
    private var kind: Kind {
        switch slot {
        case .action?: .action
        case .group?: .group
        case .smart?: .smart
        case nil: .empty
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                RingBubble(item: slot.map(RingItem.from), size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(slot?.title ?? "Empty").font(.headline)
                    Text("Bubble \(index + 1) of \(store.ring.slots.count) · drag bubbles to swap").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                        .frame(width: 24, height: 24).background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close")
            }
            .padding(16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PillPicker(selection: Binding(get: { kind }, set: { setKind($0) }), options: Kind.allCases.map { ($0, $0.rawValue) })
                    switch slot {
                    case let .action(action)?:
                        EditorGroup("Does", symbol: "bolt.fill") {
                            ActionPicker(title: "Action", action: Binding(
                                get: { action },
                                set: { value in setSlot(value.map(RingSlot.action)) }), noneTitle: "Empty")
                        }
                    case let .group(group)?:
                        groupEditor(group)
                    case let .smart(s)?:
                        EditorGroup("Fills itself with", symbol: "sparkles") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(SmartGroup.allCases, id: \.self) { group in
                                    Button {
                                        setSlot(.smart(group))
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: SmartRing.symbol(group)).frame(width: 20)
                                                .foregroundStyle(group == s ? Color.accentColor : .secondary)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(group.title).font(.callout.weight(group == s ? .semibold : .regular))
                                                Text(Self.blurb(group)).font(.caption).foregroundStyle(.secondary)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                            Spacer()
                                            if group == s { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                                        }
                                        .padding(6)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(group == s ? Color.accentColor.opacity(0.12) : .clear))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    case nil:
                        GroupNote("An empty bubble leaves a gap, so the others keep their places.")
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 380)
        .background(.regularMaterial, in: shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
    }

    private func groupEditor(_ group: RingGroup) -> some View {
        EditorGroup("More", symbol: "ellipsis.circle") {
            EditorRow("Name") {
                TextField("Name", text: Binding(get: { group.name }, set: { name in
                    var g = group; g.name = name.isEmpty ? "More" : name; setSlot(.group(g))
                }))
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
            }
            HStack {
                Text("Actions inside")
                Spacer()
                Text("\(group.slots.count)").monospacedDigit().foregroundStyle(.secondary)
                Stepper("Actions inside", value: Binding(get: { group.slots.count }, set: { n in
                    var g = group
                    g.slots = n > g.slots.count ? g.slots + Array(repeating: nil, count: n - g.slots.count) : Array(g.slots.prefix(n))
                    setSlot(.group(g))
                }), in: ActionRingConfig.slotRange)
                .labelsHidden()
            }
            ForEach(group.slots.indices, id: \.self) { i in
                ActionPicker(title: "\(i + 1)", action: Binding(get: { group.slots[i] }, set: { value in
                    var g = group; g.slots[i] = value; setSlot(.group(g))
                }), noneTitle: "Empty")
            }
        }
    }

    static func blurb(_ group: SmartGroup) -> String {
        switch group {
        case .underPointer: "The text you selected or the link under the pointer: Copy, Search, Translate, Define"
        case .windows: "Halves, maximize, center, next display, minimize, for the window under the pointer"
        case .clipboard: "Your last 8 copies; pick one to paste it (kept in memory only)"
        case .apps: "Your open apps, to switch to one"
        case .nowPlaying: "Play, skip and volume, with the track that's playing"
        }
    }

    private func setKind(_ kind: Kind) {
        guard kind != self.kind else { return }
        switch kind {
        case .action: setSlot(.action(.system(.missionControl)))
        case .group: setSlot(.group(RingGroup(name: "More", slots: [nil, nil, nil, nil])))
        case .smart: setSlot(.smart(.windows))
        case .empty: setSlot(nil)
        }
    }

    private func setSlot(_ slot: RingSlot?) {
        var ring = store.ring
        guard ring.slots.indices.contains(index) else { return }
        ring.slots[index] = slot
        store.ring = ring
    }
}
#endif
