import ActionEngine
import AppKit
import GlideModel
import SwiftUI

/// What the ring shows right now. The controller updates it as the pointer moves.
@MainActor
@Observable
final class RingModel {
    struct Page {
        var title: String
        var items: [RingItem?]
    }

    var size: ActionRingConfig.Size
    /// The ring and any groups opened from it. The last page is the one showing.
    var pages: [Page]
    var highlighted: Int?
    var visible = false
    /// Direction from the middle to the pointer (radians, 0 = up, clockwise), nil inside the middle.
    var pointerAngle: Double?
    /// Changes on every page change, to replay the bubbles' entrance.
    var pageID = 0

    /// A half circle of bubbles fanned out beyond one ring bubble (a group's actions, an app's windows).
    struct Fan {
        var parent: Int
        var items: [RingItem]
        var geometry: RingGeometry.Fan
    }

    var fan: Fan?
    /// The fan bubble the pointer is on.
    var fanHighlighted: Int?
    /// Changes every time a fan opens, to replay its entrance.
    var fanID = 0
    /// The live ring leaves room around itself for fans; the settings preview doesn't.
    var roomForFans = false

    var items: [RingItem?] { pages.last?.items ?? [] }
    var inGroup: Bool { pages.count > 1 }
    var pageTitle: String { pages.last?.title ?? "" }

    init(config: ActionRingConfig) {
        size = config.size
        pages = [Page(title: "", items: config.slots.map { $0.map(RingItem.from) })]
    }

    init(size: ActionRingConfig.Size, items: [RingItem?]) {
        self.size = size
        pages = [Page(title: "", items: items)]
    }

    func load(_ config: ActionRingConfig) {
        size = config.size
        pages = [Page(title: "", items: config.slots.map { $0.map(RingItem.from) })]
        highlighted = nil
    }

    func openFan(parent: Int, items: [RingItem], geometry: RingGeometry.Fan) {
        fan = Fan(parent: parent, items: items, geometry: geometry)
        fanHighlighted = nil
        fanID += 1
    }

    func closeFan() {
        fan = nil
        fanHighlighted = nil
    }

    func push(title: String, items: [RingItem?]) {
        closeFan()
        pages.append(Page(title: title, items: items))
        highlighted = nil
        pageID += 1
    }

    func back() {
        guard pages.count > 1 else { return }
        closeFan()
        pages.removeLast()
        highlighted = nil
        pageID += 1
    }
}

