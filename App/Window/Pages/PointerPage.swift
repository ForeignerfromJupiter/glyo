import AppKit
import SwiftUI
import WindowLogic

/// How far the pointer goes when you move the mouse. Everything here is for this mouse only.
struct PointerPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    @State private var speed: Double?
    /// The sensor's speed while it's dragged, and until the mouse says it has it.
    @State private var sensor: Int?
    /// Goes up when System Settings may have changed.
    @State private var round = 0

    var body: some View {
        let _ = round, words = model.pointerWords
        PageColumn(title: "Pointer", detail: "How far the pointer goes when you move the mouse.") {
            HStack(spacing: 8) {
                tile(.macsOwn, "Mac’s own", "Follows\nSystem Settings", words)
                tile(.steady, "Steady", "Slow to aim,\nfast to cross", words)
                tile(.exact, "Exact", "Same move,\nsame distance", words)
            }
            // A row for how the pointer looks goes here (part of a later step).
            if let note = words.systemNote { system(note, words) }
            if words.feel == .steady { steady(words) }
            if words.dpi != nil { sensorBox(words) }
            if let note = words.noSensorNote { NoteBox(icon: "computermouse", text: note) }
            if let problem = model.mouseProblem { NoteBox(text: problem) }
            if let reports = words.reports {
                VStack(alignment: .leading, spacing: 6) {
                    SentenceView(sentence: reports)
                    Text("More often feels a touch quicker, but may use more battery.").font(.window13).foregroundStyle(theme.softText)
                }
            }
        }
        .id(model.device?.id)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in round += 1 }
        .onChange(of: words.dpi?.current) { sensor = nil }
    }

    private func tile(_ feel: PointerWords.Feel, _ title: String, _ detail: String, _ words: PointerWords) -> some View {
        let isOn = words.feel == feel
        return Button { model.make(model.pointerWords.choosing(feel)) } label: {
            VStack(spacing: 5) {
                Group {
                    if feel == .macsOwn {
                        Image(systemName: "gearshape.2").font(.system(size: 25)).foregroundStyle(isOn ? theme.onAction : theme.softText)
                    } else {
                        ReachPicture(lengths: feel == .steady ? [0.10, 0.28, 0.56, 1] : [0.22, 0.44, 0.66, 0.88], ink: isOn ? theme.onAction : theme.softText).padding(.horizontal, 14)
                    }
                }
                .frame(height: 40)
                .padding(.top, 12)
                Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(isOn ? theme.onAction : theme.text)
                Text(detail).font(.window12).multilineTextAlignment(.center).foregroundStyle(isOn ? theme.onActionSoft : theme.softText)
                    .frame(height: 32, alignment: .top).padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) { if isOn { Tick().padding(8) } }
        }
        .buttonStyle(Pressable(isOn ? .picked : .tile, radius: 11))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(detail.replacingOccurrences(of: "\n", with: " "))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.make(model.pointerWords.choosing(feel)) }
    }

    @ViewBuilder
    private func system(_ note: String, _ words: PointerWords) -> some View {
        NoteBox(icon: "gearshape", text: note)
        HStack(spacing: 8) {
            if words.offersSteady { PushButton(title: "Use Steady", isMain: true) { model.make(model.pointerWords.choosing(.steady)) } }
            PushButton(title: "Open Mouse Settings…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Mouse-Settings.extension") { NSWorkspace.shared.open(url) }
            }
        }
    }

    private func steady(_ words: PointerWords) -> some View {
        let now = speed ?? words.speed
        return WindowBox {
            // Works when it's let go, so the pointer doesn't change speed under the hand that drags it.
            WindowSlider(title: "Speed", value: PointerWords.speedText(now), low: "Slower", high: "Faster", position: now / 3, step: 1.0 / 30,
                         change: { speed = ($0 * 30).rounded() / 10 }, ended: { isStep in
                             if let speed { model.make(model.pointerWords.settingSpeed(speed), stepOf: isStep ? .pointer : nil) }
                             speed = nil
                         })
                         .padding(13)
            if words.pointsToSensor {
                WindowHair()
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.text).accessibilityHidden(true)
                    Text("That’s the top. To go faster, raise the sensor speed below.").font(.window13).foregroundStyle(theme.softText)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 13)
                .frame(height: 36)
            }
        }
    }

    private func sensorBox(_ words: PointerWords) -> some View {
        let now = sensor ?? words.dpi?.current ?? 0, steps = Double(max((words.dpi?.choices.count ?? 2) - 1, 1))
        return WindowBox {
            VStack(alignment: .leading, spacing: 10) {
                WindowSlider(title: words.sensorTitle, value: "\(now) DPI", low: "Slower", high: "Faster", position: words.sensorPosition(of: now), step: 1 / steps,
                             change: { sensor = model.pointerWords.sensorSpeed(at: $0) }, ended: { isStep in
                                 guard let sensor else { return }
                                 model.make(model.pointerWords.settingSensor(sensor), stepOf: isStep ? .sensor : nil)
                                 Task {
                                     // If the mouse doesn't take it, the slider goes back to what the mouse really has.
                                     try? await Task.sleep(for: .seconds(1.5))
                                     if self.sensor == sensor { self.sensor = nil }
                                 }
                             })
                if let note = words.sensorNote { Text(note).font(.window13).foregroundStyle(theme.softText) }
            }
            .padding(13)
        }
    }
}

/// Four moves of the hand, a little faster each time, and how far the pointer goes.
private struct ReachPicture: View {
    let lengths: [Double]
    let ink: Color
    var body: some View {
        Canvas { context, size in
            for (i, length) in lengths.enumerated() {
                let y = size.height * (0.14 + Double(i) * 0.24)
                var line = Path()
                line.move(to: CGPoint(x: 3, y: y))
                line.addLine(to: CGPoint(x: 3 + (size.width - 12) * length, y: y))
                context.stroke(line, with: .color(ink.opacity(0.85)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Something to know, in a quiet box. Without a picture of its own it needs you: a black "!", not a red one.
struct NoteBox: View {
    @Environment(\.windowTheme) private var theme
    var icon: String?
    let text: String
    var body: some View {
        HStack(spacing: 11) {
            if let icon {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.softText).frame(width: 20).accessibilityHidden(true)
            } else {
                Image(systemName: "exclamationmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(theme.onNotice)
                    .frame(width: 24, height: 24).background(Circle().fill(theme.notice)).accessibilityLabel("Needs you")
            }
            Text(text).font(.window13).lineSpacing(2).foregroundStyle(theme.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(windowShape(11).fill(theme.tile))
    }
}
