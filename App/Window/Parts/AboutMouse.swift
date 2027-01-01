import DeviceKit
import SwiftUI
import WindowLogic

/// Under the name of a mouse: what's about the mouse itself.
struct AboutMouse: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    @State private var name = ""

    var body: some View {
        if let mouse = model.device {
            let battery = model.app.deviceLines().first { $0.id == mouse.id }?.battery
            VStack(alignment: .leading, spacing: 10) {
                WindowField(prompt: mouse.name, text: $name) { model.closeList() }
                    .overlay(alignment: .trailing) { Image(systemName: "pencil").font(.system(size: 12)).foregroundStyle(theme.softText).padding(.trailing, 10).accessibilityHidden(true) }
                    .accessibilityLabel("Its name in Glyo")
                HStack {
                    Text(mouse.isOnline ? connection(mouse.connection) : "Asleep, or not in reach")
                    Spacer()
                    if let battery { Text("\(battery.text)\(battery.charging ? ", charging" : "")").monospacedDigit() }
                }
                .font(.window13)
                .foregroundStyle(theme.softText)
                .padding(.horizontal, 2)
                WindowHair()
                VStack(spacing: 2) {
                    row("hand.tap", "Set up its buttons again", "If a button does nothing in Glyo") { model.closeList(); model.app.setUp(mouse.id) }
                    // These two come with a later part. Plainly off until then.
                    row("arrow.counterclockwise", "Put the mouse back to how it was", "Not ready here yet") {}.disabled(true)
                    row("waveform.path.ecg", "Check this mouse", "Not ready here yet") {}.disabled(true)
                }
                .padding(.horizontal, -6)
            }
            .padding(14)
            .onAppear { name = model.mouseName }
            .onChange(of: name) { _, new in model.drag(MouseName.change(to: new, of: mouse.id, named: mouse.name, in: model.store.settings)) }
            .onDisappear { model.endDrag() }
        }
    }

    private func connection(_ kind: ConnectionKind) -> String {
        switch kind {
        case .bluetooth: "Connected by Bluetooth"
        case .usb: "Connected by cable"
        default: "Connected by its receiver"
        }
    }

    private func row(_ icon: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Row(icon: icon, title: title, detail: detail) }.buttonStyle(Pressable(.row))
    }

    private struct Row: View {
        @Environment(\.windowTheme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        let icon: String, title: String, detail: String
        var body: some View {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.system(size: 14)).foregroundStyle(isEnabled ? theme.softText : theme.offText).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(isEnabled ? theme.text : theme.offText)
                    Text(detail).font(.window12).foregroundStyle(isEnabled ? theme.softText : theme.offText)
                }
                Spacer(minLength: 4)
                if isEnabled { Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.softText) }
            }
            .padding(.horizontal, 8)
            .frame(height: 44)
        }
    }
}
