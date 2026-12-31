import Foundation
import Testing
@testable import WindowLogic

/// Scroll events come once per picture of the display, which never lines up with the points of the drawing.
struct LastFlickSmoothTests {
    @Test(arguments: [1.0 / 60, 1.0 / 120, 0.016])
    func aGlideThatOnlySlowsDownIsDrawnThatWay(frame: Double) throws {
        var flick = LastFlick()
        for i in 0..<18 { flick.add(at: 1 + Double(i) * frame, points: 90 * frame * 60, gliding: false) }
        for i in 0..<90 { flick.add(at: 1 + Double(18 + i) * frame, points: 90 * frame * 60 * exp(-Double(i) * frame / 0.24), gliding: true) }
        let curve = try #require(flick.curve(points: 120)), split = try #require(curve.split)
        let glide = Array(curve.heights.dropFirst(Int(split * 119) + 3))
        for (a, b) in zip(glide, glide.dropFirst()) { #expect(b <= a + 0.002) }
    }

    @Test func turningAtOneSpeedIsAFlatLine() throws {
        var flick = LastFlick()
        for i in 0..<20 { flick.add(at: 1 + Double(i) * 0.016, points: 50, gliding: false) }
        for i in 0..<30 { flick.add(at: 1.32 + Double(i) * 0.016, points: 50, gliding: true) }
        let curve = try #require(flick.curve(points: 120))
        #expect(curve.heights.allSatisfy { $0 > 0.97 })
    }
}
