import Foundation

/// Where things go on the action ring (M6). Pure math, so it's unit-tested.
public enum RingGeometry {
    /// The slot the pointer points at, or nil inside the dead zone (release there to cancel).
    /// `dx` grows to the right and `dy` grows upward; slot 0 is at the top, then clockwise.
    public static func slot(dx: Double, dy: Double, count: Int, deadZone: Double = 30) -> Int? {
        guard count > 0, dx * dx + dy * dy >= deadZone * deadZone else { return nil }
        var angle = atan2(dx, dy)          // 0 at the top, clockwise positive
        if angle < 0 { angle += 2 * .pi }
        let width = 2 * .pi / Double(count)
        return Int(((angle + width / 2) / width).rounded(.down)) % count
    }

    /// The centre of slot `index`, relative to the ring's centre (dx right, dy up).
    public static func offset(slot index: Int, count: Int, radius: Double) -> (dx: Double, dy: Double) {
        let angle = 2 * .pi * Double(index) / Double(max(count, 1))
        return (radius * sin(angle), radius * cos(angle))
    }

    /// Keeps a ring of `radius` (plus margin) fully inside `bounds`, moving its centre as little as possible.
    public static func clampedCenter(x: Double, y: Double, radius: Double, margin: Double = 24,
                                     minX: Double, minY: Double, maxX: Double, maxY: Double) -> (x: Double, y: Double) {
        let r = radius + margin
        return (min(max(x, minX + r), maxX - r), min(max(y, minY + r), maxY - r))
    }

    /// A half circle of bubbles that opens outward from one ring bubble (a group, or an app's windows). Moving
    /// straight on from the bubble reaches the middle of the fan, so choosing is one continuous motion.
    /// Angles: 0 is up, clockwise; offsets are relative to the bubble the fan opens from (dx right, dy up).
    public struct Fan: Equatable, Sendable {
        /// Distance between neighbouring fan bubbles, along the arc.
        public static let spacing = 58.0
        public static let minRadius = 96.0
        /// The widest a fan opens (150°), so its ends stay clear of the ring's neighbouring bubbles.
        public static let maxSpread = 150.0 * .pi / 180
        /// The largest fan radius (a full fan of 8).
        public static let maxRadius = Fan(count: 8, direction: 0).radius

        public let count: Int
        /// Where the middle of the fan points.
        public var direction: Double
        /// Distance from the bubble the fan opens from to each fan bubble.
        public let radius: Double
        /// Angle between the first and the last fan bubble.
        public let spread: Double

        public init(count: Int, direction: Double) {
            self.count = max(count, 0)
            self.direction = direction
            let arc = Double(max(count - 1, 0)) * Self.spacing
            radius = max(Self.minRadius, arc / Self.maxSpread)
            spread = arc / radius
        }

        /// Angle between neighbouring bubbles (a lone bubble gets a comfortable slice of its own).
        var step: Double { count > 1 ? spread / Double(count - 1) : 0.9 }

        public func angle(of index: Int) -> Double {
            count > 1 ? direction - spread / 2 + step * Double(index) : direction
        }

        public func offset(of index: Int) -> (dx: Double, dy: Double) {
            let a = angle(of: index)
            return (radius * sin(a), radius * cos(a))
        }

        /// The fan bubble the pointer points at, given relative to the bubble the fan opens from, or nil when
        /// it's too close to that bubble or off to the side of the fan.
        public func item(dx: Double, dy: Double, minDistance: Double = 30) -> Int? {
            guard count > 0, dx * dx + dy * dy >= minDistance * minDistance else { return nil }
            let off = angleBetween(atan2(dx, dy), direction)
            guard abs(off) <= spread / 2 + step / 2 else { return nil }
            guard count > 1 else { return 0 }
            return min(max(Int(((off + spread / 2) / step).rounded()), 0), count - 1)
        }
    }
}

/// The signed difference a − b, wrapped into −π...π.
public func angleBetween(_ a: Double, _ b: Double) -> Double {
    atan2(sin(a - b), cos(a - b))
}

// MARK: A fan near a screen edge

extension RingGeometry {
    /// Bubble sizes, and how much the one you're on grows.
    public static let bubble = 56.0, fanBubble = 46.0, grown = 1.16
    /// A name's height, and the widest it gets before it ends in "…".
    public static let nameHeight = 20.0, nameWidth = 230.0

