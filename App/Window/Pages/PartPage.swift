import GlyoModel
import SwiftUI
import WindowLogic

/// What a part does, to read. Changing it here comes in the next part, so until then it points to today's settings.
struct PartPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let part: MousePart

    var body: some View {
        PageColumn(title: part.name, detail: detail) {
            switch part.kind {
            case .sideButtons: SideButtonGrid(part: part)
            case .otherButtons:
                WindowBox {
                    ForEach(Array(part.buttons.enumerated()), id: \.offset) { i, button in
                        if i > 0 { WindowHair(inset: 62) }
                        let jobs = button.number.map { ButtonJobs.make($0, settings: model.store.settings) } ?? []
                        JobRow(how: button.name, what: jobs.isEmpty ? "As the mouse came" : jobs.count == 1 ? jobs[0].what : "\(jobs.count) jobs",
                               picture: PartSummary([jobs.isEmpty || model.out != nil ? .came("") : .glyo("")], picture: jobs.first?.action.map { .action($0) } ?? .symbol("hand.tap")))
                    }
                }
            case .pointer, .thumbWheel: lines
            default: if part.isLocked { lines } else { jobs }
            }
            if !part.isLocked { note }
        }
    }

    private var detail: String? {
        switch part.kind {
        case .sideButtons: "Press one on your mouse and it’s picked here, so you don’t have to count."
        case .pointer: "How the arrow moves when you move the mouse."
        case .thumbWheel: nil
        case _ where part.isLocked: "This button works inside the mouse, so Glyo can’t change it."
        default: model.out == nil ? "Press it on your mouse and it lights up here. Move the pointer off this window to use it for real." : nil
        }
    }

    private var jobs: some View {
        let number = part.buttons.first?.number ?? -1, jobs = ButtonJobs.make(number, settings: model.store.settings), on = model.out == nil
        let summary = model.summary(part)
        return WindowBox {
            if !jobs.contains(where: { $0.way == .press }) {
                // A press still does what it always did.
                let natural = PartSummary.make(MousePart(kind: part.kind, spots: part.spots, buttons: part.buttons), settings: GlyoSettings(), deviceID: "", glyoOn: false)
                JobRow(how: "Press", what: natural.lines[0].text, picture: natural)
            }
            ForEach(Array(jobs.enumerated()), id: \.offset) { i, job in
                if i > 0 || !jobs.contains(where: { $0.way == .press }) { WindowHair(inset: 62) }
                JobRow(how: job.how, what: job.what.prefix(1).uppercased() + job.what.dropFirst(),
                       picture: PartSummary([.init("", byGlyo: on)], picture: job.action.map { $0 == .actionRing ? .ring : .action($0) } ?? (job.way == .move ? summary.picture : .symbol("arrow.up.and.down"))))
            }
        }
    }

    private var lines: some View {
        let summary = model.summary(part)
        return WindowBox {
            ForEach(Array(summary.lines.enumerated()), id: \.offset) { i, line in
                if i > 0 { WindowHair(inset: 62) }
                JobRow(how: nil, what: line.text, picture: PartSummary([line], picture: summary.picture))
            }
        }
    }

    private var note: some View {
        HStack(spacing: 10) {
            Text("You can’t change this here yet.").font(.window13).foregroundStyle(theme.softText)
            Spacer()
            PushButton(title: "Change in Settings…", height: 28, action: model.app.openSettings)
        }
    }
}

struct JobRow: View {
    @Environment(\.windowTheme) private var theme
    let how: String?
    let what: String
    let picture: PartSummary
    var body: some View {
        HStack(spacing: 12) {
            JobPicture(summary: picture, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                if let how { Text(how).font(.window12).foregroundStyle(theme.softText) }
                Text(what).font(.system(size: 16, weight: .semibold)).foregroundStyle(picture.isFilled ? theme.mark : theme.text).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: 62)
        .accessibilityElement(children: .combine)
    }
}

/// Every side button with its number, as on the drawing.
private struct SideButtonGrid: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let part: MousePart

    var body: some View {
        let half = (part.buttons.count + 1) / 2, locked = part.buttons.count { $0.number == nil }
        DotLegend(glyoIsOut: model.outText)
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 8) { ForEach(part.buttons.prefix(half), id: \.spot, content: cell) }
            VStack(spacing: 8) { ForEach(part.buttons.dropFirst(half), id: \.spot, content: cell) }
        }
        if locked > 0 {
            Text("The ones with a lock work inside the mouse, so they keep what they do.").font(.window13).foregroundStyle(theme.softText)
        }
    }

    private func cell(_ button: MousePart.Button) -> some View {
        let jobs = button.number.map { ButtonJobs.make($0, settings: model.store.settings) } ?? []
        let isOn = !jobs.isEmpty && model.out == nil, isPicked = button.number != nil && button.number == model.pickedButton
        let what = jobs.count > 1 ? "\(jobs.count) jobs" : jobs.first?.what ?? (button.number == 3 ? "Goes back" : button.number == 4 ? "Goes forward" : "As the mouse came")
        return HStack(spacing: 10) {
            Text(String(button.spot.dropFirst(4))).font(.system(size: 13, weight: .bold)).foregroundStyle(isOn ? theme.onAction : theme.softText)
                .frame(width: 28, height: 28)
                .background(Circle().fill(isOn ? theme.action : .clear))
                .overlay(Circle().strokeBorder(isOn ? .clear : theme.softText, lineWidth: 1.5))
            Text(what).font(.system(size: 13, weight: isOn ? .semibold : .regular)).foregroundStyle(isOn ? theme.mark : theme.softText).lineLimit(1)
            Spacer(minLength: 0)
            if button.number == nil { Image(systemName: "lock.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.softText).accessibilityLabel("Can’t be changed") }
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(windowShape(11).fill(theme.panel))
        .overlay(windowShape(11).strokeBorder(isPicked ? theme.action : theme.hair, lineWidth: isPicked ? 2 : 1))
        .accessibilityElement(children: .combine)
    }
}
