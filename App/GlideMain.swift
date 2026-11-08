import AppKit

/// Entry point. Glide is a menu bar app (LSUIElement): no Dock icon, no main window.
@main
enum GlideMain {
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
