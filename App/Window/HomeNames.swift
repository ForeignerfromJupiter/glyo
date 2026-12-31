import GlyoModel
import SwiftUI
import WindowLogic

/// The name of every part beside the whole mouse, with what it does now.
struct HomeNames: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let geometry: MouseGeometry

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(geometry.labels, id: \.kind) { label in
                if let part = geometry.part(label.kind) {
                    Button { model.go(to: part.kind) } label: {
                        name(PartSummary.title(of: part), model.summary(part), isLeft: label.isLeft)
                            .contentShape(Rectangle().inset(by: -8))
                    }
                    .buttonStyle(.bare)
                    .onHover { if $0 { model.restingName = part.kind } else if model.restingName == part.kind { model.restingName = nil } }
                    .frame(width: 300, height: 60, alignment: label.isLeft ? .trailing : .leading)
                    .offset(x: label.isLeft ? HomeColumns.left - 300 : HomeColumns.right, y: label.y - 30)
                }
            }
            // The ring has no place on the mouse. Its page comes in a later part, so it's only here to read.
            name("The ring", RingSummary.make(settings: model.store.settings, parts: geometry.parts, glyoOn: model.out == nil), isLeft: false)
                .frame(width: 300, height: 60, alignment: .leading)
                .offset(x: HomeColumns.right, y: Stage.ringRow - 30)
                .accessibilityElement(children: .combine)
            HStack {
                DotLegend(glyoIsOut: model.outText)
                Spacer()
                if let alone = model.leftAlone { Text(alone).font(.window13).foregroundStyle(theme.softText).lineLimit(1) }
            }
            .padding(.horizontal, 20)
            .frame(width: WindowSize.window.width)
            .offset(y: WindowSize.stage.height - 34)
        }
        .frame(width: WindowSize.window.width, height: WindowSize.stage.height, alignment: .topLeading)
    }

    private func name(_ title: String, _ summary: PartSummary, isLeft: Bool) -> some View {
        HStack(spacing: 11) {
            if !isLeft { JobPicture(summary: summary) }
            VStack(alignment: isLeft ? .trailing : .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text)
                ForEach(Array(summary.lines.enumerated()), id: \.offset) { _, line in
                    Text(line.text).font(.window13).foregroundStyle(line.byGlyo ? theme.mark : theme.softText)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: 240, alignment: isLeft ? .trailing : .leading)
            .fixedSize(horizontal: true, vertical: false)
            if isLeft { JobPicture(summary: summary) }
        }
    }
}

/// What a part does, in a circle: filled when it's Glyo's work.
struct JobPicture: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let summary: PartSummary
    var size = 34.0
    /// On a line that's all orange: a black circle with an orange sign.
    var isTurned = false

    private var ink: Color { isTurned ? theme.action : summary.isFilled ? theme.onAction : theme.softText }

    var body: some View {
        ZStack {
            if isTurned {
                Circle().fill(theme.onAction)
            } else if summary.isFilled {
                Circle().fill(theme.action)
                if let edge = theme.actionEdge { Circle().strokeBorder(edge, lineWidth: 1) }
            } else {
                Circle().strokeBorder(theme.softText, lineWidth: 1.5)
            }
            switch summary.picture {
            case let .feel(preset): FeelCurve(kind: preset, ink: ink, area: summary.isFilled ? theme.onActionArea : theme.softText.opacity(0.16)).frame(width: 21, height: 17)
            case let .symbol(name): symbol(name)
            case let .action(.openApp(path)): Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: size * 0.65, height: size * 0.65)
            case let .action(action): symbol(action.symbol)
            case .ring: ring
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: size * 0.41, weight: .semibold)).foregroundStyle(ink)
    }

    /// The first apps in your own ring.
    @ViewBuilder
    private var ring: some View {
        let apps = model.store.settings.ring.slots.compactMap { slot -> String? in
            if case let .action(.openApp(path)) = slot, !path.isEmpty { path } else { nil }
        }.prefix(3)
        if apps.count < 2 {
            symbol("circle.circle")
        } else {
            ForEach(Array(apps.enumerated()), id: \.offset) { i, path in
                let angle = Double(i) / Double(apps.count) * 2 * .pi - .pi / 2
                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().interpolation(.high).frame(width: 14, height: 14)
                    .offset(x: cos(angle) * 8, y: sin(angle) * 8 + (apps.count == 3 ? 1 : 0))
            }
        }
    }
}