/// The action ring (M6): bubbles floating around the pointer, no backdrop. The highlighted bubble grows and
/// glows, its name shows in the middle, and a small comet in the middle points where the pointer is heading.
/// Used live at the pointer and as the preview in settings.
struct RingView: View {
    let model: RingModel
    /// Clicking a bubble (live ring: choose it; preview: select it for editing).
    var onSlot: ((Int) -> Void)?
    /// Clicking the middle (live ring: back out of a group, or cancel).
    var onCenter: (() -> Void)?
    /// Preview: bubbles can be dragged onto each other to swap them.
    var onSwap: ((Int, Int) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let bubble: CGFloat = 56
    /// Room for the bubbles, their labels and their glow.
    /// Room for the bubbles, the chosen one's growth, its glow and its label (the glow was being clipped).
    static func diameter(for size: ActionRingConfig.Size) -> CGFloat { (CGFloat(size.radius) + bubble / 2 * 1.2 + 52) * 2 }
    /// The live ring's panel: the ring plus room for the largest fan, its glow and its labels.
    static func panelDiameter(for size: ActionRingConfig.Size) -> CGFloat {
        (CGFloat(size.radius) + CGFloat(RingGeometry.Fan.maxRadius) + fanBubble / 2 * 1.2 + 44) * 2
    }
    static let fanBubble: CGFloat = 46

    private var radius: CGFloat { CGFloat(model.size.radius) }
    private var count: Int { model.items.count }

    var body: some View {
        let ringD = Self.diameter(for: model.size)
        let d = model.roomForFans ? Self.panelDiameter(for: model.size) : ringD
        ZStack {
            // A faint halo so the bubbles feel like one object, without a backdrop.
            Circle()
                .fill(RadialGradient(colors: [Color.black.opacity(0.22), .clear], center: .center, startRadius: radius * 0.4, endRadius: ringD / 2))
                .frame(width: ringD, height: ringD)
                .opacity(model.visible ? 1 : 0)
                .allowsHitTesting(false)

            if let fan = model.fan, model.visible {
                let p = RingGeometry.offset(slot: fan.parent, count: count, radius: Double(radius))
                FanView(fan: fan, from: CGPoint(x: p.dx, y: -p.dy), highlighted: model.fanHighlighted)
                    .id(model.fanID)
            }

            ForEach(Array(model.items.enumerated()), id: \.offset) { i, item in
                let o = RingGeometry.offset(slot: i, count: count, radius: Double(radius))
                bubble(i, item)
                    .offset(x: model.visible || reduceMotion ? CGFloat(o.dx) : 0, y: model.visible || reduceMotion ? -CGFloat(o.dy) : 0)
                    .scaleEffect(model.visible ? 1 : 0.25)
                    .opacity(model.visible ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.72).delay(Double(i) * 0.018), value: model.visible)
            }
            .id(model.pageID)
            .transition(.scale(scale: 0.6).combined(with: .opacity))

            center
                .scaleEffect(model.visible ? 1 : 0.4)
                .opacity(model.visible ? 1 : 0)
                .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8), value: model.visible)
        }
        .frame(width: d, height: d)
        .animation(reduceMotion ? nil : .snappy(duration: 0.14), value: model.highlighted)
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.8), value: model.pageID)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.inGroup ? "Action ring, \(model.pageTitle)" : "Action ring")
    }

    @ViewBuilder
    private func bubble(_ i: Int, _ item: RingItem?) -> some View {
        let fanParent = model.fan?.parent
        // With a fan open, its bubble stays lit only until the pointer moves into the fan; the rest step back.
        let on = model.highlighted == i && (fanParent != i || model.fanHighlighted == nil)
        let dim = fanParent.map { $0 != i } ?? (model.highlighted != nil && !on)
        let view = RingBubble(item: item, on: on)
            // Only the chosen bubble gets a label, floating just below it, so the ring stays a clean cloud.
            .overlay(alignment: .bottom) {
                if on, let item {
                    Text(item.title)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(.regularMaterial))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.15)))
                        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                        .offset(y: 26)
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .top)))
                }
            }
            .opacity(dim ? (fanParent != nil ? 0.3 : 0.72) : 1)
            .contentShape(Circle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item?.title ?? "Empty")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onSlot?(i) }
        .help(item?.title ?? "Empty")

        if let onSwap {
            view
                .onTapGesture { onSlot?(i) }
                .draggable("\(i)")
                .dropDestination(for: String.self) { items, _ in
                    guard let from = items.first.flatMap(Int.init), from != i else { return false }
                    onSwap(from, i)
                    return true
                }
        } else {
            view.onTapGesture { onSlot?(i) }
        }
    }

    private var center: some View {
        let item = model.highlighted.flatMap { model.items.indices.contains($0) ? model.items[$0] : nil }
        return ZStack {
            Circle()
                .fill(.ultraThinMaterial)
                .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
            // Direction comet: where the pointer is heading.
            if let angle = model.pointerAngle, item == nil || onSwap == nil {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 7, height: 7)
                    .shadow(color: Color.accentColor, radius: 5)
                    .offset(x: 27 * sin(angle), y: -27 * cos(angle))
            }
            VStack(spacing: 1) {
                if let item {
                    // The chosen bubble carries its own label; the middle only hints what letting go does.
                    if onSwap != nil {
                        Text(item.title).font(.system(size: 10, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2)
                    } else if item.isGroup {
                        Image(systemName: "arrow.up.forward.circle").font(.system(size: 15, weight: .semibold)).foregroundStyle(.secondary)
                    }
                } else if model.inGroup {
                    Image(systemName: "chevron.backward").font(.system(size: 13, weight: .bold))
                    Text("Back").font(.system(size: 10, weight: .semibold))
                } else {
                    Text(onSwap == nil ? "Cancel" : "Drag to\nswap")
                        .font(.system(size: 10, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(6)
            .contentTransition(.opacity)
        }
        .frame(width: 70, height: 70)
        .onTapGesture { onCenter?() }
        .accessibilityLabel(item?.title ?? (model.inGroup ? "Back" : "Cancel"))
        .accessibilityAddTraits(.isButton)
    }
}

/// A fan: a soft half-circle track with bubbles that spring out from the ring bubble they belong to. Only the
/// bubble the pointer is on shows its name.
struct FanView: View {
    let fan: RingModel.Fan
    /// The centre of the ring bubble the fan opens from, relative to the ring's centre (SwiftUI: y down).
    let from: CGPoint
    let highlighted: Int?

    @State private var out = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func point(_ angle: Double, _ r: Double) -> CGPoint {
        CGPoint(x: from.x + r * sin(angle), y: from.y - r * cos(angle))
    }

    var body: some View {
        let g = fan.geometry
        let reach = out || reduceMotion
        ZStack {
            // The track the bubbles sit on.
            GeometryReader { proxy in
                let c = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
                Path { path in
                    let a0 = g.angle(of: 0) - 0.12, a1 = g.angle(of: max(g.count - 1, 0)) + 0.12
                    for k in 0...32 {
                        let p = point(a0 + (a1 - a0) * Double(k) / 32, g.radius)
                        let q = CGPoint(x: c.x + p.x, y: c.y + p.y)
                        k == 0 ? path.move(to: q) : path.addLine(to: q)
                    }
                }
                .stroke(Color.black.opacity(0.2), style: StrokeStyle(lineWidth: RingView.fanBubble + 12, lineCap: .round))
                .opacity(reach ? 1 : 0)
            }
            .allowsHitTesting(false)

            ForEach(Array(fan.items.enumerated()), id: \.offset) { j, item in
                let target = point(g.angle(of: j), g.radius)
                let on = highlighted == j
                RingBubble(item: item, on: on, size: RingView.fanBubble)
                    .overlay {
                        // The name sits on the far side of the bubble, away from the ring, so it never covers
                        // the fan's other bubbles.
                        if on {
                            let a = g.angle(of: j)
                            Text(item.title)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(.regularMaterial))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.15)))
                                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                                // Beside the bubble when the fan points sideways, above or below it otherwise.
                                .frame(width: 1, alignment: abs(sin(a)) > 0.6 ? (sin(a) > 0 ? .leading : .trailing) : .center)
                                .offset(x: abs(sin(a)) > 0.6 ? (sin(a) > 0 ? 32 : -32) : 0,
                                        y: abs(sin(a)) > 0.6 ? 0 : (cos(a) > 0 ? -38 : 38))
                        }
                    }
                    .opacity(highlighted != nil && !on ? 0.75 : 1)
                    .scaleEffect(reach ? 1 : 0.3)
                    .offset(x: reach ? target.x : from.x, y: reach ? target.y : from.y)
                    .opacity(reach ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.74).delay(Double(j) * 0.02), value: out)
                    .zIndex(on ? 1 : 0)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(.isButton)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: highlighted)
        .onAppear { out = true }
    }
}

