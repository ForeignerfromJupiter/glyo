import DeviceKit
import SwiftUI

/// "What exactly is happening": the path a mouse event takes, from the mouse to your apps, with what
/// Glide does at each step. A dot travels along the path whenever live input arrives.
struct SignalPathView: View {
    struct Stage: Identifiable {
        let id: Int
        let symbol: String
        let title: String
        let lines: [String]
        var dimmed = false
    }

    let stages: [Stage]
    /// Changes whenever new input arrives, which sends a dot along the path.
    var pulse: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var travel: CGFloat = 0
    @State private var traveling = false

    var body: some View {
        GeometryReader { proxy in
            let count = CGFloat(stages.count)
            let slot = proxy.size.width / max(count, 1)
            ZStack(alignment: .topLeading) {
                // The line connecting the stage icons.
                Path { p in
                    p.move(to: CGPoint(x: slot / 2, y: 22))
                    p.addLine(to: CGPoint(x: proxy.size.width - slot / 2, y: 22))
                }
                .stroke(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))

                if traveling {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 10, height: 10)
                        .position(x: slot / 2 + travel * (proxy.size.width - slot), y: 22)
                        .accessibilityHidden(true)
                }

                HStack(alignment: .top, spacing: 0) {
                    ForEach(stages) { stage in
                        VStack(spacing: 6) {
                            Image(systemName: stage.symbol)
                                .font(.system(size: 17, weight: .medium))
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(stage.dimmed ? Color.secondary.opacity(0.12) : Color.accentColor.opacity(0.16)))
                                .foregroundStyle(stage.dimmed ? Color.secondary : Color.accentColor)
                                .accessibilityHidden(true)
                            Text(stage.title).font(.callout.weight(.semibold))
                            ForEach(stage.lines, id: \.self) { line in
                                Text(line)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(width: slot)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .frame(height: 150)
        .onChange(of: pulse) { _, _ in sendDot() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("How input travels from your mouse to your apps")
    }

    private func sendDot() {
        guard !reduceMotion, !traveling else { return }
        travel = 0
        traveling = true
        withAnimation(.easeInOut(duration: 0.45)) { travel = 1 } completion: {
            traveling = false
        }
    }
}

extension SignalPathView {
    /// Builds the four stages for one mouse.
    static func stages(device: PointingDevice, logitech: LogitechDeviceState?, glideActive: Bool,
                       smoothScrolling: Bool, remappedButtons: Int) -> [Stage] {
        var mouse: [String] = []
        if let battery = logitech?.battery { mouse.append("Battery \(battery.text)") } else if let percent = device.batteryPercent { mouse.append("Battery \(percent)%") }
        if let wheel = logitech?.wheel { mouse.append("Wheel: \(wheel.mode.title)") }
        if let dpi = logitech?.dpi { mouse.append("\(dpi.current) DPI") }
        if mouse.isEmpty { mouse.append(device.brand ?? "Mouse") }

        var link: [String] = [device.connection.rawValue]
        if let slot = device.receiverSlot { link.append("Slot \(slot)") }
        if let version = device.hidpp?.protocolVersion { link.append("Logitech HID++ \(version)") }
        if !device.isOnline { link = ["Mouse is off or asleep"] }

        var glide: [String] = []
        if !glideActive {
            glide = ["Paused: input passes straight through"]
        } else {
            glide.append(smoothScrolling ? "Smooths the wheel" : "Wheel unchanged")
            if remappedButtons > 0 { glide.append("\(remappedButtons) button\(remappedButtons == 1 ? "" : "s") remapped") }
            if let diverted = logitech?.divertedControls, !diverted.isEmpty {
                glide.append("Took over: " + diverted.map(\.name).joined(separator: ", "))
            }
        }

        let symbol: String = switch device.connection {
        case .bluetooth: "dot.radiowaves.left.and.right"
        case .usb: "cable.connector"
        default: device.connection.isReceiver ? "antenna.radiowaves.left.and.right" : "link"
        }
        return [
            Stage(id: 0, symbol: "computermouse", title: device.name, lines: mouse, dimmed: !device.isOnline),
            Stage(id: 1, symbol: symbol, title: "Connection", lines: link, dimmed: !device.isOnline),
            Stage(id: 2, symbol: "wand.and.rays", title: "Glide", lines: glide, dimmed: !glideActive),
            Stage(id: 3, symbol: "macwindow", title: "Your apps", lines: ["See trackpad-style scrolling and your actions"]),
        ]
    }
}
