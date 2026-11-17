import Foundation
import Testing
@testable import ActionEngine
import GlideModel

@Suite struct RingGeometryTests {
    @Test func slotsGoClockwiseFromTheTop() {
        #expect(RingGeometry.slot(dx: 0, dy: 100, count: 8) == 0)       // up
        #expect(RingGeometry.slot(dx: 100, dy: 0, count: 8) == 2)       // right
        #expect(RingGeometry.slot(dx: 0, dy: -100, count: 8) == 4)      // down
        #expect(RingGeometry.slot(dx: -100, dy: 0, count: 8) == 6)      // left
        #expect(RingGeometry.slot(dx: 70, dy: 70, count: 8) == 1)       // up-right
        #expect(RingGeometry.slot(dx: -10, dy: 100, count: 4) == 0)     // just left of top still top
        #expect(RingGeometry.slot(dx: -100, dy: 1, count: 4) == 3)
    }

    @Test func centreIsTheDeadZone() {
        #expect(RingGeometry.slot(dx: 10, dy: 10, count: 6) == nil)
        #expect(RingGeometry.slot(dx: 0, dy: 31, count: 6) == 0)
    }

    @Test func offsetsAndSlotsAgree() {
        for count in 4...8 {
            for i in 0..<count {
                let o = RingGeometry.offset(slot: i, count: count, radius: 108)
                #expect(RingGeometry.slot(dx: o.dx, dy: o.dy, count: count) == i)
            }
        }
    }

    @Test func ringStaysOnScreen() {
        let c = RingGeometry.clampedCenter(x: 5, y: 2000, radius: 100, minX: 0, minY: 0, maxX: 1500, maxY: 1000)
        #expect(c.x == 124 && c.y == 876)
        let free = RingGeometry.clampedCenter(x: 700, y: 500, radius: 100, minX: 0, minY: 0, maxX: 1500, maxY: 1000)
        #expect(free.x == 700 && free.y == 500)
    }

    @Test func releasingAFiredHoldIsReported() {
        var r = ButtonRecognizer()
        var t = ButtonTriggers()
        t.hold = 1
        _ = r.down(button: 5, triggers: t, chordAction: 0, at: 0)
        #expect(r.deadline(at: 1).first == .fire(1))
        #expect(r.up(button: 5, at: 1.2).first == .holdEnd)
        // A quick click on the same button doesn't report a hold release.
        _ = r.down(button: 5, triggers: t, chordAction: 0, at: 2)
        #expect(r.up(button: 5, at: 2.1).first != .holdEnd)
    }

    @Test func fanOpensOutwardWithItsMiddleStraightOn() {
        let up = RingGeometry.Fan(count: 5, direction: 0)
        // Straight on (up) is the middle bubble; the ends lean left and right.
        #expect(up.item(dx: 0, dy: 120) == 2)
        #expect(up.offset(of: 2).dx.magnitude < 0.001)
        #expect(up.offset(of: 0).dx < 0 && up.offset(of: 4).dx > 0)
        // Never wider than 150°, so it clears the ring's neighbouring bubbles.
        #expect(up.spread <= RingGeometry.Fan.maxSpread + 1e-9)
        #expect(RingGeometry.Fan(count: 8, direction: 0).spread <= RingGeometry.Fan.maxSpread + 1e-9)
    }

    @Test func fanBubblesKeepTheirSpacing() {
        for count in 2...8 {
            let fan = RingGeometry.Fan(count: count, direction: 1)
            let a = fan.offset(of: 0), b = fan.offset(of: 1)
            // Neighbours sit at least a bubble and a bit apart (chord a little under the arc spacing).
            #expect(hypot(a.dx - b.dx, a.dy - b.dy) > 50)
            #expect(fan.radius >= RingGeometry.Fan.minRadius)
        }
    }

    @Test func fanIgnoresThePointerNearItsBubbleOrBehindIt() {
        let right = RingGeometry.Fan(count: 3, direction: .pi / 2)
        #expect(right.item(dx: 10, dy: 0) == nil)       // still on the bubble itself
        #expect(right.item(dx: -100, dy: 0) == nil)     // back toward the middle of the ring
        #expect(right.item(dx: 100, dy: 0) == 1)
        let first = right.offset(of: 0)
        #expect(right.item(dx: first.dx, dy: first.dy) == 0)
        let lone = RingGeometry.Fan(count: 1, direction: 0)
        #expect(lone.item(dx: 5, dy: 90) == 0)
        #expect(lone.item(dx: 90, dy: 0) == nil)
    }

    @Test func angleDifferenceWraps() {
        #expect(abs(angleBetween(0.1, 2 * .pi - 0.1) - 0.2) < 1e-9)
        #expect(abs(angleBetween(-.pi + 0.1, .pi - 0.1) - 0.2) < 1e-9)
    }
}
