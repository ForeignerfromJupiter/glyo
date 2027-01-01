#if DEBUG
import AppKit
import DeviceKit
import GlyoModel
import Profiles
import SwiftUI
import UniformTypeIdentifiers

/// Settings → Profiles (PRD F7): settings that change by app, mouse or display. A profile only stores what it
/// changes; everything else comes from Global.
struct ProfilesView: View {
    @Bindable var store: SettingsStore
    let devices: DeviceMonitor
    let runtime: RuntimeStatus
    /// Opens another settings page (to edit a profile's scrolling or buttons there).
    let open: (SettingsView.Section) -> Void

    @State private var expanded: UUID?

    var body: some View {
        SettingsPage("Profiles", subtitle: "Settings that change by app, mouse or display. Anything a profile doesn't change comes from Global.") {
            HStack(spacing: 8) {
                ProfileTransferMenu(store: store)
                addMenu
            }
        } content: {
            globalCard
            ForEach(ProfileMatch.Kind.allCases, id: \.self) { kind in
                let profiles = store.settings.profiles.filter { $0.match.kind == kind }
                if !profiles.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(kind.groupTitle, systemImage: kind.symbol)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                        ForEach(profiles) { profile in
                            ProfileCard(profile: profile, store: store, devices: devices, runtime: runtime,
                                        isExpanded: expanded == profile.id, open: open) {
                                withAnimation(motion(.snappy(duration: 0.25))) { expanded = expanded == profile.id ? nil : profile.id }
                            }
                        }
                    }
                }
            }
            if store.settings.profiles.isEmpty {
                EmptyProfilesHint()
            }
        }
        .task {
            // Developer shortcut: `-GlyoOpenProfile 1` expands the first profile.
            #if DEBUG
            let index = UserDefaults.standard.integer(forKey: "GlyoOpenProfile")
            if index > 0, index <= store.settings.profiles.count { expanded = store.settings.profiles[index - 1].id }
            #endif
        }
    }

    private var globalCard: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return HStack(spacing: 12) {
            ProfileIcon(kind: nil, match: nil, devices: devices)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Global").font(.headline)
                    if runtime.activeProfileIDs.isEmpty { NowBadge() }
                }
                Text("Used everywhere, unless a profile below changes something.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Scrolling") { store.editingProfileID = nil; open(.scrolling) }
            Button("Buttons") { store.editingProfileID = nil; open(.buttons) }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .padding(14)
        .background(shape.fill(Color.primary.opacity(0.05)))
        .overlay(shape.strokeBorder(Color.primary.opacity(0.08)))
    }

    private var addMenu: some View {
        Menu {
            Section("App") {
                ForEach(runningApps, id: \.bundleIdentifier) { app in
                    Button {
                        add(.app(app.bundleIdentifier ?? ""), name: app.localizedName ?? "App")
                    } label: {
                        Label(app.localizedName ?? "App", systemImage: "app")
                    }
                }
                Button("Choose an App…") { chooseApp() }
            }
            Section("Mouse") {
                ForEach(devices.configurableDevices) { device in
                    Button(store.displayName(device)) { add(.device(device.id), name: store.displayName(device)) }
                        .disabled(exists(.device, device.id))
                }
            }
            Section("Display") {
                ForEach(DisplayList.current()) { display in
                    Button(display.name) { add(.display(display.id), name: display.name) }
                        .disabled(exists(.display, display.id))
                }
            }
        } label: {
            Label("Add Profile", systemImage: "plus")
        }
        .menuStyle(.button)
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .fixedSize()
    }

    /// Regular apps that are running now, minus Glyo and apps that already have a profile.
    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .filter { !exists(.app, $0.bundleIdentifier!) }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private func exists(_ kind: ProfileMatch.Kind, _ id: String) -> Bool {
        store.settings.profiles.contains { $0.match.kind == kind && $0.match.matches(id) }
    }

    private func add(_ match: ProfileMatch, name: String) {
        guard !match.ids.isEmpty, let first = match.ids.first, !exists(match.kind, first) else { return }
        let profile = Profile(name: name, match: match)
        withAnimation(motion(.snappy(duration: 0.25))) {
            store.settings.profiles.append(profile)
            expanded = profile.id
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add Profile"
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        add(.app(id), name: name)
    }
}

