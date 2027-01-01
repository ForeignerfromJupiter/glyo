import CoreGraphics
import GlyoModel
import Testing
@testable import PointerEffects

@Suite("The light around the pointer")
struct PointerMotionTests {
    static let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    static let all: Set<PointerEffect> = [.thread, .clicks, .scroll, .glow, .lines]

    /// A hand with a clock: 120 frames a second.
    struct Hand {
        var motion: PointerMotion
        var time = 100.0
        var at = CGPoint(x: 700, y: 500)
        var scene = PointerScene()
        init(_ effects: Set<PointerEffect>, calm: Bool = false) { motion = PointerMotion(effects: effects, isCalm: calm) }

        mutating func frame() {
            time += 1 / 120
            scene = motion.frame(tip: at, time: time, screen: PointerMotionTests.screen)
        }
        mutating func move(_ dx: Double, _ dy: Double, frames: Int) {
            for _ in 0..<frames { at.x += dx; at.y += dy; frame() }
        }
        /// Frames until it rests.
        mutating func rest(limit: Int = 400) -> Int {
            for n in 1...limit { frame(); if !scene.isMoving { return n } }
            return limit
        }
    }

    @Test("It rests as soon as everything has settled, whatever is on", arguments: [Set<PointerEffect>([.thread]), [.clicks], [.scroll], [.glow], [.lines], [.spotlight], all])
    func rests(_ effects: Set<PointerEffect>) {
        var hand = Hand(effects)
        hand.move(9, 4, frames: 40)
        hand.motion.pressed(at: hand.at, time: hand.time)
        hand.move(5, 0, frames: 20)
        _ = hand.motion.released(at: hand.at, time: hand.time, isSecondary: false)
        hand.motion.wheel(steps: 2, sideways: false, time: hand.time)
        #expect(hand.rest() < 110)
        #expect(hand.scene.thread == nil && hand.scene.mark == nil && hand.scene.wheel == nil)
        #expect(hand.scene.glows == effects.contains(.glow))
        #expect((hand.scene.lines == 1) == effects.contains(.lines))
        #expect((hand.scene.spotlight != nil) == effects.contains(.spotlight))
    }

    @Test("A mark under a held button stays without drawing another frame")
    func held() {
        var hand = Hand([.clicks])
        hand.frame()
        hand.motion.pressed(at: hand.at, time: hand.time)
        #expect(hand.rest() < 14)
        #expect(hand.scene.mark == .init(from: hand.at, radius: 15, opacity: 1))
        let from = hand.at
        hand.move(4, 0, frames: 10)
        #expect(hand.scene.mark?.from == from)
    }

    @Test("The thread is thin and short when slow, 8 wide when fast, and not there at all for a tiny move")
    func thread() throws {
        var hand = Hand([.thread])
        hand.frame()
        hand.move(0.1, 0, frames: 30)
        #expect(hand.scene.thread == nil)
        hand.move(14, 0, frames: 40)
        let thread = try #require(hand.scene.thread)
        #expect(thread.width == 8 && thread.opacity == 1 && thread.points.count == 26)
        #expect(thread.points[0] == hand.at)
        #expect(thread.points.last!.x < hand.at.x - 90)
    }

    @Test("While a button is down with Clicks on, the thread runs into the mark")
    func neverTwoLines() {
        var hand = Hand([.thread, .clicks])
        hand.move(8, 0, frames: 30)
        hand.motion.pressed(at: hand.at, time: hand.time)
        hand.move(8, 0, frames: 40)
        #expect(hand.scene.thread == nil && hand.scene.mark != nil)
    }

