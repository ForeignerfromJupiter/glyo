import Foundation
import Testing
@testable import ActionEngine
import GlyoModel

/// The name of the bubble you're on stands in the middle of the ring: over every size, number of bubbles and picked one.
@Suite struct RingMiddleTests {
    /// The three on the screen, and the three in the window's picture of the ring.
    static let radii = ActionRingConfig.Size.allCases.map(\.radius) + [90, 104, 114]

    @Test(arguments: radii) func theNameNeverTouchesABubble(_ radius: Double) {
        // One line, two lines, and two of bigger text with the hint of a group.
        for height in [16.0, 32, 48, 64] {
            let w = RingGeometry.middleWidth(radius: radius, height: height) / 2, h = height / 2
            #expect(w > 20)
            for count in 4...8 {
                for picked in 0..<count {
                    for i in 0..<count {
                        let o = RingGeometry.offset(slot: i, count: count, radius: radius)
                        let gap = hypot(max(abs(o.dx) - w, 0), max(abs(o.dy) - h, 0))
                        #expect(gap >= RingGeometry.bubble / 2 * (i == picked ? RingGeometry.grown : 1) + 3, "\(height) high, \(i) of \(count)")
                    }
                }
            }
        }
    }

    @Test func thereIsRoomForWords() {
        // "Mission Control" is 97 points wide: one line on a medium ring, two on a small one.
        #expect(RingGeometry.middleWidth(radius: 108, height: 32) > 130)
        #expect(RingGeometry.middleWidth(radius: 84, height: 32) > 80)
        #expect(RingGeometry.middleWidth(radius: 84, height: 300) == 0)
    }

    @Test func wordsGoOnAsFewLinesAsTheyFit() {
        #expect(RingGeometry.lines([40, 50], space: 4, room: 100) == 1)
        #expect(RingGeometry.lines([40, 50], space: 4, room: 93) == 2)
        #expect(RingGeometry.lines([40, 50, 60, 30], space: 4, room: 94) == 2)
        #expect(RingGeometry.lines([40, 50, 60, 31], space: 4, room: 94) == 3)
        // A word is never cut in two to make it fit.
        #expect(RingGeometry.lines([40, 120], space: 4, room: 94) == nil)
        #expect(RingGeometry.lines([], space: 4, room: 94) == 1)
    }

    /// Small enough that a grown bubble stays clear of the ones beside it.
    @Test func aPickedBubbleGrowsALittle() {
        #expect(RingGeometry.grown == 1.16)
        let apart = 2 * 84 * sin(Double.pi / 8)
        #expect(apart > RingGeometry.bubble / 2 * (1 + RingGeometry.grown))
    }
}
