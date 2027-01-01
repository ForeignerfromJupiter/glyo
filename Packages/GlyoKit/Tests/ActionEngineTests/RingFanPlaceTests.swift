import Foundation
import Testing
@testable import ActionEngine
import GlyoModel

/// A fan near a screen edge: over every ring size, number of bubbles, bubble it opens from, 1 to 8 items, the middle of
/// the screen, its four edges and its four corners.
@Suite struct RingFanPlaceTests {
    struct Case: CustomStringConvertible {
        var radius: Double, slots: Int, slot: Int, items: Int, room: RingGeometry.Room, spot: String
        var description: String { "ring \(Int(radius)), bubble \(slot) of \(slots), \(items) items, \(spot)" }
    }

    /// A small laptop screen without its menu bar and Dock.
    static let screen = (w: 1280.0, h: 690.0)

    static let all: [Case] = ActionRingConfig.Size.allCases.flatMap { size in
        [("middle", 0.5, 0.5), ("left", 0, 0.5), ("right", 1, 0.5), ("top", 0.5, 1), ("bottom", 0.5, 0),
         ("top left", 0, 1), ("top right", 1, 1), ("bottom left", 0, 0), ("bottom right", 1, 0)].flatMap { name, x, y in
            // As the controller opens it: the ring's own bubbles are on screen.
            let c = RingGeometry.clampedCenter(x: x * screen.w, y: y * screen.h, radius: size.radius + 33.6, margin: 20, minX: 0, minY: 0, maxX: screen.w, maxY: screen.h)
            let room = RingGeometry.Room(minX: -c.x, minY: -c.y, maxX: screen.w - c.x, maxY: screen.h - c.y)
            return (4...8).flatMap { slots in (0..<slots).flatMap { slot in (1...8).map {
                Case(radius: size.radius, slots: slots, slot: slot, items: $0, room: room, spot: name)
            } } }
        }
    }

    private func placed(_ c: Case, width: Double = 120) -> RingGeometry.PlacedFan {
        RingGeometry.place(items: c.items, slot: c.slot, slots: c.slots, radius: c.radius, room: c.room, names: Array(repeating: width, count: c.items))
    }
    private func failures(_ name: String, _ bad: (Case) -> Bool) {
        let found = Self.all.filter(bad)
        #expect(found.isEmpty, "\(name): \(found.count) of \(Self.all.count), like \(found.first?.description ?? "")")
    }

    @Test func aFanBubbleNeverCoversARingBubble() {
        // The one you're on has grown.
        let apart = RingGeometry.bubble / 2 + RingGeometry.fanBubble / 2 * RingGeometry.grown
        failures("covered") { c in
            let fan = placed(c)
            return fan.bubbles.contains { b in
                (0..<c.slots).contains {
                    let o = RingGeometry.offset(slot: $0, count: c.slots, radius: c.radius)
                    return hypot(b.dx - o.dx, b.dy - o.dy) < apart
                }
            }
        }
    }

    @Test func everythingIsOnScreenAfterTheRingMovedIn() {
        failures("off screen") { c in
            let fan = placed(c), room = c.room.moved(by: fan.shift)
            let ring = (0..<c.slots).map { RingGeometry.offset(slot: $0, count: c.slots, radius: c.radius) }
            return !fan.bubbles.allSatisfy { room.holds($0, half: RingGeometry.fanBubble / 2 * RingGeometry.grown) } || !ring.allSatisfy { room.holds($0, half: 33) }
        }
    }

    /// It moves only when it has to, and not by more than the fan sticks out.
    @Test func theRingOnlyMovesNearAnEdge() {
        failures("moved for nothing") { $0.spot == "middle" && placed($0).shift != .zero }
        failures("moved far") { c in
            let s = placed(c).shift
            return hypot(s.dx, s.dy) > hypot(c.radius + RingGeometry.Fan.maxRadius, c.radius + RingGeometry.Fan.maxRadius)
        }
        // A lone tab beside an edge just opens to the side.
        let side = Self.all.first { $0.radius == 108 && $0.slots == 8 && $0.slot == 2 && $0.items == 1 && $0.spot == "right" }!
        #expect(placed(side).shift == .zero)
    }

