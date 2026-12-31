import CoreGraphics
import Testing
@testable import WindowLogic

/// Where the drawings have their parts (App/Resources/MouseArt, in the drawing's 300 × 400 units).
private enum Art {
    struct Shape { var body: CGRect; var spots: [String: CGRect] }
    static func r(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGRect { CGRect(x: a, y: b, width: c - a, height: d - b) }
    static let mx = Shape(body: r(50, 54, 253, 339), spots: [
        "gesture": r(59, 230, 133, 308), "forward": r(103, 187, 114, 204), "back": r(112, 210, 124, 230), "middle": r(134, 80, 160, 114),
        "thumbwheel": r(92, 146, 110, 178), "smartshift": r(159, 125, 173, 140)])
    static let gaming = Shape(body: r(61, 64, 247, 334), spots: [
        "forward": r(73, 140, 90, 168), "back": r(91, 171, 110, 203), "dpi": r(150, 129, 173, 149), "middle": r(127, 79, 150, 114)])
    static let vertical = Shape(body: r(61, 61, 252, 334), spots: ["forward": r(97, 137, 127, 177), "back": r(94, 164, 129, 210), "middle": r(187, 128, 228, 185)])
    static let trackball = Shape(body: r(39, 50, 265, 350), spots: [
        "ball": r(45, 128, 109, 197), "forward": r(56, 212, 86, 238), "back": r(77, 245, 98, 273), "middle": r(147, 74, 170, 107)])
    static let ambidextrous = Shape(body: r(63, 68, 240, 326), spots: [
        "forward": r(73, 148, 91, 177), "back": r(87, 184, 102, 216), "forward2": r(209, 133, 222, 161), "back2": r(216, 161, 237, 230), "middle": r(125, 85, 153, 122)])
    static let travel = Shape(body: r(37, 123, 263, 263), spots: ["middle": r(104, 164, 142, 200)])
    static let all = [mx, gaming, vertical, trackball, ambidextrous, travel]
}

@Suite struct StageTests {
    @Test func theCloseViewPutsThePartInItsPlace() {
        let wheel = CGPoint(x: 147, y: 97)
        let near = StageCamera.near(wheel, isPointer: false)
        #expect(near.scale == 2.55)
        #expect(near.point(wheel) == CGPoint(x: 226, y: 330))
        let pointer = StageCamera.near(CGPoint(x: 172, y: 268), isPointer: true)
        #expect(pointer.scale == 1.75)
        #expect(pointer.point(CGPoint(x: 172, y: 268)).y == 420)
        #expect(StageCamera.home.point(.zero) == CGPoint(x: 299.5, y: 42))
    }