/// One glossy bubble: a gradient by kind of action, a sheen on top, the icon, and a glow when chosen.
struct RingBubble: View {
    let item: RingItem?
    var on = false
    var size: CGFloat = RingView.bubble

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tint = item?.tint ?? .empty
        ZStack {
            if let item {
                // Resting: neutral glass. Chosen: its colour fades in as it grows (Ashik, Nov 12, 2026).
                Circle().fill(.ultraThinMaterial)
                Circle().fill(Color.white.opacity(0.07))
                Circle()
                    .fill(LinearGradient(colors: tint.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .opacity(on ? (tint == .app ? 0.5 : 0.95) : 0)
                // Soft light from above, like glass.
                Circle()
                    .fill(RadialGradient(colors: [.white.opacity(on ? 0.32 : 0.16), .white.opacity(0)], center: UnitPoint(x: 0.35, y: 0.15),
                                         startRadius: 0, endRadius: size * 0.6))
                Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                                      lineWidth: 1)
                glyph(item, tint: tint, on: on)
                if item.isGroup {
                    Circle().strokeBorder(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 3]))
                        .padding(4)
                }
            } else {
                Circle().strokeBorder(Color.primary.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(item == nil ? 0 : 0.35), radius: 8, y: 5)
        .shadow(color: on ? (tint.colors.last ?? .accentColor).opacity(0.85) : .clear, radius: 16)
        .scaleEffect(on && !reduceMotion ? 1.2 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.7), value: on)
    }

    @ViewBuilder
    private func glyph(_ item: RingItem, tint: RingTint, on: Bool) -> some View {
        // White on the coloured, chosen bubble; plain text colour on resting glass.
        let ink: Color = on ? tint.glyph : .primary
        switch item.icon {
        case let .symbol(name):
            Image(systemName: name)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(ink)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
        case let .text(text):
            Text(text)
                .font(.system(size: size * 0.27, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(.horizontal, 6)
        case let .image(image):
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: size * 0.78, height: size * 0.78)
        }
    }
}

