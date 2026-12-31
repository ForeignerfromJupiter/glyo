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
            // Search and Glyo's own settings come in a later part. Plainly off until then.
            RoundTopButton(icon: "magnifyingglass", title: "Search")
            RoundTopButton(icon: "gearshape", title: "Glyo itself")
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
                Button { model.pick(device: mouse.id) } label: {
                    MouseTab(name: model.store.displayName(mouse), battery: line?.battery, isPicked: isPicked,
                             isOff: MouseSwitch(devices: model.devices, store: model.store).offNow.contains(mouse.id),
                             isAway: !mouse.isOnline, isTight: list.count > 2)
                }
                .buttonStyle(Pressable(isPicked ? .quiet : .row, radius: 18))
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private var changed: some View {
        // `id`: a new change comes in as a new line, a slider on its way keeps the same one.
        ZStack(alignment: .trailing) {
            if let change = model.visibleChange {
                HStack(spacing: 8) {
                    TickCircle()
                    Text(change.text).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(theme.text).lineLimit(1).truncationMode(.tail)
                        .help(change.text)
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
                    .accessibilityLabel("Undo: \(change.text)")
                }
                .padding(.leading, 7)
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

private struct TopPill: ViewModifier {
    @Environment(\.windowTheme) private var theme
    func body(content: Content) -> some View {
        content.frame(height: 34).background(Capsule().fill(theme.tile))
    }
}

private struct UndoPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(label: configuration.label, isPressed: configuration.isPressed) }

    private struct Face<Label: View>: View {
        @Environment(\.windowTheme) private var theme
        let label: Label, isPressed: Bool
        @State private var isOver = false
        var body: some View {
            label.background(Capsule().fill(isPressed ? theme.panelDown : isOver ? theme.panelOver : theme.panel))
                .overlay(Capsule().strokeBorder(isPressed || isOver ? theme.hairOver : theme.edge, lineWidth: 0.75))
                .contentShape(Capsule()).modifier(KeyboardLine(radius: 13)).onHover { isOver = $0 }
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
    let icon: String
    let title: String
    var body: some View {
        Button {} label: {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(theme.offText).frame(width: 34, height: 34)
        }
        .buttonStyle(Pressable(.quiet, radius: 17))
        .disabled(true)
        .help("\(title) isn’t ready yet")
        .accessibilityLabel(title)
    }
}

/// One mouse: its name, and its battery.
private struct MouseTab: View {
    @Environment(\.windowTheme) private var theme
    let name: String
    let battery: DeviceLine.Battery?
    let isPicked: Bool, isOff: Bool, isAway: Bool, isTight: Bool

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "computermouse.fill").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isOff ? theme.softText : theme.onAction)
                .frame(width: 26, height: 26)
                .background { if isOff { Circle().strokeBorder(theme.softText, lineWidth: 1.5) } else { Circle().fill(theme.action) } }
            Text(name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                .frame(maxWidth: isTight ? 110 : 220, alignment: .leading).fixedSize(horizontal: !isTight, vertical: false)
            if isOff {
                Text("Glyo is off").font(.window12).foregroundStyle(theme.softText)
            } else if isAway {
                Text("Asleep").font(.window12).foregroundStyle(theme.softText)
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
                .background { if battery.isLow { Capsule().fill(theme.warningFill) } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Battery \(battery.text)\(battery.charging ? ", charging" : "")")
            }
        }
        .fixedSize()
        .padding(.leading, 5)
        .padding(.trailing, 12)
        .frame(height: 36)
        // The mouse can stand behind it.
        .background { if !isPicked { Capsule().fill(theme.page.opacity(0.92)) } }
    }

    private func symbol(_ b: DeviceLine.Battery) -> String {
        if b.charging { return "battery.100percent.bolt" }
        guard let percent = b.percent else { return b.isLow ? "battery.25percent" : "battery.75percent" }
        return percent <= 15 ? "battery.25percent" : percent < 63 ? "battery.50percent" : "battery.75percent"
    }
}
