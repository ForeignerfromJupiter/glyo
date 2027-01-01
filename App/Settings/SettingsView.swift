#if DEBUG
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
    /// README screenshots (`-GlyoSnapshot`, debug builds only) hide the sidebar: its frosted look can't be
    /// drawn into a saved picture. Normal use always shows it.
    @State private var columns: NavigationSplitViewVisibility = SettingsView.isSnapshot ? .detailOnly : .automatic
    private static var isSnapshot: Bool {
        #if DEBUG
        UserDefaults.standard.string(forKey: "GlyoSnapshot") != nil
        #else
        false
        #endif
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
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
    @State private var checksForUpdates = Updater.checksAutomatically

    /// Opens a text file shipped inside the app (license, third-party notices) in the default text viewer.
    private func bundledFileLink(_ title: String, _ file: String) -> some View {
        Button(title) {
            let name = (file as NSString).deletingPathExtension, ext = (file as NSString).pathExtension
            guard let url = Bundle.main.url(forResource: name, withExtension: ext.isEmpty ? nil : ext) else { return }
            NSWorkspace.shared.open(url)
        }
        .buttonStyle(.link)
    }

    var body: some View {
        SettingsPage("General", subtitle: "How Glyo starts, and how to get out of its way.") {
            EditorGroup("Startup", symbol: "power") {
                EditorToggle("Open Glyo at login", isOn: Binding(
                    get: { openAtLogin },
                    set: { on in LoginItem.setEnabled(on); openAtLogin = LoginItem.isEnabled }))
                GroupNote("Glyo lives in the menu bar. macOS also lists it in System Settings → General → Login Items.")
            }
            EditorGroup("Updates", symbol: "arrow.down.circle") {
                if Updater.isRunning {
                    EditorToggle("Check for updates automatically", isOn: Binding(
                        get: { checksForUpdates },
                        set: { on in Updater.checksAutomatically = on; checksForUpdates = Updater.checksAutomatically }))
                    EditorRow("Updates") {
                        Button("Check Now") { Updater.checkForUpdates() }
                    }
                    GroupNote("This is the only time Glyo goes online: it fetches a small list of releases from GitHub. Nothing about you or your Mac is sent.")
                } else {
                    GroupNote("This copy of Glyo doesn't update itself. Downloads from GitHub Releases do.")
                }
            }
            EditorGroup("Safety", symbol: "exclamationmark.shield") {
                EditorRow("Emergency off") {
                    Text(EmergencyHotKey.displayString)
                        .font(.body.monospaced())
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                }
                GroupNote("Pauses Glyo instantly, even if a setting goes wrong. Hold ⌥ while opening Glyo to start it paused.")
            }
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Glyo").font(.headline)
                    Text(version).foregroundStyle(.secondary)
                    Text("Free and open source under the MIT License. Not affiliated with or endorsed by Logitech.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button("Request a feature") { (NSApp.delegate as? AppDelegate)?.showFeedback(.feature) }
                            .buttonStyle(.link)
                        Button("Report a problem") { (NSApp.delegate as? AppDelegate)?.showFeedback(.problem) }
                            .buttonStyle(.link)
                        bundledFileLink("License", "LICENSE")
                        bundledFileLink("Third-party notices", "THIRD_PARTY_NOTICES.md")
                    }
                    .font(.caption)
                    .padding(.top, 2)
                }
            }
            .padding(.top, 6)
        }
    }
}
#endif
