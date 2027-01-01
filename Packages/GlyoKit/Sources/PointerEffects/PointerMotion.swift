import CoreGraphics
import Foundation
import GlyoModel

/// What to draw around the pointer in one frame. Points on the Mac's own plane: (0, 0) is the top left of the main
/// display, y goes down.
public struct PointerScene: Equatable, Sendable {
    public var tip = CGPoint.zero
    public var thread: Thread?
    public var mark: Mark?
    public var wheel: Wheel?
    public var glows = false
    public var spotlight: Spotlight?
    /// How clear the lines are. Nil: none.
    public var lines: Double?
    /// Something is still moving: draw another frame. Otherwise this one can stay, and nothing runs.
    public var isMoving = false

    /// A rope behind the pointer, the pointer first.
    public struct Thread: Equatable, Sendable {
        public var points: [CGPoint]
        public var width: Double
        public var opacity: Double

        public init(points: [CGPoint], width: Double, opacity: Double) { (self.points, self.width, self.opacity) = (points, width, opacity) }
    }

    /// Under a pressed button, with a line back to where it was pressed.
    public struct Mark: Equatable, Sendable {
        public var from: CGPoint
        public var radius: Double
        public var opacity: Double
    }

    /// A piece of the wheel, seen close.
    public struct Wheel: Equatable, Sendable {
        public var middle: CGPoint
        /// How far it has turned, in ribs.
        public var turn: Double
        public var opacity: Double
        public var isSideways: Bool
    }

    public struct Spotlight: Equatable, Sendable {
        /// Its light ends this many times its radius from the tip.
        public static let softness = 1.2
        /// 0: it's on another display, and this one is all dark.
        public var radius: Double
        public var opacity: Double
    }

    public init() {}

    /// What of it is to be seen on one display. The rest goes, and with it every difference to the frame before: then
    /// there's nothing to draw on that one.
    public func on(_ display: CGRect) -> PointerScene {
        func reaches(_ points: [CGPoint], _ room: Double) -> Bool {
            let xs = points.map(\.x), ys = points.map(\.y), x = xs.min()! - room, y = ys.min()! - room
            return display.intersects(CGRect(x: x, y: y, width: xs.max()! + room - x, height: ys.max()! + room - y))
        }
        var scene = self
        scene.isMoving = false
        // The glow is 27 wide and sits a little beside the tip.
        if glows, !reaches([tip], 36) { scene.glows = false }
        if !display.contains(tip) { scene.lines = nil }
        if let thread, !reaches(thread.points, thread.width * 2.2) { scene.thread = nil }
        if let mark, !reaches([mark.from, tip], mark.radius + 3) { scene.mark = nil }
        if let wheel, !reaches([wheel.middle], 40) { scene.wheel = nil }
        // All dark.
        if let spotlight, !reaches([tip], spotlight.radius * Spotlight.softness) { scene.spotlight?.radius = 0 }
        if !scene.glows, scene.lines == nil, scene.mark == nil, scene.spotlight?.radius ?? 0 == 0 { scene.tip = .zero }
        return scene
    }

    /// Nothing to see: the windows can go.
    public var isEmpty: Bool { thread == nil && mark == nil && wheel == nil && !glows && spotlight == nil && lines == nil }
}

/// A wave that leaves when a button is let go.
public struct PointerWave: Equatable, Sendable {
    public var middle: CGPoint
    /// Seconds to wait: the second wave of a double click.
    public var delay: Double

    public static let seconds = 0.5
    public static let from = 15.0, to = 46.0
    /// How wide the light behind its edge is, at its widest. It grows along with the wave.
    public static let band = 26.0

    public static func radius(_ t: Double) -> Double { from + (to - from) * PointerMotion.slowsDown(t) }
    public static func opacity(_ t: Double) -> Double { pow(1 - min(1, max(0, t)), 1.4) }
}

