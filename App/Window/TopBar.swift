import AppKit
import DeviceKit
import Profiles
import SwiftUI
import WindowLogic

/// Your mice on the left, what just changed on the right. Search, the gear and Resume now are always there: with little room
/// the names of the mice give way, then mice go in a list.
struct TopBar: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.windowIsCalm) private var calm
    @Environment(WindowModel.self) private var model

    var body: some View {
        HStack(spacing: 6) {
            if model.mice.isEmpty {
                Text("No mouse connected").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.softText)
            } else {
                mice.layoutPriority(1)
            }
            Spacer(minLength: 6)
            changed
            if model.out == .paused { PausePill().fixedSize().layoutPriority(2).transition(.opacity) }
            RoundTopButton(icon: "magnifyingglass", title: "Search", isOpen: model.page == .search, action: model.toggleSearch)
                .layoutPriority(2)
                .keyboardShortcut("f", modifiers: .command)
                .disabled(model.device == nil || model.setup != nil)
            RoundTopButton(icon: "gearshape", title: "Glyo itself", isOpen: model.popup?.isAtTheGear == true) { model.toggle(.glyo) }
                .layoutPriority(2)
                .anchorPreference(key: PopupFrameKey.self, value: .bounds) { model.popup?.isAtTheGear == true ? $0 : nil }
        }
        .padding(.leading, 88)
        .padding(.trailing, 14)
        .frame(width: WindowSize.window.width, height: 56)
    }

    private var mice: some View {
        let lines = Dictionary(model.app.deviceLines().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let off = MouseSwitch(devices: model.devices, store: model.store).offNow, list = model.mice
        return ViewThatFits(in: .horizontal) {
            ForEach(MouseRow.narrowing(count: list.count, picked: list.firstIndex { $0.id == model.device?.id }), id: \.self) { row in
                HStack(spacing: 4) {
                    ForEach(row.shown, id: \.self) { i in tab(list[i], lines[list[i].id]?.battery, isOff: off.contains(list[i].id), row.names) }
                    if row.hidden > 0 {
                        let isLow = list.indices.contains { i in
                            !row.shown.contains(i) && !off.contains(list[i].id) && list[i].isOnline && lines[list[i].id]?.battery?.isLow == true
                        }
                        more(row.hidden, isLow: isLow)
                    }
                }
            }
        }
    }

    private func tab(_ mouse: PointingDevice, _ battery: DeviceLine.Battery?, isOff: Bool, _ names: MouseRow.Names) -> some View {
        let isPicked = mouse.id == model.device?.id
        let tab = MouseTab(name: model.store.displayName(mouse), battery: battery, isPicked: isPicked, isOff: isOff, isAway: !mouse.isOnline, names: names,
                           isOpen: isPicked && model.popup == .mouse, isNew: mouse.identification == .needsSetup, isBesideAPage: !model.isHome)
        // The one that's shown opens what's about the mouse itself.
        return Button { if isPicked { model.toggle(.mouse) } else { model.pick(device: mouse.id) } } label: { tab }
            .buttonStyle(Pressable(isPicked ? .quiet : .row, radius: 18))
            .help(names == .whole ? "" : tab.spoken)
            .accessibilityLabel(tab.spoken)
            .accessibilityAddTraits(isPicked ? .isSelected : [])
            .accessibilityHint(isPicked ? "Its name and its buttons" : "Shows this mouse")
            .anchorPreference(key: PopupFrameKey.self, value: .bounds) { isPicked && model.popup?.isAtTheName == true ? $0 : nil }
    }

    private func more(_ count: Int, isLow: Bool) -> some View {
        Button { model.toggle(.moreMice) } label: {
            HStack(spacing: 6) {
                Text("\(count) more").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.text)
                Image(systemName: model.popup == .moreMice ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.softText)
            }
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background { Capsule(style: .circular).fill(theme.page) }
            .overlay(alignment: .topTrailing) {
                if isLow { Circle().fill(theme.warningFill).frame(width: 10, height: 10).overlay(Circle().strokeBorder(theme.page, lineWidth: 1.5)).offset(x: -3, y: 3) }
            }
        }
        .buttonStyle(Pressable(.row, radius: 18))
        .accessibilityLabel("\(count) more \(count == 1 ? "mouse" : "mice")\(isLow ? ", battery low" : "")")
        .anchorPreference(key: PopupFrameKey.self, value: .bounds) { model.popup == .moreMice ? $0 : nil }
    }

    @ViewBuilder
    private var changed: some View {
        // `id`: a new change comes in as a new line, a slider on its way keeps the same one.
        ZStack(alignment: .trailing) {
            if let note = model.note {
                HStack(spacing: 8) {
                    TickCircle()
                    Text(note).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.text).lineLimit(1).truncationMode(.middle)
                }
                .padding(.leading, 7)
                .padding(.trailing, 13)
                .modifier(TopPill())
                .transition(ComesDown(calm: calm))
            } else if let change = model.visibleChange {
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
            }
        }
        // Always the same room, so the mice don't move when something changes.
        .frame(minWidth: model.out == .paused ? 84 : 230, maxWidth: 480, alignment: .trailing)
        .onChange(of: model.visibleChange?.text) { _, text in
            if let text { AccessibilityNotification.Announcement(text).post() }
        }
        .onChange(of: model.note) { _, note in
            if let note { AccessibilityNotification.Announcement(note).post() }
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

/// One mouse: its name, and its battery. With little room the name is cut.
private struct MouseTab: View {
    @Environment(\.windowTheme) private var theme
    let name: String
    let battery: DeviceLine.Battery?
    let isPicked: Bool, isOff: Bool, isAway: Bool
    let names: MouseRow.Names
    let isOpen: Bool, isNew: Bool
    /// With a page open there's less room: the other mice only say what you have to know.
    let isBesideAPage: Bool

    /// How wide the name may be.
    private var most: Double {
        switch names { case .whole: 220; case .short: 110; case .shorter: 72 }
    }
    /// Only what matters most beside the name.
    private var isBrief: Bool { names == .shorter }

    /// Everything it says when there's room, also for VoiceOver.
    var spoken: String {
        var all = [name]
        if isOff { all.append("Glyo is off") } else if isAway { all.append("Off or asleep") } else if let battery {
            all.append("battery \(battery.text)\(battery.isLow ? ", low" : "")\(battery.charging ? ", charging" : "")")
        }
        if isNew, !isOff { all.append("new") }
        return all.joined(separator: ", ")
    }

    var body: some View {
        let low = battery?.isLow == true && !isOff && !isAway
        HStack(spacing: 9) {
            Image(systemName: "computermouse.fill").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isOff ? theme.softText : theme.onAction)
                .frame(width: 26, height: 26)
                .background { if isOff { Circle().strokeBorder(theme.softText, lineWidth: 1.5) } else { OrangeCircle() } }
                .opacity(isAway && isBrief ? 0.5 : 1)
            let font = NSFont.systemFont(ofSize: 13.5, weight: .semibold), width = (name as NSString).size(withAttributes: [.font: font]).width
            Text(name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1).truncationMode(.tail)
                .frame(width: min(width.rounded(.up) + 1, most), alignment: .leading)
            if isOff {
                if !isBrief { Text("Glyo is off").font(.window12).foregroundStyle(theme.softText) }
            } else if isAway {
                if !isBrief { Text("Off or asleep").font(.window12).foregroundStyle(theme.softText) }
            } else if let battery, low || (!isBrief && (isPicked || !isBesideAPage)) {
                if low, names == .whole { Text("Battery low").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.warning) }
                HStack(spacing: 4) {
                    Text(battery.text).font(.window12).monospacedDigit()
                    Image(systemName: symbol(battery)).font(.system(size: 13))
                }
                .fontWeight(low ? .semibold : .regular)
                .foregroundStyle(low ? theme.onWarning : theme.softText)
                .padding(.horizontal, low ? 7 : 0)
                .frame(height: low ? 22 : nil)
                .background { if low { Capsule(style: .circular).fill(theme.warningFill) } }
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
