import AppKit

/// Entry point. Glyo is a menu bar app (LSUIElement): no Dock icon, no main window.
@main
enum GlyoMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