/// How the light around the pointer moves. Every number comes from the agreed drawing
/// (`.akatsuki/app-pointer/looks.md`). No clock and no screen of its own, so it can be tested.
public struct PointerMotion: Sendable {
    public static let knots = 26
    static let each = 0.0095, threadWidth = 8.0, fullThread = 90.0, leastThread = 5.0
    static let markRadius = 15.0, markGrows = 0.09, markFades = 0.18, secondClick = 0.35, secondWave = 0.1, releaseWaits = 0.05
    static let wheelFollows = 0.05, wheelIn = 0.08, wheelStays = 0.28, wheelOut = 0.3
    static let fastLines = 1100.0, linesIn = 0.14, linesOut = 0.12
    static let spotlightCloses = 0.42, spotlightOpens = 0.28, spotlightPressed = 0.95

    public static func slowsDown(_ t: Double) -> Double { 1 - pow(1 - min(1, max(0, t)), 3) }

    public var effects: Set<PointerEffect>
    public var spotlightRadius: Double
    /// Reduce Motion: no thread and no waves, the mark stands still, the wheel jumps, the spotlight only fades.
    public var isCalm: Bool

    private var tip: CGPoint?
    private var time = 0.0
    /// Nil: the last frame was at rest.
    private var last: Double?
    private var speed = CGVector.zero
    private var rope: [CGPoint] = []
    public private(set) var isDown = false
    /// Since when no button is down although none was let go.
    private var looseSince: Double?
    private var press: (at: CGPoint, since: Double, letGo: Double)?
    private var lastLetGo = -Double.infinity
    private var ropeHidden = 0.0
    private var turn = 0.0, turnTo = 0.0, turned = -Double.infinity, wheelOpacity = 0.0, isSideways = false
    private var linesOpacity = 0.0
    private var spot = 0.0, spotPressed = 0.0

    public init(effects: Set<PointerEffect>, spotlightRadius: Double = SpotlightSize.medium.radius, isCalm: Bool = false) {
        (self.effects, self.spotlightRadius, self.isCalm) = (effects, spotlightRadius, isCalm)
    }

    // MARK: The hand

    public mutating func pressed(at point: CGPoint, time: Double) {
        // At rest nobody may have listened to moves, so the last place can be an old one.
        if last == nil {
            if let tip, Self.isJump(from: tip, to: point, atRest: true, dt: 0) { jumped() }
            tip = point
        }
        isDown = true
        looseSince = nil
        if effects.contains(.clicks) { press = (point, time, 0) }
    }

    /// The waves that leave now.
    public mutating func released(at point: CGPoint, time: Double, isSecondary: Bool) -> [PointerWave] {
        guard isDown else { return [] }
        isDown = false
        press?.letGo = time
        guard effects.contains(.clicks) else { return [] }
        let isTwice = isSecondary || time - lastLetGo < Self.secondClick
        lastLetGo = time
        return [PointerWave(middle: point, delay: 0)] + (isTwice && !isCalm ? [PointerWave(middle: point, delay: Self.secondWave)] : [])
    }

    /// What the buttons really do. A menu, a control or a dragged window can keep the release to itself; then the
    /// press ends here, without a wave. The release itself may only be on its way, so it gets a moment.
    public mutating func check(isPressed: Bool, time: Double) {
        guard isDown, !isPressed else {
            looseSince = nil
            return
        }
        let since = looseSince ?? time
        looseSince = since
        guard time - since >= Self.releaseWaits else { return }
        isDown = false
        looseSince = nil
        press?.letGo = time
    }

    /// - Parameter steps: up and right are positive.
    public mutating func wheel(steps: Double, sideways: Bool, time: Double) {
        guard effects.contains(.scroll), steps != 0 else { return }
        if wheelOpacity == 0 { isSideways = sideways }
        turnTo += min(3, max(-3, steps))
        turned = time
    }

    /// The pointer was put somewhere else: nothing may reach back to where it was.
    public mutating func jumped() {
        rope = []
        speed = .zero
        press?.at = CGPoint(x: CGFloat.nan, y: 0)
        tip = nil
    }