    /// How wide the name in the middle can be when it's this high, so that no corner of it comes near a bubble, also not
    /// one that has grown.
    public static func middleWidth(radius: Double, height: Double) -> Double {
        let free = radius - bubble / 2 * grown - 4
        return 2 * max(free * free - height * height / 4, 0).squareRoot()
    }

    /// How many lines words of these widths take. Nil: one of them is wider than a line.
    public static func lines(_ words: [Double], space: Double, room: Double) -> Int? {
        var count = 1, at = 0.0
        for word in words {
            guard word <= room else { return nil }
            if at > 0, at + space + word > room { count += 1; at = word } else { at += (at > 0 ? space : 0) + word }
        }
        return count
    }

    /// A place relative to the ring's centre (dx right, dy up).
    public struct Offset: Equatable, Sendable {
        public var dx: Double, dy: Double
        public init(dx: Double, dy: Double) { (self.dx, self.dy) = (dx, dy) }
        public static let zero = Offset(dx: 0, dy: 0)
    }

    /// The screen around the ring, seen from its centre.
    public struct Room: Equatable, Sendable {
        public var minX: Double, minY: Double, maxX: Double, maxY: Double
        public init(minX: Double, minY: Double, maxX: Double, maxY: Double) { (self.minX, self.minY, self.maxX, self.maxY) = (minX, minY, maxX, maxY) }

        /// The same screen once the ring moved.
        public func moved(by s: Offset) -> Room { Room(minX: minX - s.dx, minY: minY - s.dy, maxX: maxX - s.dx, maxY: maxY - s.dy) }
        func holds(_ o: Offset, half: Double) -> Bool { holds(o, half, half) }
        func holds(_ o: (dx: Double, dy: Double), half: Double) -> Bool { holds(Offset(dx: o.dx, dy: o.dy), half, half) }
        func holds(_ o: Offset, _ w: Double, _ h: Double) -> Bool { o.dx - w >= minX && o.dx + w <= maxX && o.dy - h >= minY && o.dy + h <= maxY }
    }

    public struct PlacedFan: Equatable, Sendable {
        public var fan: Fan
        /// How far the whole ring moves in, so all of it is on screen.
        public var shift: Offset
        /// The middle of each bubble.
        public var bubbles: [Offset]
        /// The middle of each name, by its bubble. Nil: one of them would cover another bubble, so all of them go in the
        /// middle of the ring.
        public var names: [Offset]?
    }

    public enum Aim: Equatable, Sendable {
        /// A bubble of the ring (nil: the middle).
        case slot(Int?)
        case fan(Int)
        /// The same as `slot`, and it folds the open fan away.
        case folds(Int?)
    }

    /// Half the live ring's panel: the ring, the largest fan and its names.
    public static func reach(radius: Double) -> Offset {
        let fan = radius + Fan.maxRadius
        return Offset(dx: fan + beside + nameWidth + 12, dy: fan + 72)
    }

    /// From the middle of a fan bubble to where its name starts beside it, and to the middle of a name above or below.
    private static let beside = 32.0, above = 38.0

    /// What the pointer is on. An open fan: past the ring, the pointer chooses among the fan's bubbles. Moving to
    /// another bubble, or back toward the middle, folds it.
    public static func aim(dx: Double, dy: Double, count: Int, radius: Double, fan: Fan?, parent: Int) -> Aim {
        let distance = hypot(dx, dy), p = offset(slot: parent, count: count, radius: radius)
        if let fan, distance >= radius + 12, let j = fan.item(dx: dx - p.dx, dy: dy - p.dy) { return .fan(j) }
        let slot = slot(dx: dx, dy: dy, count: count, deadZone: 34)
        return fan != nil && (slot != parent || distance < radius - 40) ? .folds(slot) : .slot(slot)
    }

