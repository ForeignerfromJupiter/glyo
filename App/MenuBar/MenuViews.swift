import DeviceKit
import GlyoModel
import SwiftUI

/// The drawn part of the menu bar menu (Dec 31, version A that Ashik picked). Purple means Glyo is on, grey means off
/// or paused, and red means low battery; the words always say it too.
enum MenuStyle {
    static let width: CGFloat = 300
    static let inset: CGFloat = 14
    static let purple = Color(red: 0.353, green: 0.294, blue: 0.941)

    static func ring(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(red: 0.62, green: 0.61, blue: 1) : purple }
    static func warning(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1, green: 0.52, blue: 0.46) : Color(red: 0.76, green: 0.13, blue: 0.10)
    }
    static func soft(_ scheme: ColorScheme) -> Color { scheme == .dark ? .white.opacity(0.74) : .black.opacity(0.66) }
    static func text(_ scheme: ColorScheme) -> Color { scheme == .dark ? .white.opacity(0.94) : .black.opacity(0.88) }
    static func tile(_ scheme: ColorScheme, lit: Bool) -> Color {
        scheme == .dark ? .white.opacity(lit ? 0.16 : 0.085) : .black.opacity(lit ? 0.11 : 0.055)
    }
    static func well(_ scheme: ColorScheme) -> Color { scheme == .dark ? .white.opacity(0.13) : .black.opacity(0.09) }
}

/// The device lines at the top.
struct MenuDevicesView: View {
    let model: MenuModel

    var body: some View {
        VStack(spacing: 0) {
            if !model.hasMouse { NoMouseLine() }
            ForEach(model.devices) { line in
                DeviceLineView(line: line, isFocused: model.focus == .device(line.id)) { model.clickDevice(line) }
            }
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity)
        .frame(minWidth: MenuStyle.width)
    }
}

/// Pause, "only in this app", the time choices, the countdown, or what's wrong.
struct MenuControlsView: View {
    let model: MenuModel

    var body: some View {
        VStack(spacing: 0) {
            if model.otherMouseApp {
                LineLayout(name: "Another mouse app is running", detail: "Quit it if scrolling feels odd") { WarningMark() } trailing: { EmptyView() }
            }
            switch model.controls {
            case .tiles(let app): tiles(app)
            case .choosing(let choices, let last): ChoosingView(model: model, choices: choices, last: last)
            case .paused(let paused): pausedCard(paused)
            case .trouble(let trouble): troubleCard(trouble)
            case .none: EmptyView()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minWidth: MenuStyle.width)
    }

    private func tiles(_ app: MenuModel.AppTile?) -> some View {
        HStack(spacing: 8) {
            TileButton(symbol: "pause.fill", title: "Pause", detail: "Pick how long", isFocused: model.focus == .pause) { model.choosePause() }
            if let app {
                TileButton(symbol: app.isOff ? "play.fill" : "macwindow", title: app.isOff ? "Turn back on" : "Turn off",
                           detail: app.isOff ? "Off in \(app.name)" : "Only in \(app.name)", isPurple: app.isOff,
                           isFocused: model.focus == .app) { model.toggleApp(app) }
            }
        }
        .padding(.horizontal, MenuStyle.inset)
        .padding(.top, 5)
        .padding(.bottom, 6)
    }

    private func pausedCard(_ paused: MenuModel.Paused) -> some View {
        MenuCard(title: paused.title, detail: paused.detail) {
            CountdownRing(fraction: paused.fraction)
        } buttons: {
            CardButton(title: "Resume now", symbol: "play.fill", isMain: true, isFocused: model.focus == .resume) { model.resume() }
            if paused.fraction != nil {
                CardButton(title: "+15 min", isMain: false, isFocused: model.focus == .extend) { model.extend() }
                    .accessibilityLabel("Pause 15 minutes longer")
                    .frame(width: 82)
            }
        }
    }

    private func troubleCard(_ trouble: MenuModel.Trouble) -> some View {
        let (title, detail, button): (String, String, String) = switch trouble {
        case .permission: ("Glyo needs permission", "macOS isn’t letting it work yet", "Allow in System Settings…")
        case .steppedAside: ("Glyo stepped aside", "macOS kept interrupting it", "Turn Glyo back on")
        case .safeMode: ("Glyo is in safe mode", "It’s leaving your mouse alone", "Turn Glyo back on")
        }
        return MenuCard(title: title, detail: detail) { WarningMark(size: 38) } buttons: {
            CardButton(title: button, isMain: true, isFocused: model.focus == .fix) { model.fix(trouble) }
        }
    }
}

// MARK: Device lines

private struct LineLayout<Icon: View, Trailing: View>: View {
    let name: String
    let detail: String
    var isDim = false
    var isWarning = false
    @ViewBuilder let icon: Icon
    @ViewBuilder let trailing: Trailing
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 11) {
            icon.frame(width: 34, height: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(name).font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isDim ? MenuStyle.soft(scheme) : MenuStyle.text(scheme))
                Text(detail).font(.system(size: 12))
                    .foregroundStyle(isWarning ? MenuStyle.warning(scheme) : MenuStyle.soft(scheme))
            }
            .lineLimit(1)
            .truncationMode(.middle)
            Spacer(minLength: 0)
            trailing.fixedSize()
        }
        .padding(.horizontal, MenuStyle.inset)
        .frame(height: 46)
        .accessibilityElement(children: .combine)
    }
}

