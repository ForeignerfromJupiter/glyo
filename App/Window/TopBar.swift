import DeviceKit
import Profiles
import SwiftUI

/// Your mice on the left, what just changed on the right.
struct TopBar: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.windowIsCalm) private var calm
    @Environment(WindowModel.self) private var model

    var body: some View {
        HStack(spacing: 6) {
            if model.mice.isEmpty {
                Text("No mouse connected").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.softText)
            } else {
                mice.layoutPriority(2)
            }
            Spacer(minLength: 6)
            changed.layoutPriority(1)
            if model.out == .paused { PausePill().layoutPriority(2).transition(.opacity) }
            RoundTopButton(icon: "magnifyingglass", title: "Search", isOpen: model.page == .search, action: model.toggleSearch)
                .keyboardShortcut("f", modifiers: .command)
                .disabled(model.device == nil || model.setup != nil)
            RoundTopButton(icon: "gearshape", title: "Glyo itself", isOpen: model.popup?.isAtTheGear == true) { model.toggle(.glyo) }
                .anchorPreference(key: PopupFrameKey.self, value: .bounds) { model.popup?.isAtTheGear == true ? $0 : nil }
        }
        .padding(.leading, 88)
        .padding(.trailing, 14)
        .frame(width: WindowSize.window.width, height: 56)
    }

    private var mice: some View {
        let lines = Dictionary(model.app.deviceLines().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let list = model.mice
        return HStack(spacing: 4) {
            ForEach(list.prefix(4)) { mouse in
                let isPicked = mouse.id == model.device?.id, line = lines[mouse.id]
                // The one that's shown opens what's about the mouse itself.
                Button { if isPicked { model.toggle(.mouse) } else { model.pick(device: mouse.id) } } label: {
                    MouseTab(name: model.store.displayName(mouse), battery: line?.battery, isPicked: isPicked,
                             isOff: MouseSwitch(devices: model.devices, store: model.store).offNow.contains(mouse.id),
                             isAway: !mouse.isOnline, isTight: list.count > 2, isOpen: isPicked && model.popup == .mouse, isNew: mouse.identification == .needsSetup)
                }
                .buttonStyle(Pressable(isPicked ? .quiet : .row, radius: 18))
                .accessibilityAddTraits(isPicked ? .isSelected : [])
                .accessibilityHint(isPicked ? "Its name and its buttons" : "Shows this mouse")
                .anchorPreference(key: PopupFrameKey.self, value: .bounds) { isPicked && model.popup?.isAtTheName == true ? $0 : nil }
            }
        }
    }

    @ViewBuilder
    private var changed: some View {
        // `id`: a new change comes in as a new line, a slider on its way keeps the same one.
        ZStack(alignment: .trailing) {
            if let change = model.visibleChange {
                HStack(spacing: 8) {
                    // Beside a pause there's only room for the button.
                    if model.out != .paused {
                        TickCircle()
                        Text(change.text).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(theme.text).lineLimit(1).truncationMode(.tail)
                            .help(change.text)
                    }
                    Button(action: model.undo) {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.uturn.backward").font(.system(size: 11, weight: .semibold))
                            Text("Undo")
                        }
                        .font(.window13Bold)
                        .foregroundStyle(theme.text)
                        .fixedSize()
                        .padding(.horizontal, 11)
                        .frame(height: 26)
                    }
                    .buttonStyle(UndoPress())
                    .keyboardShortcut("z", modifiers: .command)
                    .help(model.out == .paused ? change.text : "")
                    .accessibilityLabel("Undo: \(change.text)")
                }
                .padding(.leading, model.out == .paused ? 4 : 7)
                .padding(.trailing, 4)
                .modifier(TopPill())
                .id(change.text.split(separator: " ").prefix(3).joined())
                .transition(ComesDown(calm: calm))
            } else if model.justPutBack {
                HStack(spacing: 8) {
                    TickCircle()
                    Text("Put back").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.text)
                }
                .padding(.leading, 7)
                .padding(.trailing, 13)
                .modifier(TopPill())
                .transition(ComesDown(calm: calm))
            }
        }
        .frame(maxWidth: 480, alignment: .trailing)
        .onChange(of: model.visibleChange?.text) { _, text in
            if let text { AccessibilityNotification.Announcement(text).post() }
        }
        .onChange(of: model.justPutBack) { _, done in
            if done { AccessibilityNotification.Announcement("Put back").post() }
        }
    }
}