    /// Where a fan opens, so that all of it is on screen and none of it covers the ring. Straight outward if that fits.
    /// Otherwise it turns as little as needed, but never so far that its ends come near the ring's other bubbles. If that
    /// isn't enough, the whole ring moves in by the smallest step that is.
    /// - Parameter names: how wide each name is.
    public static func place(items: Int, slot: Int, slots: Int, radius: Double, room: Room, names: [Double]) -> PlacedFan {
        let p = offset(slot: slot, count: slots, radius: radius), outward = 2 * .pi * Double(slot) / Double(max(slots, 1))
        func bubbles(_ f: Fan) -> [Offset] { (0..<items).map { let o = f.offset(of: $0); return Offset(dx: p.dx + o.dx, dy: p.dy + o.dy) } }
        // As far as the widest fan reaches anyway.
        let straight = Fan(count: items, direction: outward), most = max((Fan.maxSpread - straight.spread) / 2, 0), step = Double.pi / 12
        let turns: [Double] = [0] + (1...6).flatMap { (i: Int) -> [Double] in
            let turn = min(Double(i) * step, most)
            return [turn, -turn]
        }
        var best = (fan: straight, shift: Offset.zero, far: Double.infinity)
        for turn in turns {
            var fan = straight
            fan.direction += turn
            let shift = shiftIn(bubbles(fan), radius: radius, room: room), far = hypot(shift.dx, shift.dy)
            if far < best.far - 0.5 { best = (fan, shift, far) }
            if far == 0 { break }
        }
        let b = bubbles(best.fan), ring = (0..<slots).map { let o = offset(slot: $0, count: slots, radius: radius); return Offset(dx: o.dx, dy: o.dy) }
        let room = room.moved(by: best.shift)
        let placed = b.indices.compactMap { j in name(of: j, angle: best.fan.angle(of: j), width: names[j], bubbles: b, ring: ring, room: room) }
        return PlacedFan(fan: best.fan, shift: best.shift, bubbles: b, names: placed.count == b.count ? placed : nil)
    }

    /// The smallest step that brings the ring and its fan on screen, with room above and below each bubble for its name.
    private static func shiftIn(_ bubbles: [Offset], radius: Double, room: Room) -> Offset {
        let ring = radius + bubble / 2 + 12
        func step(_ low: Double, _ high: Double, _ from: Double, _ to: Double) -> Double {
            if high - low > to - from { return (from + to - low - high) / 2 }
            // Whole points, like the pointer that comes along.
            return (low < from ? from - low : high > to ? to - high : 0).rounded(.awayFromZero)
        }
        let x = bubbles.map(\.dx), y = bubbles.map(\.dy), side = fanBubble / 2 * grown + 1, end = above + nameHeight / 2 + 6
        return Offset(dx: step(min((x.min() ?? 0) - side, -ring), max((x.max() ?? 0) + side, ring), room.minX, room.maxX),
                      dy: step(min((y.min() ?? 0) - end, -ring), max((y.max() ?? 0) + end, ring), room.minY, room.maxY))
    }

    /// On the far side of its bubble, away from the ring. Where that runs off the screen or into another bubble, the first
    /// place near it that doesn't. Nil: there is none.
    private static func name(of j: Int, angle a: Double, width: Double, bubbles: [Offset], ring: [Offset], room: Room) -> Offset? {
        let b = bubbles[j], w = width / 2, right = sin(a) > 0 ? 1.0 : -1, up = cos(a) > 0 ? 1.0 : -1
        let sides = [right, -right].map { (way: Double) in Offset(dx: b.dx + way * (beside + w), dy: b.dy) }
        // Over or under it, in the middle or to one side, and always on screen. A long one may need to go past its neighbours.
        let ends = [up, -up].flatMap { (end: Double) in
            [0.0, 10, 20, 30, 40].flatMap { (more: Double) in
                [0, right, -right].map { (way: Double) -> Offset in
                    let x = b.dx + way * (w - fanBubble / 2)
                    return Offset(dx: min(max(x, room.minX + 6 + w), room.maxX - 6 - w), dy: b.dy + end * (above + more))
                }
            }
        }
        // Anywhere else near it.
        let near = [0.0, 1, -1, 2, -2, 3, -3, 4, -4].flatMap { (x: Double) in
            [0.0, 10, -10, 20, -20, 30, -30, 40, -40, 50, -50, 60, -60].map { Offset(dx: b.dx + x / 4 * right * (beside + w), dy: b.dy + $0 * up) }
        }
        func gap(_ n: Offset, _ o: Offset) -> Double { hypot(max(abs(o.dx - n.dx) - w, 0), max(abs(o.dy - n.dy) - nameHeight / 2, 0)) }
        return ((abs(sin(a)) > 0.6 ? sides + ends : ends + sides) + near).first { n in
            let own = gap(n, b)
            // By its own bubble, which has grown, and nearer to it than to any other.
            return room.holds(n, w, nameHeight / 2) && own >= fanBubble / 2 * grown + 1 && own <= 60
                && !bubbles.indices.contains { $0 != j && gap(n, bubbles[$0]) < max(own, fanBubble / 2 + 1) }
                && !ring.contains { gap(n, $0) < bubble / 2 + 1 }
        }
    }
}
