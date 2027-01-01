import CoreGraphics

/// Where the bubbles stand in the picture of the ring, and where one lands that's let go. All of it from the middle.
public struct RingLayout: Equatable, Sendable {
    public var count: Int
    public var radius: Double

    public init(count: Int, radius: Double) {
        self.count = count
        self.radius = radius
    }

    /// How near a bubble has to come to another to take its place.
    static let reach = 46.0
    /// It goes on for this long at the speed it was let go with, and no faster than this.
    static let ahead = 0.12, fastest = 2200.0

    /// Clockwise from the top.
    public func place(_ i: Int) -> CGPoint {
        let angle = Double(i) / Double(count) * 2 * .pi
        return CGPoint(x: sin(angle) * radius, y: -cos(angle) * radius)
    }

    /// Where a bubble's name goes: beside it, or in the middle for the top and the bottom one.
    public enum Side: Sendable { case left, right, inside }
    public func side(_ i: Int) -> Side {
        let x = place(i).x
        return abs(x) < 1 ? .inside : x < 0 ? .left : .right
    }

    private func nearest(_ p: CGPoint) -> Int? {
        let all = (0..<count).map { (i: $0, far: hypot(place($0).x - p.x, place($0).y - p.y)) }
        return all.min { $0.far < $1.far }.flatMap { $0.far <= Self.reach ? $0.i : nil }
    }

    /// The bubble it would swap with if it were let go here.
    public func over(_ p: CGPoint, from i: Int) -> Int? { nearest(p).flatMap { $0 == i ? nil : $0 } }

    /// The last bubble on its way. Nil: it goes home.
    public func landing(of i: Int, at p: CGPoint, speed: CGVector) -> Int? {
        let fast = hypot(speed.dx, speed.dy), k = fast > Self.fastest ? Self.fastest / fast : 1
        let way = CGVector(dx: speed.dx * k * Self.ahead, dy: speed.dy * k * Self.ahead)
        let last = (0...24).reversed().lazy.compactMap { step in
            nearest(CGPoint(x: p.x + way.dx * Double(step) / 24, y: p.y + way.dy * Double(step) / 24))
        }.first
        return last == i ? nil : last
    }
}