    /// Something follows the pointer, or is still to be seen: a move needs a frame. With only Clicks and Scroll that's
    /// while a button is down.
    public var wantsMoves: Bool {
        !effects.isDisjoint(with: [.glow, .spotlight, .lines]) || (effects.contains(.thread) && !isCalm)
            || last != nil || press != nil || spot > 0 || linesOpacity > 0 || wheelOpacity > 0
    }

    /// No hand crosses that much in one frame, and none starts that fast: something moved the pointer.
    private static func isJump(from a: CGPoint, to b: CGPoint, atRest: Bool, dt: Double) -> Bool {
        hypot(b.x - a.x, b.y - a.y) > (atRest ? 80 : max(300, 30_000 * dt))
    }

    // MARK: One frame

    /// - Parameter screen: the display the pointer is on.
    public mutating func frame(tip now: CGPoint, time: Double, screen: CGRect) -> PointerScene {
        let dt = last.map { min(0.05, max(0.001, time - $0)) } ?? 1 / 60
        if let tip, Self.isJump(from: tip, to: now, atRest: last == nil, dt: dt) { jumped() }
        let before = tip ?? now
        let settle = 1 - exp(-dt / 0.03)
        speed.dx += ((now.x - before.x) / dt - speed.dx) * settle
        speed.dy += ((now.y - before.y) / dt - speed.dy) * settle
        let pace = hypot(speed.dx, speed.dy)
        tip = now
        self.time = time

        var scene = PointerScene()
        scene.tip = now
        scene.glows = effects.contains(.glow)
        scene.spotlight = spotlight(dt, now, screen, &scene.isMoving)
        scene.lines = lines(dt, pace, &scene.isMoving)
        scene.thread = thread(dt, now, &scene.isMoving)
        scene.mark = mark(&scene.isMoving)
        scene.wheel = wheel(dt, now, screen, &scene.isMoving)
        if looseSince != nil { scene.isMoving = true }
        last = scene.isMoving ? time : nil
        return scene
    }

    private static func toward(_ value: inout Double, _ isOn: Bool, _ dt: Double, in rise: Double, out fall: Double) -> Bool {
        let goal = isOn ? 1.0 : 0
        guard value != goal else { return false }
        value = isOn ? min(1, value + dt / rise) : max(0, value - dt / fall)
        return true
    }

    private mutating func spotlight(_ dt: Double, _ now: CGPoint, _ screen: CGRect, _ isMoving: inout Bool) -> PointerScene.Spotlight? {
        if Self.toward(&spot, effects.contains(.spotlight), dt, in: Self.spotlightCloses, out: Self.spotlightOpens) { isMoving = true }
        guard spot > 0 else { return nil }
        let pressed = isDown && !isCalm ? 1.0 : 0
        spotPressed += (pressed - spotPressed) * (1 - exp(-dt / 0.06))
        if abs(spotPressed - pressed) > 0.01 { isMoving = true } else { spotPressed = pressed }
        if isCalm { return .init(radius: spotlightRadius, opacity: spot) }
        let edge = 0.9 * hypot(max(now.x - screen.minX, screen.maxX - now.x), max(now.y - screen.minY, screen.maxY - now.y))
        let radius = edge + (spotlightRadius - edge) * Self.slowsDown(spot)
        return .init(radius: radius * (1 - (1 - Self.spotlightPressed) * spotPressed), opacity: min(1, spot * 1.6))
    }

    private mutating func lines(_ dt: Double, _ pace: Double, _ isMoving: inout Bool) -> Double? {
        let isOn = effects.contains(.lines), isFast = pace >= Self.fastLines
        if Self.toward(&linesOpacity, isOn && !isFast, dt, in: Self.linesIn, out: Self.linesOut) { isMoving = true }
        // Once it slows down they have to come back, also when no more moves arrive.
        if isOn, isFast { isMoving = true }
        return linesOpacity > 0 ? linesOpacity : nil
    }