private struct DeviceLineView: View {
    let line: DeviceLine
    let isFocused: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if line.click == .turnOff || line.click == .turnOn {
            Button(action: action) { content.background(highlight).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
                .accessibilityHint(hint)
        } else {
            content
        }
    }

    private var isLit: Bool { hovering || isFocused }

    private var hint: String {
        let base = line.click == .turnOff ? "Click to turn off" : "Click to turn on"
        return line.together.isEmpty ? base : base + ", with " + line.together.joined(separator: " and ")
    }

    private var highlight: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(isLit ? MenuStyle.tile(scheme, lit: false) : .clear)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
    }

    private var content: some View {
        LineLayout(name: line.name, detail: isLit ? hint : line.detail, isDim: line.look == .asleep, isWarning: line.isLow && !isLit) {
            icon
        } trailing: {
            if line.click == .setUp {
                Button(action: action) {
                    Text("Set Up…").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(Capsule().fill(MenuStyle.purple))
                        .overlay(Capsule().strokeBorder(.primary.opacity(isFocused || hovering ? 0.8 : 0), lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
            } else if let battery = line.battery {
                BatteryLabel(battery: battery)
            }
        }
    }

    @ViewBuilder private var icon: some View {
        let soft = MenuStyle.soft(scheme)
        switch line.look {
        case .on:
            symbol("computermouse.fill", size: 15, color: .white).background(Circle().fill(MenuStyle.purple))
        case .off:
            symbol("computermouse.fill", size: 15, color: soft).background(Circle().fill(MenuStyle.well(scheme)))
        case .asleep:
            symbol("moon.fill", size: 13, color: soft).background(Circle().fill(MenuStyle.well(scheme)))
        case .untouched:
            symbol(line.kind == .trackpad ? "rectangle.and.hand.point.up.left.fill" : "magicmouse.fill", size: 14, color: soft)
                .overlay(Circle().strokeBorder(soft.opacity(0.75), lineWidth: 1.25))
        }
    }

    private func symbol(_ name: String, size: CGFloat, color: Color) -> some View {
        Image(systemName: name).font(.system(size: size)).foregroundStyle(color).frame(width: 34, height: 34)
    }
}

private struct NoMouseLine: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        LineLayout(name: "No mouse connected", detail: "Glyo starts when you connect one") {
            Image(systemName: "computermouse").font(.system(size: 15)).foregroundStyle(MenuStyle.soft(scheme)).frame(width: 34, height: 34)
                .overlay(Circle().strokeBorder(MenuStyle.soft(scheme), style: StrokeStyle(lineWidth: 1.25, dash: [3.2, 3])))
        } trailing: { EmptyView() }
    }
}

private struct BatteryLabel: View {
    let battery: DeviceLine.Battery
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 5) {
            Text(battery.text).font(.system(size: 12.5, weight: battery.isLow ? .semibold : .regular)).monospacedDigit()
            if let symbol = Self.symbol(battery) {
                Image(systemName: symbol).symbolRenderingMode(.monochrome).font(.system(size: 14))
            }
        }
        .foregroundStyle(battery.isLow ? MenuStyle.warning(scheme) : MenuStyle.soft(scheme))
        .accessibilityElement()
        .accessibilityLabel("Battery \(battery.text)" + (battery.charging ? ", charging" : ""))
    }

    static func symbol(_ battery: DeviceLine.Battery) -> String? {
        if battery.charging { return "battery.100percent.bolt" }
        guard let percent = battery.percent else { return nil }
        return switch percent {
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

private struct WarningMark: View {
    var size: CGFloat = 34
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 15)).foregroundStyle(MenuStyle.warning(scheme))
            .frame(width: size, height: size)
            .background(Circle().fill(MenuStyle.well(scheme)))
            .accessibilityHidden(true)
    }
}

