#if DEBUG
import GlyoModel
import SwiftUI

/// The mouse with callouts: a ring on each control, joined by a thin leader line to a card that names the
/// control and says what it does right now ("Back button · Mission Control"). Rings and cards glow while
/// the real button is pressed, and clicking either selects that control.
///
/// Rings and cards don't need exact button outlines, so this layout works with any art behind it: today's
/// drawings, or rendered images later.
struct MouseCalloutView: View {
    let layout: MouseLayout
    var selected: String?
    var pressed: Set<String> = []
    var wheelPulse: LiveInput.WheelDirection?
    /// What each control does now, by control ID. Controls without an entry say "Not changed".
    var actions: [String: String] = [:]
    /// Controls that can be selected (have settings). Others show a card but can't be clicked.
    var selectable: Set<String>?
    var onSelect: ((MouseHotspot) -> Void)?
    /// Off while the Buttons page's editor is docked beside the mouse: just the drawing and its rings, as big as fits.
    var showsCards = true
    /// Controls the user has changed, marked with a small dot on their card.
    var customized: Set<String> = []

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: String?

    private static let cardWidth: CGFloat = 200
    private static let cardHeight: CGFloat = 52
    private static let maxCards = 9

    var body: some View {
        GeometryReader { proxy in
            let geometry = CalloutGeometry(layout: layout, size: proxy.size, cardSize: CGSize(width: Self.cardWidth, height: Self.cardHeight),
                                           visibleIDs: showsCards ? visibleCardIDs : [])
            ZStack(alignment: .topLeading) {
                MouseDiagram(layout: layout, selected: selected, pressed: pressed, wheelPulse: wheelPulse)
                    .frame(width: geometry.artFrame.width, height: geometry.artFrame.height)
                    .offset(x: geometry.artFrame.minX, y: geometry.artFrame.minY)
                    .allowsHitTesting(false)

                // Leader lines.
                Canvas { context, _ in
                    for callout in geometry.callouts {
                        var path = Path()
                        path.move(to: callout.lineStart)
                        path.addLine(to: callout.elbow)
                        path.addLine(to: callout.ring)
                        let active = isActive(callout.spot.id)
                        context.stroke(path, with: .color(active ? MouseDiagram.active : Color.secondary.opacity(0.55)),
                                       lineWidth: active ? 1.5 : 1)
                    }
                }
                .allowsHitTesting(false)

                ForEach(geometry.rings, id: \.spot.id) { ring in
                    ringView(ring.spot)
                        .anchorPreference(key: ConnectorAnchors.self, value: .center) { anchor in
                            ConnectorAnchors(ring: selected == ring.spot.id ? anchor : nil)
                        }
                        .position(ring.center)
                }
                ForEach(geometry.callouts, id: \.spot.id) { callout in
                    card(callout.spot, alignTrailing: callout.onLeft)
                        .frame(width: Self.cardWidth, height: Self.cardHeight)
                        .position(callout.cardCenter)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: pressed)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selected)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mouse with labeled buttons")
    }

    /// Cards for every control, or, on mice with very many buttons, the ones that matter most.
    private var visibleCardIDs: Set<String> {
        let ids = layout.hotspots.map(\.id)
        guard ids.count > Self.maxCards else { return Set(ids) }
        var keep = Set(["left", "right", "middle"])
        if let selected { keep.insert(selected) }
        for id in ids where actions[id] != nil { keep.insert(id) }
        for id in ids where keep.count < Self.maxCards { keep.insert(id) }
        return keep
    }

    private func isActive(_ id: String) -> Bool { pressed.contains(id) || selected == id }

    private func canSelect(_ id: String) -> Bool { onSelect != nil && (selectable?.contains(id) ?? true) }

    private func ringView(_ spot: MouseHotspot) -> some View {
        let isPressed = pressed.contains(spot.id)
        let isSelected = selected == spot.id
        return Button {
            onSelect?(spot)
        } label: {
            ZStack {
                Circle()
                    .fill(isPressed ? MouseDiagram.active : Color(nsColor: .windowBackgroundColor).opacity(0.6))
                Circle()
                    .strokeBorder(isSelected || isPressed ? MouseDiagram.active : Color.primary.opacity(0.85), lineWidth: isSelected ? 3 : 2)
                if isPressed && !reduceMotion {
                    Circle()
                        .stroke(MouseDiagram.active.opacity(0.5), lineWidth: 6)
                        .scaleEffect(1.5)
                }
            }
            .frame(width: 16, height: 16)
            .shadow(color: isSelected || isPressed ? MouseDiagram.active.opacity(0.8) : .clear, radius: 6)
            .scaleEffect(hovered == spot.id && canSelect(spot.id) && !reduceMotion ? 1.2 : 1)
            .frame(width: 30, height: 30)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        // Dimmed only where other controls can be picked (Buttons page); elsewhere the cards are just labels.
        .disabled(onSelect != nil && !canSelect(spot.id))
        .allowsHitTesting(canSelect(spot.id))
        .onHover { inside in hovered = inside ? spot.id : (hovered == spot.id ? nil : hovered) }
        .help(spot.label)
        .accessibilityLabel(spot.label)
        .accessibilityValue([isSelected ? "selected" : nil, isPressed ? "pressed" : nil].compactMap { $0 }.joined(separator: ", "))
    }

    private func card(_ spot: MouseHotspot, alignTrailing: Bool) -> some View {
        let isPressed = pressed.contains(spot.id)
        let isSelected = selected == spot.id
        let isHovered = hovered == spot.id && canSelect(spot.id)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let icon = ControlIcon(id: spot.id, size: 28, active: isPressed)
        let text = VStack(alignment: alignTrailing ? .trailing : .leading, spacing: 1) {
            HStack(spacing: 5) {
                if alignTrailing, customized.contains(spot.id) { customDot }
                Text(spot.label)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !alignTrailing, customized.contains(spot.id) { customDot }
            }
            Text(actions[spot.id] ?? "Not changed")
                .font(.caption)
                .foregroundStyle(actions[spot.id] == nil ? .secondary : .primary)
                .lineLimit(1)
        }
        return Button {
            onSelect?(spot)
        } label: {
            HStack(spacing: 9) {
                if alignTrailing {
                    Spacer(minLength: 0)
                    text
                    icon
                } else {
                    icon
                    text
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial, in: shape)
            .background(
                shape.fill(isPressed ? MouseDiagram.active.opacity(0.35) : MouseDiagram.active.opacity(isSelected ? 0.18 : 0))
            )
            .overlay(
                shape.strokeBorder(isSelected || isPressed ? MouseDiagram.active : Color.primary.opacity(isHovered ? 0.3 : 0.12),
                                   lineWidth: isSelected ? 1.5 : 1)
            )
            .shadow(color: isSelected || isPressed ? MouseDiagram.active.opacity(0.45) : .black.opacity(isHovered ? 0.25 : 0.12),
                    radius: isSelected || isPressed ? 12 : 6, y: 2)
            .scaleEffect(isHovered && !reduceMotion ? 1.03 : 1)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        // Dimmed only where other controls can be picked (Buttons page); elsewhere the cards are just labels.
        .disabled(onSelect != nil && !canSelect(spot.id))
        .allowsHitTesting(canSelect(spot.id))
        .onHover { inside in hovered = inside ? spot.id : (hovered == spot.id ? nil : hovered) }
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: isHovered)
        .accessibilityLabel("\(spot.label): \(actions[spot.id] ?? "not changed")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var customDot: some View {
        Circle().fill(MouseDiagram.active).frame(width: 6, height: 6).accessibilityHidden(true)
    }
}

/// Where the art, rings and cards go. Controls left of the art's middle get cards on the left, the rest on
/// the right; cards keep their controls' top-to-bottom order and never overlap.
struct CalloutGeometry {
    struct Callout {
        let spot: MouseHotspot
        let onLeft: Bool
        let ring: CGPoint
        let cardCenter: CGPoint
        let lineStart: CGPoint
        let elbow: CGPoint
    }

    struct Ring {
        let spot: MouseHotspot
        let center: CGPoint
    }

    let artFrame: CGRect
    let rings: [Ring]
    let callouts: [Callout]

    init(layout: MouseLayout, size: CGSize, cardSize: CGSize, visibleIDs: Set<String>) {
        let gutter: CGFloat = visibleIDs.isEmpty ? 0 : 26
        let reserve = visibleIDs.isEmpty ? 0 : 2 * (cardSize.width + gutter)
        let artWidth = max(size.width - reserve, 140)
        let canvas = MouseArt.canvas
        let scale = min(artWidth / canvas.width, size.height / canvas.height)
        let art = CGRect(x: (size.width - canvas.width * scale) / 2, y: (size.height - canvas.height * scale) / 2,
                         width: canvas.width * scale, height: canvas.height * scale)
        artFrame = art
        func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: art.minX + p.x * scale, y: art.minY + p.y * scale) }

        let all = layout.hotspots.map { spot -> Ring in
            // Shell regions get their ring toward the front of the button, everything else at its middle.
            // Shell regions get their ring out toward their outer edge, clear of the wheel.
            let anchor = spot.style == .shellRegion
                ? CGPoint(x: spot.rect.minX + spot.rect.width * (spot.id == "left" ? 0.38 : 0.62), y: spot.rect.minY + spot.rect.height * 0.55)
                : CGPoint(x: spot.rect.midX, y: spot.rect.midY)
            return Ring(spot: spot, center: toView(anchor))
        }
        rings = all

        // The thumb side's controls get cards on the left; the top's centre controls and the right side, on the right.
        let leftSide: Set<String> = ["left", "back", "forward", "thumbwheel", "gesture"]
        let visible = all.filter { visibleIDs.contains($0.spot.id) }
        let leftColumnX = art.minX - gutter - cardSize.width / 2
        let rightColumnX = art.maxX + gutter + cardSize.width / 2
        var result: [Callout] = []
        for onLeft in [true, false] {
            let column = visible.filter { (leftSide.contains($0.spot.id) || $0.spot.id.hasPrefix("side")) == onLeft }
                .sorted { $0.center.y < $1.center.y }
            // Spread cards so they never overlap, staying near their controls' heights.
            var ys = column.map(\.center.y)
            let step = cardSize.height + 8
            for i in ys.indices.dropFirst() where ys[i] < ys[i - 1] + step { ys[i] = ys[i - 1] + step }
            if let last = ys.last, last > size.height - cardSize.height / 2 {
                let shift = last - (size.height - cardSize.height / 2)
                ys = ys.map { $0 - shift }
            }
            for i in ys.indices.reversed().dropFirst() where ys[i] > ys[i + 1] - step { ys[i] = ys[i + 1] - step }
            for (ring, y) in zip(column, ys) {
                let x = onLeft ? leftColumnX : rightColumnX
                let edge = onLeft ? x + cardSize.width / 2 : x - cardSize.width / 2
                let elbowX = onLeft ? min(edge + 14, ring.center.x) : max(edge - 14, ring.center.x)
                result.append(Callout(spot: ring.spot, onLeft: onLeft, ring: ring.center, cardCenter: CGPoint(x: x, y: y),
                                      lineStart: CGPoint(x: edge, y: y), elbow: CGPoint(x: elbowX, y: y)))
            }
        }
        callouts = result
    }
}

/// One line saying what a button does now, for its callout card.
enum ButtonSummary {
    static func text(_ binding: ButtonBinding) -> String? {
        if binding.isEmpty { return nil }
        var parts: [String] = []
        if let click = binding.click { parts.append(click.title) }
        if binding.hasGestures { parts.append("Gestures") }
        if binding.dragToPan { parts.append("Drag to pan") }
        if let hold = binding.hold { parts.append("Hold: \(hold.title)") }
        if let double = binding.doubleClick { parts.append("Double: \(double.title)") }
        if let layer = binding.wheelLayer { parts.append("+ wheel: \(layer.title)") }
        return parts.joined(separator: " · ")
    }
}
#endif
