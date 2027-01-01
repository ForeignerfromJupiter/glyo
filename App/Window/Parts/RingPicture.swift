import ActionEngine
import GlyoModel
import SwiftUI
import WindowLogic

/// The ring as it opens, to change in place: click a bubble, or drag it onto another to swap the two. The one you're on
/// grows and says its name in the middle, as on the screen. The others keep theirs
/// beside them, so you can find one. The two that stand inside make way.
struct RingPicture: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.windowIsCalm) private var calm
    @Environment(WindowModel.self) private var model
    /// Who is who, so a bubble that changes places moves there instead of turning into the other one.
    @State private var ids = Array(0..<ActionRingConfig.slotRange.upperBound)
    @State private var held: Held?
    @State private var didSwap = false
    /// The bubble under the pointer, by who it is.
    @State private var pointed: Int?
    @FocusState private var focused: Int?

    private struct Held: Equatable { var id: Int, hand: CGPoint }
    /// A bubble moves by itself only when one of these changes, never while it's in the hand.
    private struct Spot: Equatable { var index: Int, count: Int, makesRoom: Bool, isHeld: Bool }

    static let bubble = 56.0
    private var slots: [RingSlot?] { model.seen.ring.slots }
    /// A little less different than on the screen, so all three fit here.
    private var radius: Double { switch model.seen.ring.size { case .small: 90; case .medium: 104; case .large: 114 } }

    /// The bubble that's named in the middle: the one whose list is open, or the one you're on.
    private var named: Int? {
        guard held == nil else { return nil }
        let open = slots.indices.first { model.popup == .bubble($0) }
        #if DEBUG
        let on = DevWindow.pointing.bubble ?? (pointed ?? focused).flatMap { ids.firstIndex(of: $0) }
        #else
        let on = (pointed ?? focused).flatMap { ids.firstIndex(of: $0) }
        #endif
        return (open ?? on).flatMap { slots.indices.contains($0) && slots[$0] != nil ? $0 : nil }
    }

    var body: some View {
        let named = named
        let layout = RingLayout(count: slots.count, radius: radius), outer = (radius + Self.bubble / 2 + 7) * 2
        let from = held.flatMap { ids.firstIndex(of: $0.id) }, over = held.flatMap { h in from.flatMap { layout.over(h.hand, from: $0) } }
        ZStack {
            Circle().strokeBorder(theme.ringBand, lineWidth: Self.bubble + 14).frame(width: outer, height: outer).animation(calm ? nil : .easeOut(duration: 0.22), value: radius)
            Group {
                if let named, let slot = slots[named] {
                    RingMiddleName(text: RingWords.name(slot), radius: radius, ink: theme.text, softInk: theme.softText, size: 13)
                } else {
                    Text("Drag to swap").font(.window12).foregroundStyle(theme.softText)
                }
            }
            .transition(.opacity)
            .accessibilityHidden(true)
            ForEach(Array(zip(ids, slots.indices)), id: \.0) { id, i in
                let isHeld = held?.id == id, makesRoom = over == i
                let at = isHeld ? held!.hand : layout.place(makesRoom ? from! : i)
                bubble(id, i, isHeld: isHeld, layout: layout)
                    .onHover { on in if on { pointed = id } else if pointed == id { pointed = nil } }
                    .scaleEffect(named == i && !calm ? RingGeometry.grown : 1)
                    .background(alignment: .center) { name(i, in: layout).opacity(isHeld || makesRoom || named == i || named != nil && layout.side(i) == .inside ? 0 : 1).allowsHitTesting(false) }
                    .offset(x: at.x, y: at.y)
                    .animation(calm ? nil : .smooth(duration: 0.30), value: Spot(index: i, count: slots.count, makesRoom: makesRoom, isHeld: isHeld))
                    .animation(calm ? nil : .easeOut(duration: 0.22), value: radius)
                    .zIndex(isHeld ? 2 : named == i ? 1 : 0)
                    .transition(.opacity)
            }
        }
        .frame(width: WindowSize.columnWidth, height: outer)
        .animation(calm ? nil : .easeOut(duration: 0.22), value: radius)
        .animation(calm ? nil : .snappy(duration: 0.14), value: named)
        .onChange(of: slots) { old, new in follow(old, new) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("The ring, \(slots.count) bubbles")
    }

    // MARK: One bubble

    private func bubble(_ id: Int, _ i: Int, isHeld: Bool, layout: RingLayout) -> some View {
        let slot = slots[i], isOpen = model.popup == .bubble(i)
        return Button { model.toggle(.bubble(i)) } label: {
            BubbleIcon(slot: slot, ink: isOpen ? theme.onAction : theme.text)
        }
        .buttonStyle(BubblePress(isPicked: isOpen, isGap: slot == nil, isHeld: isHeld))
        .focused($focused, equals: id)
        .anchorPreference(key: PopupFrameKey.self, value: .bounds) { isOpen ? $0 : nil }
        .highPriorityGesture(DragGesture(minimumDistance: 4).onChanged { drag in
            if held == nil { model.closeList() }
            let home = layout.place(ids.firstIndex(of: id) ?? i)
            held = Held(id: id, hand: CGPoint(x: home.x + drag.translation.width, y: home.y + drag.translation.height))
        }.onEnded { drag in
            guard let held, let from = ids.firstIndex(of: id) else { return }
            let to = layout.landing(of: from, at: held.hand, speed: CGVector(dx: drag.velocity.width, dy: drag.velocity.height))
            if let to { swap(from, to) }
            self.held = nil
        })
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            guard press.modifiers.contains(.option) else { return .ignored }
            step(id, press.key == .rightArrow ? 1 : -1)
            return .handled
        }
        .help(slot == nil ? "An empty place" : "")
        .accessibilityLabel(slot.map(RingWords.name) ?? "An empty place")
        .accessibilityValue("Bubble \(i + 1) of \(slots.count). \(RingWords.Kind(slot).title)")
        .accessibilityHint("Change what it does")
        .accessibilityAction(named: "Move clockwise") { step(id, 1) }
        .accessibilityAction(named: "Move counterclockwise") { step(id, -1) }
    }

    @ViewBuilder
    private func name(_ i: Int, in layout: RingLayout) -> some View {
        if let slot = slots[i] {
            let far = Self.bubble / 2 + 8
            let text = Text(RingWords.name(slot)).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.text).lineLimit(1).accessibilityHidden(true)
            // As wide as the page has room for.
            let room = WindowSize.columnWidth / 2 - abs(layout.place(i).x) - far
            switch layout.side(i) {
            // The names of the top and the bottom one stand in the middle, where there's room.
            case .inside: text.frame(width: 110).offset(y: i == 0 ? 61 : -61)
            case .left: text.frame(width: room, alignment: .trailing).offset(x: -far - room / 2)
            case .right: text.frame(width: room, alignment: .leading).offset(x: far + room / 2)
            }
        }
    }

    // MARK: Changing places

    private func swap(_ a: Int, _ b: Int) {
        guard let change = model.ringWords.swapping(a, b) else { return }
        didSwap = true
        ids.swapAt(a, b)
        model.make(change)
    }

    private func step(_ id: Int, _ by: Int) {
        guard let from = ids.firstIndex(of: id), from < slots.count else { return }
        swap(from, (from + by + slots.count) % slots.count)
        focused = id
    }

    /// Undo swaps two as well: they move back.
    private func follow(_ old: [RingSlot?], _ new: [RingSlot?]) {
        if didSwap { didSwap = false; return }
        guard old.count == new.count else { return }
        let changed = old.indices.filter { old[$0] != new[$0] }
        if changed.count == 2, old[changed[0]] == new[changed[1]], old[changed[1]] == new[changed[0]] { ids.swapAt(changed[0], changed[1]) }
    }
}

