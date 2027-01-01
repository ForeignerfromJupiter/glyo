import DeviceKit
import SwiftUI
import WindowLogic

/// Under the name of a mouse: what's about the mouse itself.
struct AboutMouse: View {
    @Environment(WindowModel.self) private var model
    var body: some View {
        // Another mouse in the picture gets a field of its own, so you never go on typing in the wrong name.
        if let mouse = model.device { AboutThisMouse(mouse: mouse).id(mouse.id) }
    }
}

private struct AboutThisMouse: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let mouse: PointingDevice
    @State private var name = ""
    @State private var maker = ""

    var body: some View {
        let battery = model.app.deviceLines().first { $0.id == mouse.id }?.battery
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                WindowField(prompt: mouse.name, label: "Name of this mouse", text: $name) { model.closeList() }
                    .overlay(alignment: .trailing) { Image(systemName: "pencil").font(.system(size: 12)).foregroundStyle(theme.softText).padding(.trailing, 10).accessibilityHidden(true) }
                    .accessibilityLabel("Its name in Glyo")
                // Glyo knows who makes the others.
                if MouseKnowledge.isTaught(mouse) {
                    Text("by").font(.window13).foregroundStyle(theme.softText).accessibilityHidden(true)
                    WindowField(prompt: "Its maker", label: "Who makes this mouse", text: $maker) { model.closeList() }.frame(width: 104)
                }
            }
            HStack {
                Text(mouse.isOnline ? connection(mouse.connection) : "Off or asleep")
                Spacer()
                if let battery { Text("\(battery.text)\(battery.charging ? ", charging" : "")").monospacedDigit().accessibilityLabel("Battery \(battery.text)\(battery.charging ? ", charging" : "")") }
            }
            .font(.window13)
            .foregroundStyle(theme.softText)
            .padding(.horizontal, 2)
            WindowHair()
            VStack(spacing: 2) {
                row("hand.tap", mouse.identification == .needsSetup ? "Set up its buttons" : "Set up its buttons again", mouse.isOnline ? "If a button does nothing in Glyo" : "Turn the mouse on first") { model.startSetup() }.disabled(!mouse.isOnline)
                let back = model.puttingBack
                row("arrow.counterclockwise", "Put the mouse back to how it was", back?.reason ?? "Its wheel and sensor, before Glyo") { model.toggle(.putBack) }.disabled(back?.change == nil)
                row("waveform.path.ecg", "Check this mouse", "See what it sends, and how Glyo knows it") { model.showCheck() }
            }
            .padding(.horizontal, -6)
        }
        .padding(14)
        .onAppear {
            name = model.store.displayName(mouse)
            maker = MouseMaker.name(mouse.entry, id: mouse.id, in: model.store.settings)
        }
        .onChange(of: name) { _, new in model.drag(MouseName.change(to: new, of: mouse.id, named: mouse.name, in: model.store.settings), of: .mouseName(mouse.id)) }
        .onChange(of: maker) { _, new in
            guard MouseKnowledge.isTaught(mouse) else { return }
            model.drag(MouseMaker.change(to: new, of: mouse.id, mouse.entry, in: model.store.settings), of: .mouseMaker(mouse.id))
        }
        .onDisappear { model.endDrag() }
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
