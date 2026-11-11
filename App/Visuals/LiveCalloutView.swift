import DeviceKit
import GlideModel
import SwiftUI

/// The callout view for one connected mouse: its drawing, a labeled card per control showing what it does
/// now (from settings), and live presses lighting up rings and cards. Polls live input only while shown.
struct LiveCalloutView: View {
    let device: PointingDevice
    @Bindable var store: SettingsStore
    let live: LiveInput
    var selected: String?
    /// Set on the Buttons page: clicking a ring or card picks that button.
    var onSelectButton: ((Int) -> Void)?
    /// Button numbers that have settings (the rest show a card but can't be picked).
    var selectableButtons: Set<Int> = []
    /// Off while the Buttons page's editor is docked beside the mouse.
    var showsCards = true

    var body: some View {
        let layout = DeviceDiagram.layout(for: device)
        MouseCalloutView(
            layout: layout,
            selected: selected,
            pressed: pressedIDs(layout),
            wheelPulse: live.wheelPulse,
            actions: actions(layout),
            selectable: onSelectButton == nil ? nil : Set(layout.hotspots.filter { $0.button.map(selectableButtons.contains) ?? false }.map(\.id)),
            onSelect: onSelectButton.map { select in { spot in if let n = spot.button { select(n) } } },
            showsCards: showsCards,
            customized: Set(layout.hotspots.filter { spot in
                guard let n = spot.button else { return false }
                if spot.id == "thumbwheel" { return store.settings.thumbWheel != nil || !store.settings.binding(for: n).isEmpty }
                return !store.settings.binding(for: n).isEmpty
            }.map(\.id))
        )
        .frame(minHeight: 360, idealHeight: 400)
        .onAppear { live.watch() }
        .onDisappear { live.unwatch() }
    }

    private func pressedIDs(_ layout: MouseLayout) -> Set<String> {
        Set(live.pressedButtons.compactMap { button in
            DeviceDiagram.controlID(forButton: button, device: device).flatMap { id in
                layout.hotspots.contains { $0.id == id } ? id : nil
            }
        })
    }

    /// What each control does now, in one line.
    private func actions(_ layout: MouseLayout) -> [String: String] {
        var result: [String: String] = [:]
        for spot in layout.hotspots {
            switch spot.id {
            case "left": result[spot.id] = "Always clicks"
            case "right": result[spot.id] = "Always right-clicks"
            case "thumbwheel":
                let touch = store.settings.binding(for: VirtualButton.thumbTouch).wheelLayer.map { "Touch + wheel: \($0.title)" }
                result[spot.id] = [store.settings.thumbWheel?.title ?? "Scrolls sideways", touch].compactMap { $0 }.joined(separator: " · ")
            case "dpi": result[spot.id] = "Handled inside the mouse"
            default:
                if let number = spot.button, let summary = ButtonSummary.text(store.settings.binding(for: number)) {
                    result[spot.id] = summary
                }
            }
        }
        return result
    }
}