/// What stands on a bubble: the app's icon, a sign, or the keys it presses.
struct BubbleIcon: View {
    let slot: RingSlot?
    let ink: Color
    /// Of the whole bubble.
    var size = RingPicture.bubble

    var body: some View {
        Group {
            switch slot {
            case let .action(.openApp(path))? where !path.isEmpty: AppIcon(path: path, size: size * 0.68)
            case let .action(.keyboardShortcut(keys))?:
                Text(keys.displayString).font(.system(size: size * 0.26, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 5)
            case let .action(action)?: sign(action.symbol)
            case .group?: sign("ellipsis")
            case let .smart(group)?: sign(SmartRing.symbol(group))
            case nil: sign("plus").opacity(0.7)
            }
        }
        .foregroundStyle(ink)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// The thin ones, as drawn: every filled sign has one.
    private func sign(_ name: String) -> some View { Image(systemName: name.replacingOccurrences(of: ".fill", with: "")).font(.system(size: size * 0.34, weight: .medium)) }
}

private struct BubblePress: ButtonStyle {
    let isPicked: Bool, isGap: Bool, isHeld: Bool
    func makeBody(configuration: Configuration) -> some View { Face(label: configuration.label, isPressed: configuration.isPressed, isPicked: isPicked, isGap: isGap, isHeld: isHeld) }

    private struct Face<Label: View>: View {
        @Environment(\.windowTheme) private var theme
        let label: Label, isPressed: Bool, isPicked: Bool, isGap: Bool, isHeld: Bool
        @State private var isOver = false

        private var fill: Color {
            if isPicked { return isPressed ? theme.actionDown : isOver ? theme.actionOver : theme.action }
            if isHeld || isPressed { return theme.bubbleDown }
            return isOver ? theme.bubbleOver : isGap ? .clear : theme.bubble
        }

        var body: some View {
            label
                .background {
                    Circle().fill(fill)
                        // On the disc only: the icon and the name have none.
                        .shadow(color: isGap ? .clear : theme.shadow, radius: isHeld ? 12 : 5, y: isHeld ? 6 : 2)
                }
                .overlay {
                    if isGap, !isPicked {
                        Circle().strokeBorder(theme.bubbleGap, style: StrokeStyle(lineWidth: 1.25, dash: [4, 4]))
                    } else {
                        Circle().strokeBorder(isPicked ? theme.actionEdge ?? .clear : theme.bubbleEdge, lineWidth: 1)
                    }
                }
                .contentShape(Circle())
                .modifier(KeyboardLine(radius: RingPicture.bubble / 2))
                .onHover { isOver = $0 }
        }
    }
}