// MARK: Buttons and cards

private struct TileButton: View {
    let symbol: String
    let title: String
    let detail: String
    var isPurple = false
    let isFocused: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isPurple ? .white : MenuStyle.text(scheme))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(isPurple ? MenuStyle.purple : MenuStyle.well(scheme)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(MenuStyle.text(scheme))
                    Text(detail).font(.system(size: 12)).foregroundStyle(MenuStyle.soft(scheme))
                }
                .lineLimit(1)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(MenuStyle.tile(scheme, lit: hovering || isFocused)))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct ChoosingView: View {
    let model: MenuModel
    let choices: [MenuModel.Choice]
    let last: PauseLength
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Pause for how long?").font(.system(size: 13, weight: .semibold)).foregroundStyle(MenuStyle.text(scheme))
                Spacer()
                Button { model.cancelChoosing() } label: {
                    Image(systemName: "xmark").font(.system(size: 10.5, weight: .bold)).foregroundStyle(MenuStyle.soft(scheme))
                        .frame(width: 24, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Don’t pause")
            }
            .padding(.trailing, -6)
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(Array(stride(from: 0, to: choices.count, by: 2)), id: \.self) { i in
                    GridRow { ForEach(choices[i..<min(i + 2, choices.count)]) { choice in ChoiceButton(choice: choice, isLit: choice.length == last, isFocused: model.focus == .choice(choice.length)) { model.pause(choice.length) } } }
                }
            }
            HStack(spacing: 5) {
                Text(EmergencyHotKey.displayString).font(.system(size: 12, weight: .medium)).foregroundStyle(MenuStyle.text(scheme))
                Text("pauses right away").font(.system(size: 12)).foregroundStyle(MenuStyle.soft(scheme))
            }
            .padding(.top, 2)
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, MenuStyle.inset)
        .padding(.top, 7)
        .padding(.bottom, 6)
    }
}

private struct ChoiceButton: View {
    let choice: MenuModel.Choice
    let isLit: Bool
    let isFocused: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        Button(action: action) {
            VStack(spacing: 1) {
                Text(choice.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(isLit ? .white : MenuStyle.text(scheme))
                Text(choice.detail).font(.system(size: 12)).foregroundStyle(isLit ? .white : MenuStyle.soft(scheme))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(shape.fill(isLit ? MenuStyle.purple : MenuStyle.tile(scheme, lit: hovering || isFocused)))
            .overlay(shape.strokeBorder(.white.opacity(isLit && (hovering || isFocused) ? 0.55 : 0), lineWidth: 1.5))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct MenuCard<Icon: View, Buttons: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let icon: Icon
    @ViewBuilder let buttons: Buttons
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                icon.frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(MenuStyle.text(scheme)).monospacedDigit()
                    Text(detail).font(.system(size: 12)).foregroundStyle(MenuStyle.soft(scheme))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) { buttons }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(MenuStyle.tile(scheme, lit: false)))
        .padding(.horizontal, MenuStyle.inset)
        .padding(.top, 5)
        .padding(.bottom, 6)
    }
}

private struct CardButton: View {
    let title: String
    var symbol: String?
    let isMain: Bool
    let isFocused: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11)).accessibilityHidden(true) }
                Text(title)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isMain ? .white : MenuStyle.text(scheme))
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(shape.fill(isMain ? MenuStyle.purple : MenuStyle.well(scheme)))
            .overlay(shape.strokeBorder(.primary.opacity(hovering || isFocused ? 0.5 : 0), lineWidth: 1.5))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct CountdownRing: View {
    let fraction: Double?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Circle().stroke(MenuStyle.well(scheme), lineWidth: 4)
            if let fraction {
                Circle().trim(from: 0, to: fraction)
                    .stroke(MenuStyle.ring(scheme), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Image(systemName: "pause.fill").font(.system(size: 13)).foregroundStyle(MenuStyle.text(scheme))
        }
        .padding(2)
        .accessibilityHidden(true)
    }
}