/// Glyo is paused: how long still, and the way back.
private struct PausePill: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    /// Goes up when the pause was made longer, so it says so at once.
    @State private var round = 0

    var body: some View {
        // The app keeps the time. This only reads it, and the minutes are never more than a few seconds behind.
        TimelineView(.periodic(from: .now, by: 5)) { _ in
            let _ = round, pause = model.app.pause()
            HStack(spacing: 8) {
                ZStack {
                    Circle().strokeBorder(theme.tile, lineWidth: 2.5)
                    if let fraction = pause?.fraction {
                        Circle().inset(by: 1.25).trim(from: 0, to: fraction).stroke(theme.mark, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                    }
                    Image(systemName: "pause.fill").font(.system(size: 8.5)).foregroundStyle(theme.mark)
                }
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
                Text(pause?.left.map { "Paused, \($0)" } ?? "Glyo is paused").font(.system(size: 13.5, weight: .semibold)).monospacedDigit().foregroundStyle(theme.text).fixedSize()
                if pause?.fraction != nil {
                    PushButton(title: "+15 min", height: 28) { model.app.extendPause(); round += 1 }.accessibilityLabel("Pause 15 minutes longer")
                }
                PushButton(title: "Resume now", isMain: true, height: 28, action: model.app.resume)
            }
            .padding(.leading, 7)
            .padding(.trailing, 5)
            .frame(height: 38)
            .background(Capsule(style: .circular).fill(theme.panel))
            .overlay(Capsule(style: .circular).strokeBorder(theme.edge, lineWidth: 1))
        }
    }
}

private struct TopPill: ViewModifier {
    @Environment(\.windowTheme) private var theme
    func body(content: Content) -> some View {
        content.frame(height: 34).background(Capsule(style: .circular).fill(theme.tile))
    }
}

private struct UndoPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(label: configuration.label, isPressed: configuration.isPressed) }

    private struct Face<Label: View>: View {
        @Environment(\.windowTheme) private var theme
        let label: Label, isPressed: Bool
        @State private var isOver = false
        var body: some View {
            label.background(Capsule(style: .circular).fill(isPressed ? theme.panelDown : isOver ? theme.panelOver : theme.panel))
                .overlay(Capsule(style: .circular).strokeBorder(isPressed || isOver ? theme.hairOver : theme.edge, lineWidth: 0.75))
                .contentShape(Capsule(style: .circular)).modifier(KeyboardLine(radius: 13)).onHover { isOver = $0 }
        }
    }
}

/// What changed comes down 8 points and fades in. The old one just goes.
private struct ComesDown: Transition {
    let calm: Bool
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .animation(phase == .didDisappear ? .easeOut(duration: 0.08) : .easeOut(duration: 0.18)) { $0.opacity(phase.isIdentity ? 1 : 0) }
            .animation(.timingCurve(0.22, 0.8, 0.3, 1, duration: 0.22)) { $0.offset(y: phase == .willAppear && !calm ? -8 : 0) }
            .allowsHitTesting(phase != .didDisappear)
    }
}

struct RoundTopButton: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let icon: String
    let title: String
    var isOpen = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(!isEnabled ? theme.offText : isOpen ? theme.onAction : theme.text).frame(width: 34, height: 34)
        }
        .buttonStyle(Pressable(isOpen ? .picked : .quiet, radius: 17))
        .help(title)
        .accessibilityLabel(title)
    }
}

/// One mouse: its name, and its battery.
private struct MouseTab: View {
    @Environment(\.windowTheme) private var theme
    let name: String
    let battery: DeviceLine.Battery?
    let isPicked: Bool, isOff: Bool, isAway: Bool, isTight: Bool, isOpen: Bool, isNew: Bool

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "computermouse.fill").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isOff ? theme.softText : theme.onAction)
                .frame(width: 26, height: 26)
                .background { if isOff { Circle().strokeBorder(theme.softText, lineWidth: 1.5) } else { OrangeCircle() } }
            Text(name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                .frame(maxWidth: isTight ? 110 : 220, alignment: .leading).fixedSize(horizontal: !isTight, vertical: false)
            if isOff {
                Text("Glyo is off").font(.window12).foregroundStyle(theme.softText)
            } else if isAway {
                Text("Off or asleep").font(.window12).foregroundStyle(theme.softText)
            } else if let battery {
                if battery.isLow { Text("Battery low").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.warning) }
                HStack(spacing: 4) {
                    Text(battery.text).font(.window12).monospacedDigit()
                    Image(systemName: symbol(battery)).font(.system(size: 13))
                }
                .fontWeight(battery.isLow ? .semibold : .regular)
                .foregroundStyle(battery.isLow ? theme.onWarning : theme.softText)
                .padding(.horizontal, battery.isLow ? 7 : 0)
                .frame(height: battery.isLow ? 22 : nil)
                .background { if battery.isLow { Capsule(style: .circular).fill(theme.warningFill) } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Battery \(battery.text)\(battery.charging ? ", charging" : "")")
            }
            if isNew, !isOff { Text("New").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.text) }
            if isPicked { Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.softText).padding(.leading, -2) }
        }
        .fixedSize()
        .padding(.leading, 5)
        .padding(.trailing, 12)
        .frame(height: 36)
        // The mouse can stand behind it.
        .background { if !isPicked { Capsule(style: .circular).fill(theme.page.opacity(0.92)) } }
    }

    private func symbol(_ b: DeviceLine.Battery) -> String {
        if b.charging { return "battery.100percent.bolt" }
        guard let percent = b.percent else { return b.isLow ? "battery.25percent" : "battery.75percent" }
        return percent <= 15 ? "battery.25percent" : percent < 63 ? "battery.50percent" : "battery.75percent"
    }
}
