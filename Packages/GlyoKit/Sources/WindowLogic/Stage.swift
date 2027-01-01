import CoreGraphics

/// Where the drawing of the mouse stands in the window: its scale, and the place of its top left corner.
public struct StageCamera: Equatable, Sendable {
    public var scale: Double, x: Double, y: Double

    public init(scale: Double, x: Double, y: Double) {
        self.scale = scale
        self.x = x
        self.y = y
    }

    /// The whole mouse, in the middle of the window.
    public static let home = StageCamera(scale: 1.47, x: 299.5, y: 42)
    /// The largest the drawing is ever shown.
    public static let closest = 2.55

    /// Moved in on one part, which always lands in the same place. For the pointer you see more of the mouse, because
    /// that's what you move.
    public static func near(_ spot: CGPoint, isPointer: Bool) -> StageCamera {
        let scale = isPointer ? 1.75 : closest
        let to = isPointer ? CGPoint(x: 226, y: 420) : CGPoint(x: 226, y: 330)
        return StageCamera(scale: scale, x: to.x - spot.x * scale, y: to.y - spot.y * scale)
    }

    /// The whole mouse beside a page that isn't about one of its parts.
    public static func aside(body: CGRect) -> StageCamera {
        let scale = min(402 / max(body.height, 1), 320 / max(body.width, 1))
        return StageCamera(scale: scale, x: 232 - body.midX * scale, y: 330 - body.midY * scale)
    }

    /// A place in the drawing, in the window.
    public func point(_ p: CGPoint) -> CGPoint { CGPoint(x: x + p.x * scale, y: y + p.y * scale) }
}

/// The name of a part beside the whole mouse.
public struct StageLabel: Equatable, Sendable {
    public var kind: MousePart.Kind
    public var isLeft: Bool
    /// The middle of the row.
    public var y: Double
}

/// The part of the drawing a small round picture shows.
public struct CutOut: Equatable, Sendable {
    /// The parts that share this view.
    public var parts: Set<String>
    public var center: CGPoint
    public var side: Double
}

/// Places for everything around a mouse, worked out from its drawing, so a new shape needs nothing typed in by hand.
public enum Stage {
    /// A free place on the palm for the pointer's dot.
    public static func pointerSpot(body: CGRect, avoiding spots: [CGRect], isInside: (CGPoint) -> Bool) -> CGPoint {
        let best = CGPoint(x: body.minX + body.width * 0.62, y: body.minY + body.height * 0.75)
        func isFree(_ p: CGPoint) -> Bool { isInside(p) && !spots.contains { $0.insetBy(dx: -14, dy: -14).contains(p) } }
        if isFree(best) { return best }
        // Looks around it in growing circles.
        for radius in stride(from: 8.0, through: 160, by: 8) {
            for step in 0..<16 {
                let a = Double(step) / 16 * 2 * .pi
                let p = CGPoint(x: best.x + cos(a) * radius, y: best.y + sin(a) * radius)
                if isFree(p) { return p }
            }
        }
        return CGPoint(x: body.midX, y: body.midY)
    }

    /// A line that ends on the mouse, cut where it first meets it. Walks in small steps, then finds the edge exactly.
    public static func cut(_ points: [CGPoint], isInside: (CGPoint) -> Bool) -> (outside: [CGPoint], inside: [CGPoint]) {
        guard let first = points.first else { return ([], []) }
        if isInside(first) { return ([], points) }
        for i in 1..<max(points.count, 1) {
            let a = points[i - 1], b = points[i], steps = max(Int(hypot(b.x - a.x, b.y - a.y) / 5), 1)
            func at(_ t: Double) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
            guard let step = (1...steps).first(where: { isInside(at(Double($0) / Double(steps))) }) else { continue }
            var out = Double(step - 1) / Double(steps), into = Double(step) / Double(steps)
            for _ in 0..<8 {
                let middle = (out + into) / 2
                if isInside(at(middle)) { into = middle } else { out = middle }
            }
            return (Array(points[..<i]) + [at(into)], [at(into)] + points[i...])
        }
        return (points, [])
    }

    /// The first and last row a name may stand in. On the right, the ring has the row below.
    private static let top = 142.0, bottomLeft = 542.0, bottomRight = 442.0
    public static let ringRow = 542.0
    /// A name with two lines and some air.
    private static let gap = 100.0