    /// Every knot runs after the one before it.
    private mutating func thread(_ dt: Double, _ now: CGPoint, _ isMoving: inout Bool) -> PointerScene.Thread? {
        guard effects.contains(.thread), !isCalm else {
            rope = []
            return nil
        }
        if rope.count != Self.knots { rope = Array(repeating: now, count: Self.knots) }
        let parts = max(1, Int((dt / 0.004).rounded(.up))), k = 1 - exp(-dt / Double(parts) / Self.each), start = rope[0]
        for part in 1...parts {
            let t = Double(part) / Double(parts)
            rope[0] = CGPoint(x: start.x + (now.x - start.x) * t, y: start.y + (now.y - start.y) * t)
            for i in 1..<rope.count {
                rope[i].x += (rope[i - 1].x - rope[i].x) * k
                rope[i].y += (rope[i - 1].y - rope[i].y) * k
            }
        }
        let length = zip(rope, rope.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        if length > 0.6 { isMoving = true } else { rope = Array(repeating: now, count: Self.knots) }
        // With Clicks on it runs into the mark while a button is down, so there are never two lines.
        let hides = isDown && effects.contains(.clicks) ? 1.0 : 0
        ropeHidden += (hides - ropeHidden) * (1 - exp(-dt / 0.045))
        let opacity = min(1, max(0, (length - Self.leastThread) / 26)) * (1 - ropeHidden)
        guard opacity > 0.01 else { return nil }
        return .init(points: rope, width: Self.threadWidth * (0.4 + 0.6 * min(1, length / Self.fullThread)), opacity: opacity)
    }

    private mutating func mark(_ isMoving: inout Bool) -> PointerScene.Mark? {
        guard effects.contains(.clicks), let press else { return nil }
        let grown = min(1, (time - press.since) / Self.markGrows)
        let opacity = isDown ? 1 : 1 - min(1, max(0, (time - press.letGo) / Self.markFades))
        guard opacity > 0 else {
            self.press = nil
            return nil
        }
        if grown < 1 || !isDown { isMoving = true }
        return .init(from: press.at.x.isNaN ? tip ?? .zero : press.at, radius: isCalm ? Self.markRadius : Self.markRadius * (0.55 + 0.45 * Self.slowsDown(grown)), opacity: opacity)
    }

    private mutating func wheel(_ dt: Double, _ now: CGPoint, _ screen: CGRect, _ isMoving: inout Bool) -> PointerScene.Wheel? {
        guard effects.contains(.scroll) else {
            wheelOpacity = 0
            return nil
        }
        _ = Self.toward(&wheelOpacity, time - turned < Self.wheelStays, dt, in: Self.wheelIn, out: Self.wheelOut)
        turn += (turnTo - turn) * (isCalm ? 1 : 1 - exp(-dt / Self.wheelFollows))
        guard wheelOpacity > 0 else {
            // Small numbers again, for the next time.
            turnTo -= turn.rounded(.down)
            turn -= turn.rounded(.down)
            return nil
        }
        isMoving = true
        // At the left edge there's no room beside the pointer: it moves to the other side.
        let left = now.x - screen.minX < 60
        let middle = isSideways ? CGPoint(x: now.x + 6, y: now.y - 22) : CGPoint(x: now.x + (left ? 24 * 1.7 : -24), y: now.y + 9)
        return .init(middle: middle, turn: turn, opacity: wheelOpacity, isSideways: isSideways)
    }
}

extension CGRect {
    /// What's left of this around a hole, in up to four pieces that never overlap.
    public func around(_ hole: CGRect) -> [CGRect] {
        let h = hole.intersection(self)
        guard !h.isNull, !h.isEmpty else { return [self] }
        return [CGRect(x: minX, y: minY, width: width, height: h.minY - minY),
                CGRect(x: minX, y: h.maxY, width: width, height: maxY - h.maxY),
                CGRect(x: minX, y: h.minY, width: h.minX - minX, height: h.height),
                CGRect(x: h.maxX, y: h.minY, width: maxX - h.maxX, height: h.height)].filter { $0.width > 0 && $0.height > 0 }
    }
}
