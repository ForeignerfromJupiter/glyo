import DeviceKit
import SwiftUI

/// Settings window shell. Each section fills in during its milestone.
struct SettingsView: View {
    let devices: DeviceMonitor
    let store: SettingsStore
    let recorder: ReferenceRecorder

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

    @State private var selection: Section? = .devices

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.symbol)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            if let section = selection {
                detail(for: section)
                    .navigationTitle(section.rawValue)
            }
        }
    }

    @ViewBuilder
    private func detail(for section: Section) -> some View {
        if section == .devices {
            DevicesView(monitor: devices)
        } else if section == .scrolling {
            ScrollingView(store: store, devices: devices, recorder: recorder)
        } else if section == .buttons {
            ButtonsView(store: store, devices: devices)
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