private struct EmptyProfilesHint: View {
    var body: some View {
        EditorGroup("How profiles work", symbol: "lightbulb") {
            Text("Add a profile for an app, and change only what you want there, for example the Back button in Figma, or a slower scroll in Xcode. Glyo switches as you switch apps.")
            Text("Profiles for a mouse or a display work the same way, and can turn Glyo off for that app entirely, which is handy for games.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct NowBadge: View {
    var body: some View {
        Text("Now")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.accentColor.gradient))
            .accessibilityLabel("In use now")
    }
}

/// One profile: what it is, what it changes, and its controls when expanded.
private struct ProfileCard: View {
    let profile: Profile
    @Bindable var store: SettingsStore
    let devices: DeviceMonitor
    let runtime: RuntimeStatus
    let isExpanded: Bool
    let open: (SettingsView.Section) -> Void
    let toggle: () -> Void
    @State private var confirmDelete = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    ProfileIcon(kind: profile.match.kind, match: profile.match, devices: devices)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(profile.name).font(.headline)
                            if runtime.activeProfileIDs.contains(profile.id) { NowBadge() }
                        }
                        Text(summary).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Collapses" : "Shows this profile's settings")

            if isExpanded {
                Divider().padding(.horizontal, 14)
                detail
                    .padding(14)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(shape.fill(isExpanded ? Color.accentColor.opacity(0.07) : Color.primary.opacity(0.045)))
        .overlay(shape.strokeBorder(isExpanded ? Color.accentColor.opacity(0.5) : Color.primary.opacity(0.08)))
        .clipShape(shape)
    }

    private var summary: String {
        if profile.glyoOff { return "Glyo is off here" }
        var parts: [String] = []
        let o = profile.overrides
        if o.scrolling != nil { parts.append("Scrolling") }
        if !o.buttons.isEmpty { parts.append(o.buttons.count == 1 ? "1 button" : "\(o.buttons.count) buttons") }
        if o.chords != nil { parts.append("Chords") }
        if o.thumbWheel != nil { parts.append("Thumb wheel") }
        if profile.ring != nil { parts.append("Own ring") }
        return parts.isEmpty ? "Nothing changed yet: same as Global" : "Changes " + parts.joined(separator: ", ")
    }

    private var place: String {
        switch profile.match.kind {
        case .app: "in this app"
        case .device: "for this mouse"
        case .display: "on this display"
        }
    }