    @Test("Put somewhere else, by the ring or on another display: nothing reaches back", arguments: [false, true])
    func jump(wasMoving: Bool) {
        var hand = Hand([.thread, .clicks])
        hand.move(6, 0, frames: 30)
        if !wasMoving { _ = hand.rest() }
        hand.at = CGPoint(x: 2400, y: 200)
        hand.frame()
        #expect(hand.scene.thread == nil)
        hand.move(6, 0, frames: 10)
        for p in hand.scene.thread?.points ?? [] { #expect(p.x >= 2400) }
    }

    @Test("A small jump while it rests counts too, and so does one Glyo makes itself")
    func smallJump() {
        var hand = Hand([.thread])
        hand.move(3, 0, frames: 20)
        _ = hand.rest()
        hand.at.x += 120
        hand.frame()
        #expect(hand.scene.thread == nil)
        hand.move(6, 0, frames: 10)
        hand.at.x -= 60
        hand.motion.jumped()
        hand.frame()
        #expect(hand.scene.thread == nil)
    }

    @Test("A fast flick isn't taken for a jump")
    func flick() {
        var hand = Hand([.thread])
        hand.move(20, 0, frames: 4)
        hand.move(110, 0, frames: 6)
        #expect(hand.scene.thread != nil)
    }

    @Test("A wave when let go; a second one for a double click or the right button")
    func waves() {
        var motion = PointerMotion(effects: [.clicks])
        func click(_ t: Double, _ secondary: Bool = false) -> [Double] {
            motion.pressed(at: .zero, time: t)
            return motion.released(at: .zero, time: t + 0.05, isSecondary: secondary).map(\.delay)
        }
        #expect(click(1) == [0])
        #expect(click(1.2) == [0, 0.1])
        #expect(click(3) == [0])
        #expect(click(5, true) == [0, 0.1])
        #expect(motion.released(at: .zero, time: 6, isSecondary: false).isEmpty)
        #expect(PointerWave.radius(0) == 15 && PointerWave.radius(1) == 46 && PointerWave.opacity(1) == 0)
    }

    @Test("The wheel turns with the steps, goes away by itself, and keeps off the left edge")
    func wheel() throws {
        var hand = Hand([.scroll])
        hand.frame()
        #expect(hand.scene.isEmpty && !hand.scene.isMoving)
        hand.motion.wheel(steps: 1, sideways: false, time: hand.time)
        for _ in 0..<24 { hand.frame() }
        let wheel = try #require(hand.scene.wheel)
        #expect(wheel.opacity == 1 && !wheel.isSideways)
        #expect(abs(wheel.turn - 1) < 0.05)
        #expect(wheel.middle == CGPoint(x: hand.at.x - 24, y: hand.at.y + 9))
        #expect(hand.rest() < 80 && hand.scene.wheel == nil)
        hand.at.x = 30
        hand.motion.wheel(steps: -1, sideways: false, time: hand.time)
        hand.frame()
        #expect(try #require(hand.scene.wheel).middle.x > 30)
        _ = hand.rest()
        hand.motion.wheel(steps: 1, sideways: true, time: hand.time)
        hand.frame()
        #expect(try #require(hand.scene.wheel).middle.y == hand.at.y - 22)
    }

    @Test("The lines go while the pointer is fast, and come back though no more moves arrive")
    func lines() {
        var hand = Hand([.lines])
        hand.move(1, 0, frames: 30)
        #expect(hand.scene.lines == 1)
        hand.move(20, 0, frames: 30)
        #expect(hand.scene.lines == nil && hand.scene.isMoving)
        #expect(hand.rest() < 60)
        #expect(hand.scene.lines == 1)
    }

    @Test("The spotlight closes in from the edges, follows a press, and opens again when it's turned off")
    func spotlight() throws {
        var hand = Hand([.spotlight])
        hand.frame()
        #expect(try #require(hand.scene.spotlight).radius > 600)
        _ = hand.rest()
        #expect(hand.scene.spotlight == .init(radius: 160, opacity: 1))
        hand.motion.pressed(at: hand.at, time: hand.time)
        _ = hand.rest()
        #expect(abs(try #require(hand.scene.spotlight).radius - 152) < 0.1)
        hand.motion.effects = []
        #expect(hand.rest() < 40 && hand.scene.isEmpty)
    }

    @Test("Reduce Motion: no thread, one still mark, a wheel that jumps, a spotlight that only fades")
    func calm() throws {
        var hand = Hand(Self.all.union([.spotlight]), calm: true)
        hand.move(12, 0, frames: 20)
        #expect(hand.scene.thread == nil)
        #expect(hand.scene.spotlight?.radius == 160)
        hand.motion.pressed(at: hand.at, time: hand.time)
        hand.frame()
        #expect(hand.scene.mark?.radius == 15)
        #expect(hand.motion.released(at: hand.at, time: hand.time, isSecondary: true).count == 1)
        hand.motion.wheel(steps: 2, sideways: false, time: hand.time)
        hand.frame()
        #expect(hand.scene.wheel?.turn == 2)
    }

    @Test("The first drag after a long way nobody listened to has its line from where it was pressed")
    func firstDrag() throws {
        var hand = Hand([.clicks, .scroll])
        hand.frame()
        hand.at = CGPoint(x: 90, y: 90)
        hand.motion.pressed(at: hand.at, time: hand.time)
        hand.move(4, 0, frames: 30)
        let mark = try #require(hand.scene.mark)
        #expect(mark.from == CGPoint(x: 90, y: 90))
    }

    @Test("Pressed right after the pointer was put somewhere else: the thread doesn't reach back")
    func pressAfterJump() {
        var hand = Hand([.thread, .clicks])
        _ = hand.rest()
        hand.at = CGPoint(x: 90, y: 90)
        hand.motion.pressed(at: hand.at, time: hand.time)
        hand.frame()
        #expect(hand.scene.thread == nil)
    }

    @Test("A release that a menu or a dragged window kept: the mark goes by itself, without a wave")
    func lostRelease() {
        var hand = Hand([.clicks])
        hand.motion.pressed(at: hand.at, time: hand.time)
        for _ in 0..<20 { hand.motion.check(isPressed: true, time: hand.time); hand.frame() }
        #expect(hand.scene.mark?.opacity == 1 && !hand.scene.isMoving)
        var frames = 0
        repeat {
            hand.motion.check(isPressed: false, time: hand.time)
            hand.frame()
            frames += 1
        } while hand.scene.isMoving && frames < 200
        #expect(hand.scene.mark == nil && frames < 40, "\(frames)")
        let waves = hand.motion.released(at: hand.at, time: hand.time, isSecondary: false)
        #expect(waves.isEmpty)
    }

    @Test("A release that's only on its way still sends its wave")
    func lateRelease() {
        var hand = Hand([.clicks])
        hand.motion.pressed(at: hand.at, time: hand.time)
        hand.frame()
        for _ in 0..<3 { hand.motion.check(isPressed: false, time: hand.time); hand.frame() }
        let waves = hand.motion.released(at: hand.at, time: hand.time, isSecondary: false)
        #expect(waves.count == 1)
    }

    @Test("With only Clicks or Scroll, a moving pointer needs no frames until there's something to see")
    func restsWhileNothingFollows() {
        for fx: Set<PointerEffect> in [[.clicks], [.scroll], [.clicks, .scroll]] {
            let listens = PointerMotion(effects: fx).wantsMoves
            #expect(!listens, "\(fx)")
        }
        #expect(!PointerMotion(effects: [.thread], isCalm: true).wantsMoves)
        for e in [PointerEffect.thread, .glow, .spotlight, .lines] { #expect(PointerMotion(effects: [e]).wantsMoves, "\(e)") }
        var held = PointerMotion(effects: [.clicks])
        held.pressed(at: .zero, time: 1)
        #expect(held.wantsMoves)
        // Pressed after a long way without a frame: the line still starts where it was pressed.
        var motion = PointerMotion(effects: [.clicks])
        _ = motion.frame(tip: .zero, time: 1, screen: Self.screen)
        motion.pressed(at: CGPoint(x: 900, y: 500), time: 2)
        #expect(motion.wantsMoves)
        let mark = motion.frame(tip: CGPoint(x: 905, y: 500), time: 2.01, screen: Self.screen).mark
        #expect(mark?.from == CGPoint(x: 900, y: 500))
    }

    @Test("A display that the light doesn't reach has the same frame again and again, so nothing is drawn there", arguments: [all, [.spotlight], all.union([.spotlight])])
    func otherDisplay(_ effects: Set<PointerEffect>) {
        let other = CGRect(x: 1512, y: -449, width: 2544, height: 1431)
        var hand = Hand(effects)
        hand.move(0, 0, frames: 80)
        hand.motion.pressed(at: hand.at, time: hand.time)
        hand.motion.wheel(steps: 1, sideways: false, time: hand.time)
        hand.move(4, 2, frames: 20)
        let first = hand.scene.on(other), here = hand.scene.on(Self.screen)
        hand.move(4, 2, frames: 1)
        #expect(hand.scene.on(other) == first)
        #expect(first.isEmpty != effects.contains(.spotlight) && first.spotlight?.radius ?? 0 == 0)
        #expect(hand.scene.on(Self.screen) != here)
    }

    @Test("At the edge between two displays the light is on both")
    func edge() {
        let other = CGRect(x: 1512, y: -449, width: 2544, height: 1431)
        var hand = Hand(Self.all.union([.spotlight]))
        hand.at = CGPoint(x: 1300, y: 300)
        hand.move(0, 0, frames: 80)
        hand.move(8, 0, frames: 25)
        let here = hand.scene.on(Self.screen), there = hand.scene.on(other)
        #expect(here.glows && there.glows && here.thread != nil && there.thread != nil && there.spotlight?.radius == here.spotlight?.radius)
        #expect(here.lines == nil || there.lines == nil)
    }

    @Test("Dark around a hole: no gap and no overlap, also when the hole is on another display")
    func around() {
        let screen = Self.screen
        for hole in [CGRect(x: 500, y: 300, width: 380, height: 380), CGRect(x: -100, y: -50, width: 380, height: 380), CGRect(x: 1400, y: 900, width: 380, height: 380)] {
            let pieces = screen.around(hole)
            let area = pieces.reduce(0) { $0 + $1.width * $1.height }, inside = hole.intersection(screen)
            #expect(abs(area - (screen.width * screen.height - inside.width * inside.height)) < 0.01)
            for p in pieces { #expect(p.intersection(hole).isEmpty) }
        }
        #expect(screen.around(CGRect(x: 2000, y: 0, width: 100, height: 100)) == [screen])
        #expect(screen.around(CGRect(x: -500, y: -500, width: 4000, height: 4000)).isEmpty)
    }
}