    /// From the bubble it opens from, straight to any of its bubbles: the fan stays, and that bubble is chosen.
    @Test func thePointerReachesEveryFanBubble() {
        failures("folds on the way") { c in
            let fan = placed(c), from = RingGeometry.offset(slot: c.slot, count: c.slots, radius: c.radius)
            return fan.bubbles.indices.contains { j in
                let to = fan.bubbles[j]
                var last = RingGeometry.Aim.slot(c.slot)
                for step in 0...60 {
                    let t = Double(step) / 60
                    last = RingGeometry.aim(dx: from.dx + (to.dx - from.dx) * t, dy: from.dy + (to.dy - from.dy) * t, count: c.slots, radius: c.radius, fan: fan.fan, parent: c.slot)
                    switch last {
                    case .slot(c.slot), .fan: continue
                    default: return true
                    }
                }
                return last != .fan(j)
            }
        }
        // And along the fan from one to the next.
        failures("folds between two") { c in
            let fan = placed(c)
            return zip(fan.bubbles, fan.bubbles.dropFirst()).contains { a, b in
                (0...20).contains { step in
                    let t = Double(step) / 20
                    if case .fan = RingGeometry.aim(dx: a.dx + (b.dx - a.dx) * t, dy: a.dy + (b.dy - a.dy) * t, count: c.slots, radius: c.radius, fan: fan.fan, parent: c.slot) { return false }
                    return true
                }
            }
        }
    }

    @Test func movingAwayFoldsIt() {
        let fan = RingGeometry.Fan(count: 3, direction: 0)
        func aim(_ x: Double, _ y: Double) -> RingGeometry.Aim { RingGeometry.aim(dx: x, dy: y, count: 8, radius: 108, fan: fan, parent: 0) }
        #expect(aim(0, 108) == .slot(0))
        #expect(aim(0, 40) == .folds(0))
        #expect(aim(108, 0) == .folds(2))
        #expect(aim(0, 0) == .folds(nil))
    }

    /// A name is readable: all of it on screen, by its own bubble and by no other, and it covers none.
    @Test(arguments: [40.0, 120, RingGeometry.nameWidth]) func namesAreReadable(_ width: Double) {
        func gap(_ b: RingGeometry.Offset, _ n: RingGeometry.Offset) -> Double {
            hypot(max(abs(b.dx - n.dx) - width / 2, 0), max(abs(b.dy - n.dy) - RingGeometry.nameHeight / 2, 0))
        }
        let all = Self.all.map { ($0, placed($0, width: width)) }
        func failures(_ name: String, _ bad: (Case, RingGeometry.PlacedFan, [RingGeometry.Offset]) -> Bool) {
            let found = all.filter { c, fan in fan.names.map { bad(c, fan, $0) } ?? false }
            #expect(found.isEmpty, "\(name): \(found.count) of \(all.count), like \(found.first?.0.description ?? "")")
        }
        failures("cut off") { c, fan, names in
            let room = c.room.moved(by: fan.shift)
            return names.contains { !(room.minX <= $0.dx - width / 2 && $0.dx + width / 2 <= room.maxX && room.minY <= $0.dy - 10 && $0.dy + 10 <= room.maxY) }
        }
        failures("outside the panel") { c, _, names in
            let half = RingGeometry.reach(radius: c.radius)
            return names.contains { abs($0.dx) + width / 2 > half.dx || abs($0.dy) + 10 > half.dy }
        }
        failures("on its own bubble") { _, fan, names in
            zip(fan.bubbles, names).contains { gap($0, $1) < RingGeometry.fanBubble / 2 * RingGeometry.grown }
        }
        // Near enough to belong to it, and nearer to it than to any other.
        failures("far away") { _, fan, names in
            zip(fan.bubbles, names).contains { gap($0, $1) > 70 }
        }
        failures("by another") { _, fan, names in
            names.indices.contains { j in fan.bubbles.indices.contains { $0 != j && gap(fan.bubbles[$0], names[j]) < gap(fan.bubbles[j], names[j]) } }
        }
        failures("on another") { _, fan, names in
            names.indices.contains { j in fan.bubbles.indices.contains { $0 != j && gap(fan.bubbles[$0], names[j]) < RingGeometry.fanBubble / 2 } }
        }
        failures("on the ring") { c, _, names in
            (0..<c.slots).contains { i in
                let o = RingGeometry.offset(slot: i, count: c.slots, radius: c.radius)
                return names.contains { gap(.init(dx: o.dx, dy: o.dy), $0) < RingGeometry.bubble / 2 }
            }
        }
        // Where that can't be done the names go in the middle of the ring. Only ever near an edge.
        let inTheMiddle = all.filter { $0.1.names == nil }
        #expect(inTheMiddle.allSatisfy { $0.0.spot != "middle" })
        print("width \(width): \(inTheMiddle.count) of \(all.count) fans say their names in the middle")
    }
}