    @ViewBuilder
    private var detail: some View {
        VStack(alignment: .leading, spacing: 12) {
            EditorToggle("Turn Glyo off \(place)", isOn: Binding(
                get: { profile.glyoOff },
                set: { on in store.updateProfile(profile.id) { $0.glyoOff = on } }))
            if !profile.glyoOff {
                HStack(spacing: 8) {
                    editButton("Scrolling", symbol: "scroll", section: .scrolling)
                    editButton("Buttons", symbol: "button.programmable", section: .buttons)
                }
                changes
            }
            HStack {
                Spacer()
                Button("Delete Profile…", role: .destructive) { confirmDelete = true }
                    .buttonStyle(.borderless)
            }
        }
        .confirmationDialog("Delete the \(profile.name) profile?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                if store.editingProfileID == profile.id { store.editingProfileID = nil }
                store.settings.profiles.removeAll { $0.id == profile.id }
            }
        } message: {
            Text("Glyo goes back to your global settings \(place).")
        }
    }

    private func editButton(_ title: String, symbol: String, section: SettingsView.Section) -> some View {
        Button {
            store.editingProfileID = profile.id
            open(section)
        } label: {
            Label("Edit \(title)", systemImage: symbol)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
    }

    /// Each change, with a way to undo just that one.
    @ViewBuilder
    private var changes: some View {
        let o = profile.overrides
        if !o.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if let scrolling = o.scrolling {
                    changeRow("Scrolling: \(scrolling.preset.displayName)\(scrolling.matchesPreset ? "" : " (tuned)")") { $0.overrides.scrolling = nil }
                }
                ForEach(o.buttons, id: \.button) { binding in
                    changeRow("\(ButtonNames.name(for: binding.button)): \(ButtonSummary.text(binding) ?? "only its normal job")") {
                        $0.overrides.setBinding(nil, for: binding.button)
                    }
                }
                if let chords = o.chords {
                    changeRow(chords.isEmpty ? "No chords" : "\(chords.count) chord\(chords.count == 1 ? "" : "s")") { $0.overrides.chords = nil }
                }
                if let thumb = o.thumbWheel {
                    changeRow("Thumb wheel: \(thumb.layer?.title ?? "Scrolls sideways")") { $0.overrides.thumbWheel = nil }
                }
            }
            .font(.callout)
        }
    }

    private func changeRow(_ text: String, reset: @escaping (inout Profile) -> Void) -> some View {
        HStack {
            Circle().fill(Color.accentColor).frame(width: 5, height: 5).accessibilityHidden(true)
            Text(text)
            Spacer()
            Button("Use Global") { withAnimation(motion(.snappy)) { store.updateProfile(profile.id, reset) } }
                .buttonStyle(.borderless)
                .controlSize(.small)
        }
    }
}

/// The app's own icon, the mouse, or the display, in a rounded tile.
struct ProfileIcon: View {
    let kind: ProfileMatch.Kind?
    let match: ProfileMatch?
    let devices: DeviceMonitor
    var size: CGFloat = 40

    var body: some View {
        Group {
            if kind == .app, let image = appIcon {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Image(systemName: kind?.symbol ?? "globe")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                        .fill((kind == nil ? Color.accentColor : Color.indigo).gradient))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var appIcon: NSImage? {
        guard let id = match?.ids.first, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

extension ProfileMatch.Kind {
    var symbol: String {
        switch self {
        case .app: "app.dashed"
        case .device: "computermouse.fill"
        case .display: "display"
        }
    }

    var groupTitle: String {
        switch self {
        case .app: "Apps"
        case .device: "Mice"
        case .display: "Displays"
        }
    }
}

/// Shown at the top of Scrolling and Buttons: which settings the page is editing, with a quick switcher.
struct ProfileScopeBar: View {
    @Bindable var store: SettingsStore

    var body: some View {
        Menu {
            Button {
                store.editingProfileID = nil
            } label: {
                Label("Global", systemImage: store.editingProfileID == nil ? "checkmark" : "globe")
            }
            if !store.settings.profiles.isEmpty { Divider() }
            ForEach(store.settings.profiles.filter { !$0.glyoOff }) { profile in
                Button {
                    store.editingProfileID = profile.id
                } label: {
                    Label(profile.name, systemImage: store.editingProfileID == profile.id ? "checkmark" : profile.match.kind.symbol)
                }
            }
        } label: {
            Label(store.editingProfile.map { "Editing: \($0.name)" } ?? "Editing: Global",
                  systemImage: store.editingProfile == nil ? "globe" : "person.crop.rectangle.stack")
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(store.editingProfile == nil ? nil : Color.accentColor)
        .fixedSize()
        .help("Choose whether this page changes Global or one profile")
    }
}

/// A banner under the page title while a profile is being edited.
struct ProfileEditingBanner: View {
    @Bindable var store: SettingsStore

    var body: some View {
        if let profile = store.editingProfile {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.rectangle.stack.fill").foregroundStyle(Color.accentColor)
                Text("Changes here apply only to **\(profile.name)**. Anything you leave alone stays as in Global.")
                Spacer()
                Button("Back to Global") { withAnimation(motion(.snappy)) { store.editingProfileID = nil } }
                    .buttonStyle(.borderless)
            }
            .font(.callout)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.accentColor.opacity(0.35)))
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}
#endif
