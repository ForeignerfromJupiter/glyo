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
