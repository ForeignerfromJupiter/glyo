#if DEBUG
import AppKit
import DeviceKit
import Profiles

/// Settings, the setup wizard and the permission guide as they were up to 1.0.5. Only for comparing, with
/// `-GlyoOldSettings YES`: then they open wherever the main window would. They go once the new window has been tried
/// (`docs/plans/new-window.md` lists the files).
@MainActor
final class OldWindows {
    static let isAsked = UserDefaults.standard.bool(forKey: "GlyoOldSettings")

    private unowned let app: AppDelegate
    /// The wizard. While it's open, Glyo leaves every event alone, so pressing a button to teach it doesn't also trigger
    /// that button's action.
    private var setupWindow: WindowPresenter<SetupWizardView>?
    private var setupDeviceID: String?
    var isLearning: Bool { setupWindow != nil }

    private lazy var permissionGuide = WindowPresenter(title: "Welcome to Glyo", size: NSSize(width: 540, height: 400)) { [app] in
        PermissionGuideView(monitor: app.permissions)
    }
    /// `-GlyoSettingsHeight N` opens a taller settings window, for screenshots.
    private lazy var settingsWindow = WindowPresenter(title: "Glyo Settings", size: NSSize(width: 1120, height: max(780, UserDefaults.standard.double(forKey: "GlyoSettingsHeight")))) { [app] in
        SettingsView(devices: app.devices, store: app.settings, recorder: app.referenceRecorder, live: app.live, runtime: app.runtime,
                     openSetup: { [weak self] id in self?.openSetup(deviceID: id) })
    }

    init(app: AppDelegate) {
        self.app = app
        // However the window closes, a glide being compared stops there.
        settingsWindow.onClose = { [weak self] in self?.app.settings.tryGlide(nil, in: .settings) }
    }

    func showSettings() { settingsWindow.show() }
    func showPermissionGuide() { permissionGuide.show() }

    /// Let the user see "All set" for a moment, then get out of the way.
    func permissionsGranted() {
        guard permissionGuide.isVisible else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, app.permissions.allGranted else { return }
            permissionGuide.close()
        }
    }

    func openSetup(deviceID: String) {
        guard let device = app.devices.devices.first(where: { $0.id == deviceID }) else { return }
        if setupWindow != nil, setupDeviceID == deviceID { return }
        setupWindow?.close()
        let model = SetupModel(device: device, templates: app.devices.database.templates, userDirectory: AppPaths.devices)
        let presenter = WindowPresenter(title: "Set Up \(app.settings.displayName(device))", size: NSSize(width: 820, height: 700)) {
            SetupWizardView(model: model)
        }
        model.onFinish = { [weak self, weak presenter] entry in
            guard let self else { return }
            if let entry {
                app.reloadDatabase()
                app.settings.settings.setupDeclined.remove(deviceID)
                HUD.show("\(entry.name) is set up", symbol: "checkmark.circle")
            } else if device.identification == .needsSetup {
                app.settings.settings.setupDeclined.insert(deviceID)
            }
            presenter?.close()
        }
        presenter.onClose = { [weak self] in
            guard let self else { return }
            setupWindow = nil
            setupDeviceID = nil
            app.applySettings()   // back in the event path
        }
        setupWindow = presenter
        setupDeviceID = deviceID
        app.applySettings()   // out of the way while learning
        presenter.show()
    }
}
#endif