extension RingSlot {
    var symbol: String {
        switch self {
        case let .action(a): a.symbol
        case .group: "ellipsis"
        case .smart: "sparkles"
        }
    }
}

extension GlideAction {
    /// Works on whatever is under the pointer, so the ring runs it where it was opened.
    var usesPointer: Bool {
        switch self {
        case .system(.lookUp), .system(.screenshot), .mouse: true
        default: false
        }
    }

    /// An SF Symbol for the ring and lists.
    var symbol: String {
        switch self {
        case .keyboardShortcut: "command"
        case let .system(a):
            switch a {
            case .missionControl: "rectangle.3.group.fill"
            case .appExpose: "macwindow.stack"
            case .launchpad: "square.grid.3x3.fill"
            case .showDesktop: "menubar.dock.rectangle"
            case .spaceLeft: "arrow.left.to.line"
            case .spaceRight: "arrow.right.to.line"
            case .lookUp: "character.book.closed.fill"
            case .screenshot: "camera.viewfinder"
            case .siri: "waveform"
            case .spotlight: "magnifyingglass"
            case .copy: "doc.on.doc.fill"
            case .paste: "doc.on.clipboard.fill"
            case .cut: "scissors"
            case .undo: "arrow.uturn.backward"
            case .redo: "arrow.uturn.forward"
            case .newTab: "plus.square.on.square"
            case .closeTab: "xmark.square.fill"
            case .reopenTab: "arrow.uturn.backward.square.fill"
            case .minimize: "dock.arrow.down.rectangle"
            case .fullScreen: "arrow.up.left.and.arrow.down.right"
            case .lastApp: "arrow.triangle.swap"
            case .screenshotTools: "record.circle"
            case .emoji: "face.smiling.inverse"
            case .lockScreen: "lock.fill"
            }
        case let .media(m):
            switch m {
            case .playPause: "playpause.fill"
            case .next: "forward.fill"
            case .previous: "backward.fill"
            case .volumeUp: "speaker.wave.3.fill"
            case .volumeDown: "speaker.wave.1.fill"
            case .mute: "speaker.slash.fill"
            case .brightnessUp: "sun.max.fill"
            case .brightnessDown: "sun.min.fill"
            }
        case let .mouse(m):
            switch m {
            case .middleClick: "computermouse.fill"
            case .back: "chevron.backward"
            case .forward: "chevron.forward"
            }
        case .openApp: "app.fill"
        case .openURL: "globe"
        case .appleShortcut: "square.2.layers.3d.fill"
        case .appleScript: "applescript.fill"
        case .shellCommand: "terminal.fill"
        case .logitech: "dial.medium.fill"
        case .actionRing: "circle.circle.fill"
        case .menuCommand: "filemenu.and.selection"
        }
    }
}