    @Test func thePointersDotIsOnTheMouseAndOffItsButtons() {
        for shape in Art.all {
            let dot = Stage.pointerSpot(body: shape.body, avoiding: Array(shape.spots.values)) { shape.body.insetBy(dx: 12, dy: 12).contains($0) }
            #expect(shape.body.contains(dot))
            for spot in shape.spots.values { #expect(!spot.insetBy(dx: -8, dy: -8).contains(dot)) }
        }
        // Where the drawings have it, give or take the width of the dot.
        let mx = Stage.pointerSpot(body: Art.mx.body, avoiding: Array(Art.mx.spots.values)) { _ in true }
        #expect(abs(mx.x - 178) < 12 && abs(mx.y - 268) < 12)
    }

    private func labels(_ shape: Art.Shape, _ kinds: [MousePart.Kind: String], pointer: CGPoint) -> [StageLabel] {
        let dots = kinds.map { ($0.key, CGPoint(x: shape.spots[$0.value]!.midX, y: shape.spots[$0.value]!.midY)) } + [(.pointer, pointer)]
        return Stage.labels(dots.map { (kind: $0.0, dot: Optional($0.1)) }, bodyMiddle: shape.body.midX)
    }

    @Test func theNamesStandWhereTheDrawingHasThem() {
        let rows = labels(Art.mx, [.wheel: "middle", .behindWheel: "smartshift", .thumbWheel: "thumbwheel", .forward: "forward", .back: "back", .thumbButton: "gesture"],
                          pointer: CGPoint(x: 178, y: 268))
        let y = Dictionary(uniqueKeysWithValues: rows.map { ($0.kind, $0.y) })
        let drawn: [MousePart.Kind: CGFloat] = [.thumbWheel: 184, .forward: 284, .back: 384, .thumbButton: 484, .wheel: 142, .behindWheel: 264, .pointer: 429]
        for (kind, at) in drawn { #expect(abs(y[kind]! - at) < 26, "\(kind) at \(y[kind]!)") }
        #expect(Set(rows.filter(\.isLeft).map(\.kind)) == [.thumbWheel, .forward, .back, .thumbButton])
    }

    /// On every shape: no two names over each other, none outside its place, and never over the ring's.
    @Test func namesNeverTouch() {
        let kinds: [String: MousePart.Kind] = ["middle": .wheel, "smartshift": .behindWheel, "dpi": .behindWheel, "thumbwheel": .thumbWheel, "forward": .forward,
                                              "back": .back, "gesture": .thumbButton, "forward2": .rightForward, "back2": .rightBack, "ball": .pointer]
        for shape in Art.all {
            var dots = shape.spots.map { (kind: kinds[$0.key]!, dot: Optional(CGPoint(x: $0.value.midX, y: $0.value.midY))) }
            if !dots.contains(where: { $0.kind == .pointer }) { dots.append((.pointer, CGPoint(x: 170, y: 268))) }
            let rows = Stage.labels(dots, bodyMiddle: shape.body.midX)
            #expect(rows.count == dots.count)
            for left in [true, false] {
                let ys = rows.filter { $0.isLeft == left }.map(\.y).sorted()
                for (a, b) in zip(ys, ys.dropFirst()) { #expect(b - a >= 76) }
                #expect(ys.allSatisfy { $0 >= 130 && $0 <= (left ? 560 : 466) })
            }
            // Top to bottom as on the mouse, so no two lines cross.
            for side in [true, false] {
                let onSide = rows.filter { $0.isLeft == side }.sorted { $0.y < $1.y }
                let dotY = onSide.map { row in dots.first { $0.kind == row.kind }!.dot!.y }
                #expect(dotY == dotY.sorted())
            }
        }
    }

    @Test func namesStandOnTheSideOfTheirButton() {
        let rows = Stage.labels([(.wheel, CGPoint(x: 80, y: 90)), (.rightBack, CGPoint(x: 226, y: 195)), (.pointer, CGPoint(x: 77, y: 160)), (.otherButtons, nil)], bodyMiddle: 152)
        // The wheel is always on the right, a trackball's ball isn't.
        #expect(rows.first { $0.kind == .wheel }?.isLeft == false)
        #expect(rows.first { $0.kind == .rightBack }?.isLeft == false)
        #expect(rows.first { $0.kind == .pointer }?.isLeft == true)
        #expect(rows.first { $0.kind == .otherButtons }?.isLeft == true)
    }

    @Test func smallPicturesShareAView() {
        func view(_ shape: Art.Shape, _ id: String) -> CutOut {
            Stage.cutOut(for: [id], in: shape.spots.map { .init(id: $0.key, rect: $0.value, isWheel: $0.key == "middle", isPad: $0.key == "gesture" || $0.key == "thumbwheel") })
        }
        #expect(view(Art.mx, "forward") == view(Art.mx, "back"))
        #expect(view(Art.mx, "middle") == view(Art.mx, "smartshift"))
        #expect(view(Art.gaming, "middle") == view(Art.gaming, "dpi"))
        #expect(view(Art.mx, "thumbwheel").parts == ["thumbwheel"])
        #expect(view(Art.mx, "thumbwheel").side == 62)
        #expect(abs(view(Art.mx, "gesture").side - 105.3) < 0.1)
        #expect(view(Art.mx, "middle").center == CGPoint(x: 153.5, y: 110))
        let mouse = Stage.wholeCutOut(body: Art.mx.body)
        #expect(mouse.side == 285 * 1.06)
    }
}

@Suite struct LastFlickTests {
    /// Eight clicks, then a glide that halves every 0.1 s.
    private func flick(glide: Bool = true, from start: Double = 10) -> LastFlick {
        var f = LastFlick()
        for i in 0..<20 { f.add(at: start + Double(i) * 0.016, points: 20 + Double(i), gliding: false) }
        if glide { for i in 0..<40 { f.add(at: start + 0.32 + Double(i) * 0.016, points: 40 * pow(0.5, Double(i) * 0.16), gliding: true) } }
        return f
    }

    @Test func turningThenGliding() throws {
        let curve = try #require(flick().curve(points: 100))
        #expect(curve.heights.count == 100)
        #expect(curve.heights.allSatisfy { $0 >= 0 && $0 <= 1 })
        #expect(abs((curve.heights.max() ?? 0) - 1) < 0.001)
        let split = try #require(curve.split)
        #expect(split > 0.2 && split < 0.45)
        #expect(curve.heights.last! < 0.1)
        // The top is where the wheel was let go.
        let top = Double(curve.heights.firstIndex(of: curve.heights.max()!)!) / 100
        #expect(abs(top - split) < 0.12)
    }

    @Test func withoutAGlideThereIsNoCurve() {
        #expect(LastFlick().curve(points: 50) == nil)
        #expect(flick(glide: false).curve(points: 50) == nil)
    }

    @Test func aNewTurnStartsANewFlick() throws {
        var f = flick()
        let first = f.curve(points: 50)
        // A pause, then slow clicks that don't glide: the last flick stays.
        f.add(at: 15, points: 10, gliding: false)
        #expect(f.curve(points: 50) == first)
        for i in 1..<9 { f.add(at: 15 + Double(i) * 0.016, points: 200, gliding: false) }
        for i in 0..<9 { f.add(at: 15.15 + Double(i) * 0.016, points: 100, gliding: true) }
        #expect(f.curve(points: 50) != first)
    }

    /// Turning for a minute first would squeeze the glide into the last pixels.
    @Test func longTurningIsCutShort() throws {
        var f = LastFlick()
        for i in 0..<1000 { f.add(at: Double(i) * 0.016, points: 20, gliding: false) }
        for i in 0..<60 { f.add(at: 16 + Double(i) * 0.016, points: 20 * pow(0.9, Double(i)), gliding: true) }
        #expect(try #require(f.curve(points: 100)?.split) <= 0.4)
    }

    @Test func sidewaysAndUpCountTheSame() {
        var up = LastFlick(), down = LastFlick()
        for i in 0..<30 {
            up.add(at: Double(i) * 0.016, points: 30, gliding: i > 10)
            down.add(at: Double(i) * 0.016, points: -30, gliding: i > 10)
        }
        #expect(up.curve(points: 40) == down.curve(points: 40))
    }
}

/// The line from a name to its part has another colour on the mouse than beside it.
struct LineOnTheMouseTests {
    private let mouse = CGRect(x: 100, y: 0, width: 100, height: 100)

    @Test func theLineIsCutWhereTheMouseBegins() throws {
        let cut = Stage.cut([CGPoint(x: 0, y: 50), CGPoint(x: 40, y: 50), CGPoint(x: 150, y: 50)]) { mouse.contains($0) }
        #expect(cut.outside.count == 3 && cut.inside.count == 2)
        #expect(abs(try #require(cut.outside.last).x - 100) < 0.1)
        #expect(cut.outside.last == cut.inside.first)
        #expect(cut.inside.last == CGPoint(x: 150, y: 50))
    }

    @Test func aBendOnTheMouseStaysInTheLine() {
        let cut = Stage.cut([CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 50), CGPoint(x: 150, y: 90)]) { mouse.contains($0) }
        #expect(cut.inside.count == 3)
        #expect(cut.inside[1] == CGPoint(x: 150, y: 50))
    }

    @Test func aLineThatNeverMeetsTheMouseIsAllOutside() {
        let points = [CGPoint(x: 0, y: 200), CGPoint(x: 150, y: 200)]
        let cut = Stage.cut(points) { mouse.contains($0) }
        #expect(cut.outside == points && cut.inside.isEmpty)
    }

    @Test func aLineThatStartsOnTheMouseIsAllInside() {
        let points = [CGPoint(x: 120, y: 20), CGPoint(x: 150, y: 50)]
        let cut = Stage.cut(points) { mouse.contains($0) }
        #expect(cut.inside == points && cut.outside.isEmpty)
    }
}
