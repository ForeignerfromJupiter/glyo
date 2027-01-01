import AppKit
import DeviceDatabase
import DeviceKit
import GlyoModel
import SwiftUI
import UniformTypeIdentifiers
import WindowLogic

/// For when something doesn't work: what the mouse sends, and what Glyo knows about it.
struct CheckPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        PageColumn(title: "Check this mouse", detail: "Press and scroll. Each thing the mouse sends shows up here.") {
            TimelineView(.periodic(from: .now, by: 1)) { time in lines(time.date) }
            VStack(alignment: .leading, spacing: 10) {
                Text("What Glyo knows").font(.window13Bold).foregroundStyle(theme.softText).accessibilityAddTraits(.isHeader)
                ForEach(model.knowledge, id: \.self) { Text($0).font(.system(size: 15.5)).foregroundStyle(theme.text).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.top, 2)
            WindowBox {
                door("Numbers for a problem report", "Show") { model.show(.numbers) }
                WindowHair(inset: 14)
                door("Record your scrolling, to compare later", "Record") { model.show(.record) }
            }
            HStack(spacing: 8) {
                CopyButton()
                PushButton(title: "Report a Problem…") { model.app.giveFeedback(.problem) }
            }
        }
        .onChange(of: model.live.lastTurn?.at) { if let turn = model.live.lastTurn { model.turned(turn.way, steps: turn.steps) } }
        .onChange(of: model.wheelSpinsFree) { _, free in if let free { model.noticed(free ? "The wheel spins free now" : "The wheel clicks now") } }
    }

    private func lines(_ now: Date) -> some View {
        WindowBox {
            if let out = model.outText {
                empty("\(out). Nothing can show up here now.")
            } else if model.checkFeed.lines.isEmpty {
                empty("Nothing yet. Press a button or turn the wheel, with the pointer over this window.")
            }
            ForEach(Array(model.checkFeed.shown.enumerated()), id: \.element.id) { i, line in
                let isNew = i == 0
                if i > 0 { WindowHair(inset: 36) }
                HStack(spacing: 12) {
                    Circle().fill(isNew ? theme.action : theme.softText.opacity(0.45)).frame(width: 9, height: 9).overlay { if isNew, let edge = theme.dotSmallEdge { Circle().strokeBorder(edge, lineWidth: 1.25) } }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(line.text).font(.system(size: 13.5, weight: isNew ? .semibold : .regular)).monospacedDigit().foregroundStyle(theme.text)
                        if let detail = line.detail { Text(detail).font(.window12).foregroundStyle(theme.softText) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(CheckFeed.age(of: line.at, at: max(now, line.at))).font(.window12).monospacedDigit().foregroundStyle(theme.softText)
                }
                .padding(.horizontal, 14)
                .frame(height: line.detail == nil ? 38 : 50)
                .accessibilityElement(children: .combine)
            }
        }
        .onChange(of: model.checkFeed.lines.first?.whole) { _, text in if let text { AccessibilityNotification.Announcement(text).post() } }
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.window13).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true).padding(14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func door(_ title: String, _ word: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.window13Bold).foregroundStyle(theme.text)
                Spacer()
                Text(word).font(.window13).foregroundStyle(theme.softText)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.softText)
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
        }
        .buttonStyle(Pressable(.row, radius: 0))
        .accessibilityElement(children: .combine)
    }
}

/// Everything about this mouse as text, for a mail or an issue.
private struct CopyButton: View {
    @Environment(WindowModel.self) private var model
    @State private var done = 0

    var body: some View {
        PushButton(title: done > 0 ? "Copied" : "Copy Everything", icon: done > 0 ? "checkmark" : nil) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(model.everythingAsText, forType: .string)
            done += 1
        }
        .task(id: done) {
            guard done > 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { done = 0 }
        }
    }
}

struct NumbersPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        PageColumn(back: ("Check this mouse", model.back), title: "Numbers for a problem report", detail: "You never need these, unless you report a problem. Nothing personal is in them.") {
            WindowBox {
                ForEach(Array((model.device.map(MouseKnowledge.numbers) ?? []).enumerated()), id: \.offset) { i, number in
                    if i > 0 { WindowHair(inset: 14) }
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(number.name).font(.window13).foregroundStyle(theme.softText).frame(width: 150, alignment: .leading)
                        Text(number.value).font(.window13).foregroundStyle(theme.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .accessibilityElement(children: .combine)
                }
            }
            HStack(spacing: 8) {
                CopyButton()
                if let mouse = model.device, MouseKnowledge.isTaught(mouse) {
                    PushButton(title: "Save What You Taught Glyo to a File…") { model.saveTaughtMouse() }
                }
            }
        }
    }
}

