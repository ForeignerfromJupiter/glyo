import GlyoModel
import SwiftUI
import WindowLogic

/// A group of buttons, or a part there's nothing to change about.
struct PartPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let part: MousePart

    var body: some View {
        PageColumn(title: part.name, detail: detail) {
            switch part.kind {
            case .sideButtons: SideButtonGrid(part: part); keptNote
            case .otherButtons:
                WindowBox {
                    ForEach(Array(part.buttons.enumerated()), id: \.offset) { i, button in
                        if i > 0 { WindowHair(inset: 62) }
                        if let n = button.number { otherButton(button.name, n) }
                    }
                }
                keptNote
            default: lines
            }
        }
    }

    /// One line for all of them. The page of a button says it again.
    @ViewBuilder
    private var keptNote: some View {
        let notes = part.buttons.compactMap { button in button.number.flatMap { model.mouseNote(.button($0), button: part.kind == .sideButtons ? "button \(button.spot.dropFirst(4))" : button.name) } }
        if let first = notes.first {
            KeptNote(note: notes.count == 1 ? first : .init(title: "The \(model.mouseName) has its own jobs for \(notes.count) of these buttons", text: first.text))
        }
    }

    private var detail: String? {
        switch part.kind {
        case .sideButtons: "Press one on your mouse and it’s picked here, so you don’t have to count."
        case .otherButtons: "Buttons of this mouse that the drawing doesn’t show."
        default: part.isLocked ? "Glyo can’t change this button." : nil
        }
    }

    private func otherButton(_ name: String, _ n: Int) -> some View {
        let rows = model.buttonWords.rows(n), jobs = rows.filter(\.byGlyo)
        return JobButton(row: .init(way: .press, how: name, what: jobs.count > 1 ? "\(jobs.count) jobs" : jobs.first?.what ?? rows[0].what, byGlyo: !jobs.isEmpty,
                                    action: jobs.first?.action, place: nil), own: model.scope.owns(button: n), isPressed: model.justPressed == n) { model.show(.button(n)) }
    }

    private var lines: some View {
        let summary = model.summary(part)
        // On the whole mouse it's one sentence on two lines. Here the line under the title says the second half.
        let all = part.isLocked ? [.came("It works inside the mouse")] : summary.lines
        return WindowBox {
            ForEach(Array(all.enumerated()), id: \.offset) { i, line in
                if i > 0 { WindowHair(inset: 62) }
                JobRow(how: nil, what: line.text, picture: PartSummary([line], picture: summary.picture))
            }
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

    @ViewBuilder
    private func cell(_ button: MousePart.Button) -> some View {
        if let n = button.number {
            Button { model.show(.button(n)) } label: { face(button) }.buttonStyle(Pressable(isPicked(button) ? .picked : .tile, radius: 11)).accessibilityElement(children: .combine)
        } else {
            face(button).background(windowShape(11).fill(theme.panel)).overlay(windowShape(11).strokeBorder(theme.hair, lineWidth: 1)).accessibilityElement(children: .combine)
        }
    }

    /// The one that was pressed.
    private func isPicked(_ button: MousePart.Button) -> Bool { button.number != nil && button.number == model.pickedButton }

    private func face(_ button: MousePart.Button) -> some View {
        let words = model.buttonWords, rows = button.number.map(words.rows) ?? [], jobs = rows.filter(\.byGlyo)
        let isOn = button.number.map { model.isLit(!jobs.isEmpty, button: $0) } ?? false, isPicked = isPicked(button)
        let what = jobs.count > 1 ? "\(jobs.count) jobs" : jobs.first?.what ?? rows.first?.what ?? "As the mouse came"
        return HStack(spacing: 10) {
            Text(String(button.spot.dropFirst(4))).font(.system(size: 13, weight: .bold)).foregroundStyle(isPicked ? theme.action : isOn ? theme.onAction : theme.softText)
                .frame(width: 28, height: 28)
                .background(Circle().fill(isPicked ? theme.onAction : isOn ? theme.action : .clear))
                .overlay(Circle().strokeBorder(isOn || isPicked ? .clear : theme.softText, lineWidth: 1.5))
            Text(what).font(.system(size: 13, weight: isOn || isPicked ? .semibold : .regular)).foregroundStyle(isPicked ? theme.onAction : isOn ? theme.mark : theme.softText).lineLimit(1)
            Spacer(minLength: 0)
            if button.number == nil {
                Image(systemName: "lock.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.softText).accessibilityLabel("Can’t be changed")
            } else {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(isPicked ? theme.onAction : theme.softText).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
    }
}