    /// Puts each name level with its part, a little higher, and apart from the others.
    public static func labels(_ parts: [(kind: MousePart.Kind, dot: CGPoint?)], bodyMiddle: Double) -> [StageLabel] {
        func isLeft(_ kind: MousePart.Kind, _ dot: CGPoint?) -> Bool {
            if kind == .wheel || kind == .behindWheel { return false }
            guard let dot else { return true }
            // The pointer's dot is on the palm. Only a ball is clearly on one side.
            return kind == .pointer ? dot.x < bodyMiddle - 25 : dot.x < bodyMiddle
        }
        return [true, false].flatMap { left -> [StageLabel] in
            let side = parts.filter { isLeft($0.kind, $0.dot) == left }.sorted { ($0.dot?.y ?? .infinity) < ($1.dot?.y ?? .infinity) }
            guard !side.isEmpty else { return [] }
            let last = left ? bottomLeft : bottomRight
            let step = side.count > 1 ? min(gap, (last - top) / Double(side.count - 1)) : gap
            let wanted = side.map { ($0.dot.map { StageCamera.home.point($0).y } ?? last) - 19 }
            let rows = spread(wanted, step: step, from: top, to: last)
            return zip(side, rows).map { StageLabel(kind: $0.kind, isLeft: left, y: $1) }
        }
    }

    /// The closest places to `wanted` (in order) that are at least `step` apart and inside the limits.
    private static func spread(_ wanted: [Double], step: Double, from low: Double, to high: Double) -> [Double] {
        // Taking the steps out turns "at least a step apart" into "never going down": neighbours that would are averaged.
        var groups: [(sum: Double, count: Int)] = []
        for (i, y) in wanted.enumerated() {
            groups.append((y - Double(i) * step, 1))
            while groups.count > 1, groups[groups.count - 1].sum / Double(groups[groups.count - 1].count) < groups[groups.count - 2].sum / Double(groups[groups.count - 2].count) {
                let last = groups.removeLast()
                groups[groups.count - 1].sum += last.sum
                groups[groups.count - 1].count += last.count
            }
        }
        let level = groups.flatMap { Array(repeating: $0.sum / Double($0.count), count: $0.count) }
        let highest = high - Double(wanted.count - 1) * step
        return level.enumerated().map { min(max($1, low), highest) + Double($0) * step }
    }

    // MARK: Small round pictures

    public struct Drawn: Equatable, Sendable {
        public var id: String
        public var rect: CGRect
        public var isWheel: Bool
        /// A thumb wheel or a thumb rest: never shares a view.
        public var isPad: Bool

        public init(id: String, rect: CGRect, isWheel: Bool, isPad: Bool) {
            self.id = id
            self.rect = rect
            self.isWheel = isWheel
            self.isPad = isPad
        }
    }

    /// What the small picture of some parts shows. Two that sit together share one view, so its place tells which it is.
    public static func cutOut(for ids: [String], in drawn: [Drawn]) -> CutOut {
        var shown = Set(ids)
        if ids.count == 1, let mine = drawn.first(where: { $0.id == ids[0] }), !mine.isPad {
            for other in drawn where other.id != mine.id && !other.isPad {
                let near = distance(mine.rect, other.rect)
                if near < (mine.isWheel || other.isWheel ? 22 : 14) { shown.insert(other.id) }
            }
        }
        let bounds = drawn.filter { shown.contains($0.id) }.map(\.rect).reduce(CGRect.null) { $0.union($1) }
        return CutOut(parts: shown, center: CGPoint(x: bounds.midX, y: bounds.midY), side: max(62, max(bounds.width, bounds.height) * 1.35))
    }

    /// The pointer isn't a button: its picture is the whole mouse.
    public static func wholeCutOut(body: CGRect) -> CutOut {
        CutOut(parts: [], center: CGPoint(x: body.midX, y: body.midY), side: max(body.width, body.height) * 1.06)
    }

    private static func distance(_ a: CGRect, _ b: CGRect) -> Double {
        hypot(max(0, max(a.minX, b.minX) - min(a.maxX, b.maxX)), max(0, max(a.minY, b.minY) - min(a.maxY, b.maxY)))
    }
}
