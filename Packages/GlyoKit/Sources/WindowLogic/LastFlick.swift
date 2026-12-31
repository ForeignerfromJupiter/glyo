import Foundation

/// Your own last turn of the wheel, as the window draws it: how fast the page moved while you turned, and how it came to
/// rest. Fed from the scroll events that reach the window, so it's what every other app gets too.
public struct LastFlick: Equatable, Sendable {
    public struct Curve: Equatable, Sendable {
        /// Speed over time, 0 to 1, evenly spaced.
        public var heights: [Double]
        /// Where turning ends and gliding begins, 0 to 1.
        public var split: Double?

        public init(heights: [Double], split: Double?) {
            self.heights = heights
            self.split = split
        }
    }

    private struct Sample: Equatable, Sendable { var time: Double, points: Double, gliding: Bool }

    private var now: [Sample] = []
    private var last: [Sample] = []

    public init() {}

    /// One scroll event. `points` is how far the page moved, `gliding` is true once the wheel was let go.
    public mutating func add(at time: Double, points: Double, gliding: Bool) {
        // A pause, or turning again during a glide: a new flick.
        if let before = now.last, time - before.time > 0.4 || (before.gliding && !gliding) { now = [] }
        now.append(Sample(time: time, points: abs(points), gliding: gliding))
        if now.count > 1500 { now.removeFirst(500) }
        // The one shown stays until the new one really glides.
        if now.count(where: \.gliding) >= 6 { last = now }
    }

    /// Nil until something has glided.
    public func curve(points count: Int) -> Curve? {
        guard let release = last.firstIndex(where: \.gliding), let end = last.last?.time, count > 1 else { return nil }
        let letGo = last[release].time, glide = max(end - letGo, 0.05)
        // Only the end of a long turn, or the glide would be too narrow to see.
        let start = max(last[0].time, letGo - glide * 0.6), length = end - start
        guard length > 0 else { return nil }
        // How far the page has gone at any moment: an event's points were travelled since the event before it. The speed is the
        // difference over a short stretch, so it doesn't matter how the events fall between the points of the drawing.
        var gone = 0.0
        let far = last.map { sample -> Double in gone += sample.points; return gone }
        func distance(_ t: Double) -> Double {
            var low = 0, high = last.count - 1
            guard t > last[0].time else { return far[0] }
            guard t < last[high].time else { return far[high] }
            while high - low > 1 { let middle = (low + high) / 2; if last[middle].time <= t { low = middle } else { high = middle } }
            let span = last[high].time - last[low].time
            return span > 0 ? far[low] + (far[high] - far[low]) * (t - last[low].time) / span : far[high]
        }
        let reach = max(length / Double(count) * 1.5, 0.022)
        var heights = (0..<count).map { i -> Double in
            let t = start + length * Double(i) / Double(count - 1)
            let from = max(t - reach, start), to = min(t + reach, end)
            return (distance(to) - distance(from)) / max(to - from, 0.001)
        }
        guard let top = heights.max(), top > 0 else { return nil }
        heights = heights.map { $0 / top }
        return Curve(heights: heights, split: (letGo - start) / length)
    }
}
