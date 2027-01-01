import DeviceDatabase
import DeviceKit

/// Builds the drawing for one connected mouse from its device file (bundled or learned in setup).
enum DeviceDiagram {
    @MainActor static func layout(for device: PointingDevice) -> MouseLayout {
        guard let entry = device.entry else { return MouseLayout.make(template: nil, controls: nil) }
        let controls = entry.controls ?? []
        var buttons: [String: Int] = [:]
        for c in controls { if let n = c.cgButton { buttons[c.id] = n } }
        return MouseLayout.make(template: entry.template, controls: Set(controls.map(\.id)), buttons: buttons)
    }

    /// The drawn control for a button number on this mouse, falling back to the usual meaning of the number.
    static func controlID(forButton button: Int, device: PointingDevice?) -> String? {
        if let control = device?.entry?.controls?.first(where: { $0.cgButton == button }) { return control.id }
        return ButtonNames.controlID(for: button)
    }
}
