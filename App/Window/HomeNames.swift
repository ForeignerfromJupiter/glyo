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
            // The ring has no place on the mouse, so only its name leads to it.
            Button(action: model.showRing) {
                name("The ring", RingSummary.make(in: model.scope, parts: geometry.parts, deviceID: model.device?.id ?? "", glyoOn: model.out == nil), isLeft: false)
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.bare)
            .frame(width: 300, height: 60, alignment: .leading)
            .offset(x: HomeColumns.right, y: Stage.ringRow - 30)
            if model.otherAppRuns {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(theme.text)
                    Text("Another mouse app is running. Quit it if scrolling feels odd.").foregroundStyle(theme.text)
                }
                .font(.window13)
                .offset(x: 20, y: WindowSize.stage.height - 60)
            }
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
            if !isLeft { picture(summary) }
            VStack(alignment: isLeft ? .trailing : .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text)
                ForEach(Array(summary.lines.enumerated()), id: \.offset) { _, line in
                    Text(line.text).font(.window13).foregroundStyle(line.byGlyo ? theme.mark : theme.softText)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: 240, alignment: isLeft ? .trailing : .leading)
            .fixedSize(horizontal: true, vertical: false)
            if isLeft { picture(summary) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(summary.spoken)")
    }

    /// With an app picked, its icon marks what's different there.
    private func picture(_ summary: PartSummary) -> some View {
        JobPicture(summary: summary, settings: model.real).overlay(alignment: .bottomTrailing) {
            if summary.isFilled, !model.scope.isEvery { PlaceIcon(scope: model.scope, size: 18).offset(x: 6, y: 5) }
        }
    }
}

/// What a part does, in a circle: filled when it's Glyo's work.
struct JobPicture: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let summary: PartSummary
    var size = 34.0
    /// Beside the whole mouse: what this mouse does.
    var settings: GlyoSettings?
    /// On a line that's all orange: a black circle with an orange sign.
    var isTurned = false

    private var ink: Color { isTurned ? theme.action : summary.isFilled ? theme.onAction : theme.softText }

    var body: some View {
        ZStack {
            if isTurned {
                Circle().fill(theme.onAction)
            } else if summary.isFilled {
                OrangeCircle()
            } else {
                Circle().strokeBorder(theme.softText, lineWidth: 1.5)
            }
            switch summary.picture {
            case let .feel(preset): FeelCurve(kind: preset, ink: ink, area: summary.isFilled ? theme.onActionArea : theme.softText.opacity(0.16)).frame(width: 21, height: 17)
            case let .symbol(name): symbol(name)
            case let .action(.openApp(path)): AppIcon(path: path, size: size * 0.65)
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
        let apps = (settings ?? model.seen).ring.slots.compactMap { slot -> String? in
            if case let .action(.openApp(path)) = slot, !path.isEmpty { path } else { nil }
        }.prefix(3)
        if apps.count < 2 {
            symbol("circle.circle")
        } else {
            ForEach(Array(apps.enumerated()), id: \.offset) { i, path in
                let angle = Double(i) / Double(apps.count) * 2 * .pi - .pi / 2
                AppIcon(path: path, size: 14)
                    .offset(x: cos(angle) * 8, y: sin(angle) * 8 + (apps.count == 3 ? 1 : 0))
            }
        }
    }
}