/// Six seconds of scrolling in a file, to hold Glyo's feel against.
struct RecordPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        let recorder = model.app.recorder, isOut = model.out != nil
        PageColumn(back: ("Check this mouse", model.back), title: "Record your scrolling", detail: "Six seconds each, to hold Glyo’s feel against. Only scrolling is in it, never what you type, and it stays on this Mac.") {
            if let out = model.outText { Text("\(out). It can’t be recorded now.").font(.window13).foregroundStyle(theme.softText) }
            WindowBox {
                ForEach(Array(ReferenceRecorder.Reference.allCases.enumerated()), id: \.element) { i, reference in
                    let isSaved = recorder.saved.contains(reference)
                    if i > 0 { WindowHair(inset: 14) }
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(reference.title).font(.window13Bold).foregroundStyle(theme.text)
                                if isSaved { Tick().accessibilityLabel("Saved") }
                            }
                            Text(reference.plainInstructions).font(.window12).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 6)
                        if recorder.recording == reference {
                            Text("\(recorder.secondsLeft) seconds left").font(.window13Bold).monospacedDigit().foregroundStyle(theme.text)
                        } else {
                            PushButton(title: isSaved ? "Record Again" : "Record") { recorder.record(reference) }.disabled(isOut || recorder.recording != nil).accessibilityLabel("\(isSaved ? "Record again" : "Record"): \(reference.title)")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
            PushButton(title: "Show the Recordings in Finder") { recorder.revealFolder() }
        }
    }
}

private extension ReferenceRecorder.Reference {
    var plainInstructions: String {
        switch self {
        case .trackpadGentle: "Flick gently with two fingers a few times, and let it glide to a stop each time."
        case .trackpadHard: "Flick hard with two fingers a few times, and let it glide to a stop each time."
        case .mxSlow: "With the wheel clicking, turn it one click at a time, about twice a second."
        case .mxFreeSpin: "With the wheel spinning free, give it one strong flick and let it run out."
        case .g304Slow: "Turn the wheel one click at a time, about twice a second."
        case .g304Fast: "Spin the wheel quickly for a second, then stop."
        }
    }
}

extension WindowModel {
    /// Why Glyo does nothing, inside a sentence: "but Glyo is paused".
    private var outage: String? {
        switch out {
        case nil: nil
        case .paused: "Glyo is paused"
        case .permission: "Glyo needs permission"
        case .steppedAside: "Glyo stepped aside"
        case .safeMode: "Glyo is in safe mode"
        case .off, .offAlone: "Glyo is off for this mouse"
        case .offHere: "Glyo is off \(scope.inPlace)"
        }
    }

    var knowledge: [String] {
        guard let device else { return [] }
        let numbers = Set(geometry?.parts.flatMap(\.buttons).compactMap(\.number) ?? [])
        return MouseKnowledge.sentences(device, state: devices.logitech[device.id], isSmooth: store.deviceSettings(device.id).smoothScrolling,
                                        buttonsWithJobs: numbers.count { !ButtonJobs.make($0, settings: everywhere).isEmpty }, outage: outage)
    }

    var wheelSpinsFree: Bool? { device.flatMap { devices.logitech[$0.id]?.wheel?.freeSpinning } }

    var everythingAsText: String {
        guard let device else { return app.aboutThisMac() }
        var parts = [mouseName + "\n" + knowledge.joined(separator: "\n"), MouseKnowledge.numbers(device).map { "\($0.name): \($0.value)" }.joined(separator: "\n")]
        if !checkFeed.lines.isEmpty { parts.append("What it sent last\n" + checkFeed.lines.map(\.whole).joined(separator: "\n")) }
        return (parts + [app.aboutThisMac()]).joined(separator: "\n\n")
    }

    func saveTaughtMouse() {
        guard let id = device?.id, let entry = device?.entry else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(entry.id).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try DeviceDatabase.encode(MouseMaker.entry(entry, id: id, in: store.settings)).write(to: url, options: .atomic) } catch { problem = "The file couldn’t be saved. \(error.localizedDescription)" }
    }
}
