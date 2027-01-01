import ActionEngine
import AppKit
import GlyoModel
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
        /// Where its bubbles and their names go.
        var placed: RingGeometry.PlacedFan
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

    /// Opens a fan where it fits on the screen around the ring. The ring may have to move for it: by how much is returned.
    @discardableResult
    func openFan(parent: Int, items: [RingItem], room: RingGeometry.Room) -> RingGeometry.Offset {
        let placed = RingGeometry.place(items: items.count, slot: parent, slots: self.items.count, radius: size.radius, room: room, names: items.map { RingName.width($0.title) })
        fan = Fan(parent: parent, items: items, placed: placed)
        fanHighlighted = nil
        fanID += 1
        return placed.shift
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

/// The action ring (M6): bubbles on a disc around the pointer. The highlighted bubble grows and turns orange, and its
/// name stands in the middle. On nothing, the middle says what letting go does.
/// Used live at the pointer and as the preview in settings.
struct RingView: View {
    let model: RingModel
    /// Clicking a bubble (live ring: choose it; preview: select it for editing).
    var onSlot: ((Int) -> Void)?
    /// Clicking the middle (live ring: back out of a group, or cancel).
    var onCenter: (() -> Void)?
    /// Preview: bubbles can be dragged onto each other to swap them.
    var onSwap: ((Int, Int) -> Void)?

    @RingIsCalm private var reduceMotion
    @Environment(\.colorScheme) private var look
    @Environment(\.colorSchemeContrast) private var contrast
    private var theme: WindowTheme { WindowTheme(dark: look == .dark, strong: contrast == .increased) }

    static let bubble = CGFloat(RingGeometry.bubble)
    /// Room for the bubbles, the chosen one's growth and its glow. Also how near a screen edge the ring opens, so it stays
    /// as it is.
    static func diameter(for size: ActionRingConfig.Size) -> CGFloat { (CGFloat(size.radius) + bubble / 2 * 1.2 + 52) * 2 }
    /// The live ring's panel: the ring plus room for the largest fan, its glow and its names.
    static func panelSize(for size: ActionRingConfig.Size) -> CGSize {
        let half = RingGeometry.reach(radius: size.radius)
        return CGSize(width: half.dx * 2, height: half.dy * 2)
    }
    static let fanBubble = CGFloat(RingGeometry.fanBubble)

    private var radius: CGFloat { CGFloat(model.size.radius) }
    private var count: Int { model.items.count }

    var body: some View {
        let ringD = Self.diameter(for: model.size)
        let d = model.roomForFans ? Self.panelSize(for: model.size) : CGSize(width: ringD, height: ringD)
        ZStack {
            let disc = (radius + Self.bubble / 2 + 12) * 2
            Circle()
                .fill(theme.ringDisc)
                .overlay(Circle().strokeBorder(theme.edge, lineWidth: 1))
                .shadow(color: .black.opacity(0.22), radius: 14, y: 5)
                .frame(width: disc, height: disc)
                .opacity(model.visible ? 1 : 0)
                .allowsHitTesting(false)

            if let fan = model.fan, model.visible {
                let p = RingGeometry.offset(slot: fan.parent, count: count, radius: Double(radius))
                let others = (0..<count).filter { $0 != fan.parent }.map { RingGeometry.offset(slot: $0, count: count, radius: Double(radius)) }
                FanView(fan: fan, from: CGPoint(x: p.dx, y: -p.dy), others: others.map { CGPoint(x: $0.dx, y: -$0.dy) }, highlighted: model.fanHighlighted)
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
        .overlay {
            if let fan = model.fan, let names = fan.placed.names, let j = model.fanHighlighted, model.visible, fan.items.indices.contains(j) {
                RingName(text: fan.items[j].title, theme: theme)
                    .offset(x: CGFloat(names[j].dx), y: -CGFloat(names[j].dy))
                    .id(j)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: model.fanHighlighted)
        .frame(width: d.width, height: d.height)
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
            .opacity(dim ? (fanParent != nil ? 0.3 : 0.72) : 1)
            .contentShape(Circle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item?.title ?? "Empty")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onSlot?(i) }
        // Its name is in the middle, so no tooltip beside it.
        .accessibilityHint(item?.title ?? "Empty")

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

    /// What the name in the middle is of.
    private struct Named: Hashable {
        var title: String
        /// Letting go fans it out.
        var fansOut = false
        /// The pointer is in its fan, and the one you're on there has its name beside it.
        var isSoft = false
    }

    private var named: Named? {
        guard let item = model.highlighted.flatMap({ model.items[safe: $0] ?? nil }) else { return nil }
        guard let fan = model.fan, let j = model.fanHighlighted, let inFan = fan.items[safe: j] else { return Named(title: item.title, fansOut: item.isGroup && model.fan == nil) }
        // Far from the middle, so beside the bubble. Near a screen edge there isn't always a free place there.
        return fan.placed.names == nil ? Named(title: inFan.title) : Named(title: item.title, isSoft: true)
    }

    private var center: some View {
        let named = named
        return ZStack {
            // Where you let go to cancel. A name takes its place, and it's back as soon as the pointer is.
            if named == nil {
                ZStack {
                    Circle()
                        .fill(theme.ringBubble)
                        .overlay(Circle().strokeBorder(theme.bubbleEdge, lineWidth: 1))
                        .shadow(color: theme.shadow, radius: 5, y: 2)
                    // Direction comet: where the pointer is heading.
                    if let angle = model.pointerAngle {
                        Circle()
                            .fill(theme.dotSmall)
                            .overlay { if let edge = theme.dotSmallEdge { Circle().strokeBorder(edge, lineWidth: 1) } }
                            .frame(width: 8, height: 8)
                            .offset(x: 27 * sin(angle), y: -27 * cos(angle))
                    }
                    VStack(spacing: 1) {
                        if model.inGroup {
                            Image(systemName: "chevron.backward").font(.system(size: 13, weight: .bold))
                            Text("Back").font(.system(size: 10, weight: .semibold))
                        } else {
                            Text(onSwap == nil ? "Cancel" : "Drag to\nswap")
                                .font(.system(size: 10, weight: .medium))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(theme.softText)
                        }
                    }
                    .foregroundStyle(theme.text)
                    .padding(6)
                }
                .transition(.opacity)
            }
        }
        .frame(width: 70, height: 70)
        .overlay {
            if let named {
                RingMiddleName(text: named.title, radius: Double(radius), hint: named.fansOut ? "arrow.up.forward.circle" : nil,
                               ink: named.isSoft ? theme.softText : theme.text, softInk: theme.softText)
                    .fixedSize()
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Circle())
        .onTapGesture { onCenter?() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.highlighted.flatMap { model.items[safe: $0] ?? nil }?.title ?? (model.inGroup ? "Back" : "Cancel"))
        .accessibilityAddTraits(.isButton)
    }
}

/// A fan: a soft half-circle track with bubbles that spring out from the ring bubble they belong to. The ring draws the
/// name of the one the pointer is on, beside it or in the middle.
struct FanView: View {
    let fan: RingModel.Fan
    /// The centre of the ring bubble the fan opens from, relative to the ring's centre (SwiftUI: y down).
    let from: CGPoint
    /// The ring's other bubbles. The track goes round them, so its ends never cover one.
    let others: [CGPoint]
    let highlighted: Int?

    @State private var out = false
    @RingIsCalm private var reduceMotion
    @Environment(\.colorScheme) private var look
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let g = fan.placed.fan
        let reach = out || reduceMotion, theme = WindowTheme(dark: look == .dark, strong: contrast == .increased)
        ZStack {
            // The track the bubbles sit on.
            GeometryReader { proxy in
                let c = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
                let track = Path { path in
                    // Angles count from the top here, and from the right there.
                    path.addArc(center: CGPoint(x: c.x + from.x, y: c.y + from.y), radius: g.radius,
                                startAngle: .radians(g.angle(of: 0) - .pi / 2), endAngle: .radians(g.angle(of: max(g.count - 1, 0)) + 0.001 - .pi / 2), clockwise: false)
                }
                .strokedPath(StrokeStyle(lineWidth: RingView.fanBubble + 12, lineCap: .round))
                .subtracting(Path { path in
                    let r = RingView.bubble / 2 + 3
                    for o in others { path.addEllipse(in: CGRect(x: c.x + o.x - r, y: c.y + o.y - r, width: 2 * r, height: 2 * r)) }
                })
                track.fill(theme.ringDisc).stroke(theme.edge, lineWidth: 1).shadow(color: .black.opacity(0.22), radius: 14, y: 5)
                    .opacity(reach ? 1 : 0)
            }
            .allowsHitTesting(false)

            ForEach(Array(fan.items.enumerated()), id: \.offset) { j, item in
                let target = fan.placed.bubbles[j]
                let on = highlighted == j
                RingBubble(item: item, on: on, size: RingView.fanBubble)
                    .opacity(highlighted != nil && !on ? 0.75 : 1)
                    .scaleEffect(reach ? 1 : 0.3)
                    .offset(x: reach ? CGFloat(target.dx) : from.x, y: reach ? -CGFloat(target.dy) : from.y)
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

/// Reduce Motion. Debug builds can ask for it with `-GlyoCalm YES`.
@propertyWrapper private struct RingIsCalm: DynamicProperty {
    @Environment(\.accessibilityReduceMotion) private var system
    var wrappedValue: Bool {
        #if DEBUG
        system || UserDefaults.standard.bool(forKey: "GlyoCalm")
        #else
        system
        #endif
    }
}

/// The name beside the fan bubble you're on.
private struct RingName: View {
    let text: String, theme: WindowTheme

    /// How wide it is on screen.
    static func width(_ text: String) -> Double {
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        return min((text as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 16, RingGeometry.nameWidth)
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(theme.text)
            .lineLimit(1)
            .frame(width: Self.width(text) < RingGeometry.nameWidth ? nil : RingGeometry.nameWidth - 16)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule(style: .circular).fill(theme.panel))
            .overlay(Capsule(style: .circular).strokeBorder(theme.edge, lineWidth: 1))
            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
    }
}

/// One bubble: its sign, and orange once you're on it.
struct RingBubble: View {
    let item: RingItem?
    var on = false
    var size: CGFloat = RingView.bubble

    @RingIsCalm private var reduceMotion

    @Environment(\.colorScheme) private var look
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let theme = WindowTheme(dark: look == .dark, strong: contrast == .increased)
        ZStack {
            if let item {
                Circle().fill(theme.ringBubble).shadow(color: theme.shadow, radius: 5, y: 2)
                Circle().fill(theme.action).opacity(on ? 1 : 0)
                Circle().strokeBorder(on ? theme.actionEdge ?? .clear : theme.bubbleEdge, lineWidth: 1)
                glyph(item, ink: on ? theme.onAction : theme.text)
                if item.isGroup {
                    Circle().strokeBorder(on ? theme.onAction : theme.bubbleGap, style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 3]))
                        .padding(4)
                }
            } else {
                Circle().strokeBorder(theme.bubbleGap, style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(on && !reduceMotion ? RingGeometry.grown : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.7), value: on)
    }

    @ViewBuilder
    private func glyph(_ item: RingItem, ink: Color) -> some View {
        switch item.icon {
        case let .symbol(name):
            Image(systemName: name)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(ink)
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

extension GlyoAction {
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
