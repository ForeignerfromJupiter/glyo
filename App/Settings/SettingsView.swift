import DeviceKit
import SwiftUI

/// Settings window shell. Each section fills in during its milestone.
struct SettingsView: View {
    let devices: DeviceMonitor
    let store: SettingsStore
    let recorder: ReferenceRecorder
    let live: LiveInput
    let runtime: RuntimeStatus
    let openSetup: @MainActor (String) -> Void

    enum Section: String, CaseIterable, Identifiable {
        case devices = "Devices"
        case scrolling = "Scrolling"
        case buttons = "Buttons"
        case ring = "Action Ring"
        case profiles = "Profiles"
        case about = "General"

        var id: Self { self }

        var symbol: String {
            switch self {
            case .devices: "computermouse"
            case .scrolling: "scroll"
            case .buttons: "button.programmable"
            case .ring: "circle.circle"
            case .profiles: "person.crop.rectangle.stack"
            case .about: "gearshape"
            }
        }

        /// Tile colour in the sidebar, System Settings style.
        var tint: Color {
            switch self {
            case .devices: .blue
            case .scrolling: .green
            case .buttons: .orange
            case .ring: .pink
            case .profiles: .purple
            case .about: .gray
            }
        }

        var comingIn: String? {
            switch self {
            case .devices: nil
            case .scrolling: nil
            case .buttons: nil
            case .ring: nil
            case .profiles: nil
            case .about: nil
            }
        }
    }

    /// Which page opens first (developer launch argument, see AppDelegate).
    nonisolated(unsafe) static var initialSection: Section = .devices
    @State private var selection: Section? = SettingsView.initialSection

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $selection) { section in
                HStack(spacing: 10) {
                    Image(systemName: section.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(section.tint.gradient))
                        .accessibilityHidden(true)
                    Text(section.rawValue)
                }
                .padding(.vertical, 2)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            if let section = selection {
                detail(for: section)
                    .navigationTitle(section.rawValue)
            }
        }
        .environment(\.openSetup, openSetup)
    }

    @ViewBuilder
    private func detail(for section: Section) -> some View {
        if section == .devices {
            DevicesView(monitor: devices, store: store, live: live, runtime: runtime)
        } else if section == .scrolling {
            ScrollingView(store: store, devices: devices, recorder: recorder)
        } else if section == .buttons {
            ButtonsView(store: store, devices: devices, live: live)
        } else if section == .ring {
            RingPageView(store: store, devices: devices)
        } else if section == .profiles {
            ProfilesView(store: store, devices: devices, runtime: runtime) { page in selection = page }
        } else if let comingIn = section.comingIn {
            ContentUnavailableView(section.rawValue, systemImage: section.symbol, description: Text(comingIn))
        } else {
            AboutView()
        }
    }
}

private struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(short) (\(build))"
    }

    @State private var openAtLogin = LoginItem.isEnabled

    var body: some View {
        SettingsPage("General", subtitle: "How Glide starts, and how to get out of its way.") {
            EditorGroup("Startup", symbol: "power") {
                EditorToggle("Open Glide at login", isOn: Binding(
                    get: { openAtLogin },
                    set: { on in LoginItem.setEnabled(on); openAtLogin = LoginItem.isEnabled }))
                GroupNote("Glide lives in the menu bar. macOS also lists it in System Settings → General → Login Items.")
            }
            EditorGroup("Safety", symbol: "exclamationmark.shield") {
                EditorRow("Emergency off") {
                    Text(EmergencyHotKey.displayString)
                        .font(.body.monospaced())
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                }
                GroupNote("Pauses Glide instantly, even if a setting goes wrong. Hold ⌥ while opening Glide to start it paused.")
            }
            HStack(spacing: 14) {
                Image(systemName: "computermouse.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.accentColor.gradient))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Glide").font(.headline)
                    Text(version).foregroundStyle(.secondary)
                    Text("Free and open source under the MIT License. Not affiliated with or endorsed by Logitech.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 6)
        }
    }
}
