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
        case profiles = "Profiles"
        case about = "About"

        var id: Self { self }

        var symbol: String {
            switch self {
            case .devices: "computermouse"
            case .scrolling: "scroll"
            case .buttons: "button.programmable"
            case .profiles: "person.crop.rectangle.stack"
            case .about: "info.circle"
            }
        }

        /// Tile colour in the sidebar, System Settings style.
        var tint: Color {
            switch self {
            case .devices: .blue
            case .scrolling: .green
            case .buttons: .orange
            case .profiles: .purple
            case .about: .gray
            }
        }

        var comingIn: String? {
            switch self {
            case .devices: nil
            case .scrolling: nil
            case .buttons: nil
            case .profiles: "Per-app, per-device and per-display profiles arrive in M6."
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

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "computermouse.fill").font(.system(size: 44)).accessibilityHidden(true)
            Text("Glide").font(.title.weight(.semibold))
            Text(version).foregroundStyle(.secondary)
            Text("Free and open source under the MIT License.\nNot affiliated with or endorsed by Logitech.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .font(.callout)
            Text("Emergency off: \(EmergencyHotKey.displayString)")
                .font(.callout)
                .padding(.top, 8)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
