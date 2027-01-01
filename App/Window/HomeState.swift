import AppKit
import GlyoModel
import Profiles
import SwiftUI
import WindowLogic

/// Something keeps Glyo from working, so that's what the first screen is about: what it is, and the way on.
/// The mouse stands beside it, pale. A click on one of its parts still opens it.
struct HomeState: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let out: WindowModel.Out

    var body: some View {
        switch out {
        case .permission:
            StatePanel(icon: "hand.raised.fill", title: "Glyo needs permission",
                       text: "macOS isn’t letting it work yet. Click Allow, then turn on Glyo in the list that opens. This window notices by itself.") {
                WindowBox {
                    row(.accessibility, "Accessibility", "To change scrolling and clicks")
                    WindowHair(inset: 48)
                    row(.inputMonitoring, "Input Monitoring", "To tell which mouse you’re using")
                }
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 10) {
                        Text("Glyo not in the list?").font(.window13).foregroundStyle(theme.softText)
                        PushButton(title: "Show Glyo in Finder", action: model.app.showInFinder)
                    }
                    Text("Click + in that list, or drag Glyo into it.").font(.window13).foregroundStyle(theme.softText)
                }
            }
        case .steppedAside:
            StatePanel(icon: "exclamationmark", title: "Glyo stepped aside", text: "macOS kept interrupting it, so it got out of the way. Your mouse works like any normal mouse now. Your buttons and scrolling are kept.") {
                PushButton(title: "Turn Glyo back on", isMain: true, height: 36, action: model.app.resume)
            }
        case .safeMode:
            StatePanel(icon: "pause.fill", title: "Glyo is in safe mode", text: "It’s leaving your mouse alone, because it didn’t start well or ⌥ was held while it opened. Your buttons and scrolling are kept.") {
                PushButton(title: "Turn Glyo back on", isMain: true, height: 36, action: model.app.resume)
            }
        case .off:
            StatePanel(icon: "computermouse", title: "Glyo is off for this mouse", text: "You turned it off in the menu bar. It works like any normal mouse now. Your buttons and scrolling are kept.") {
                PushButton(title: "Turn Back On", isMain: true, height: 36, action: model.turnMouseOn)
            }
        case .paused, .offHere, .offAlone: EmptyView()
        }
    }

    private func row(_ permission: PermissionMonitor.Permission, _ title: String, _ detail: String) -> some View {
        let isAllowed = model.app.isAllowed(permission)
        return HStack(spacing: 14) {
            if isAllowed { TickCircle() } else { Circle().strokeBorder(theme.softText, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5])).frame(width: 20, height: 20).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.window13Bold).foregroundStyle(theme.text)
                Text(detail).font(.window12).foregroundStyle(theme.softText)
            }
            Spacer()
            if isAllowed { Text("Allowed").font(.window13).foregroundStyle(theme.softText) } else {
                PushButton(title: "Allow…", isMain: true) { model.app.allow(permission) }.accessibilityLabel("Allow \(title)")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 60)
        .accessibilityElement(children: isAllowed ? .combine : .contain)
    }
}

/// The settings file was damaged. Under the names of the mice, until it's read.
struct UnreadNote: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let unread: UnreadSettings

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 14)).foregroundStyle(theme.text).accessibilityHidden(true)
            Text(unread.text).font(.window13).foregroundStyle(theme.text).fixedSize()
            if let copy = unread.copy {
                button("Show the Copy") { NSWorkspace.shared.activateFileViewerSelecting([copy]) }
            }
            button("OK", action: model.store.knowsAboutUnread)
        }
        .padding(.leading, 13)
        .padding(.trailing, 6)
        .frame(height: 40)
        .background(windowShape(11).fill(theme.tile))
        .frame(width: WindowSize.window.width)
        .offset(y: 60)
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.text).padding(.horizontal, 12).frame(height: 28) }
            .buttonStyle(Pressable(.tile))
    }
}

/// One thing to know and one thing to do, beside the mouse.
struct StatePanel<Content: View>: View {
    @Environment(\.windowTheme) private var theme
    let icon: String
    let title: String, text: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold)).foregroundStyle(theme.text)
                .frame(width: 46, height: 46).background(Circle().fill(theme.tile)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 26, weight: .bold)).foregroundStyle(theme.text).accessibilityAddTraits(.isHeader)
                Text(text).font(.system(size: 14.5)).lineSpacing(3).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
            }
            content
        }
        .frame(width: 440, height: WindowSize.stage.height - 20, alignment: .leading)
        .offset(x: 540)
    }
}

extension WindowModel {
    /// What the first screen is about instead of the names. A pause has its own place at the top.
    var homeState: Out? {
        guard isHome, let out, ![.paused, .offHere, .offAlone].contains(out) else { return nil }
        return out
    }

    /// Two apps that both change the wheel get in each other's way.
    var otherAppRuns: Bool { runtime.logiOptionsRunning }

    func turnMouseOn() {
        guard let device else { return }
        let new = MouseSwitch(devices: devices, store: store).toggled(device.id)
        make(SettingChange.offMice(new, in: store.settings, text: "Glyo works on the \(mouseName) again"))
    }

    /// "Glyo still works on the G304. Click it at the top to change it."
    var stillWorksOn: String {
        let off = MouseSwitch(devices: devices, store: store).offNow
        let others = mice.filter { !off.contains($0.id) }.map { "the \(store.displayName($0))" }
        switch others.count {
        case 0: return ""
        case 1: return "Glyo still works on \(others[0]). Click it at the top to change it."
        default: return "Glyo still works on \(others.dropLast().joined(separator: ", ")) and \(others.last!). Click one at the top to change it."
        }
    }
}
