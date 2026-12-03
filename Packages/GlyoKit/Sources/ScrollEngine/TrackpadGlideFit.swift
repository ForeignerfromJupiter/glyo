import Foundation
import GlyoModel

/// Measures Apple's trackpad glide in a scroll recording, so the "Natural" preset can be tuned against it
/// (docs/ARCHITECTURE.md, "Reference recordings"). Not used at run time.
///
/// A glide is the run of momentum events macOS sends after the fingers lift. Its speed falls off roughly
/// exponentially, v(t) = v0 · e^(−t/τ). Then the distance still to come is v(t) · τ, so its logarithm falls on a
/// straight line with slope −1/τ. Fitting that line on the remaining distance (not on per-event speeds) is
/// steady even when events arrive unevenly. ScrollEngine's own glide uses the same model: τ is `momentumTime`.
public enum TrackpadGlideFit {
    public struct Glide: Equatable, Sendable {
        /// Time constant of the slow-down, in seconds (ScrollEngine's `momentumTime`).
        public var timeConstant: Double
        /// Speed when the glide starts, in points per second.
        public var startVelocity: Double
        /// Speed of the fingers just before they lifted, in points per second (0 if unknown).
        public var fingerVelocity: Double
        /// Speed when macOS stopped the glide, in points per second (ScrollEngine's `momentumStopVelocity`).
        public var stopVelocity: Double
        /// From the first to the last momentum event, in seconds.
        public var duration: Double
        /// Total glide distance, in points.
        public var distance: Double
        /// How well the exponential fits, 0...1 (1 = perfectly).
        public var fitQuality: Double
    }

    public struct Summary: Equatable, Sendable {
        public var glides: [Glide]
        /// Medians over the glides that fit well.
        public var timeConstant: Double
        public var stopVelocity: Double
        /// Glide start speed ÷ finger speed (how much the glide carries on from the hand).
        public var carryOver: Double
    }

    /// Every glide in the recording. Samples from Glyo itself or from wheels are ignored.
    public static func glides(in samples: [ScrollSample]) -> [Glide] {
        var result: [Glide] = []
        var momentum: [(time: Double, distance: Double)] = []
        var finger: [(time: Double, distance: Double)] = []
        var lastFinger: [(time: Double, distance: Double)] = []

        func finish() {
            defer { momentum = [] }
            if let glide = fit(momentum, finger: lastFinger) { result.append(glide) }
        }

        for s in samples where s.isContinuous {
            let d = magnitude(s)
            if s.momentumPhase != 0 {
                if s.momentumPhase == 1 { if !momentum.isEmpty { finish() } }
                if d > 0 { momentum.append((s.time, d)) }
                if s.momentumPhase == 3 { finish() }
            } else if s.scrollPhase != 0 {
                if !momentum.isEmpty { finish() }
                if s.scrollPhase == 1 || s.scrollPhase == 128 { finger = [] }
                if d > 0 { finger.append((s.time, d)) }
                if s.scrollPhase == 4 || s.scrollPhase == 8 {
                    lastFinger = finger
                    finger = []
                }
            }
        }
        if !momentum.isEmpty { finish() }
        return result
    }

    public static func summary(of samples: [ScrollSample]) -> Summary? {
        let all = glides(in: samples)
        let good = all.filter { $0.fitQuality >= 0.9 }
        guard !good.isEmpty else { return nil }
        let carry = good.filter { $0.fingerVelocity > 0 }.map { $0.startVelocity / $0.fingerVelocity }
        return Summary(glides: all, timeConstant: median(good.map(\.timeConstant)),
                       stopVelocity: median(good.map(\.stopVelocity)), carryOver: carry.isEmpty ? 0 : median(carry))
    }

    // MARK: Fitting

    static func fit(_ events: [(time: Double, distance: Double)], finger: [(time: Double, distance: Double)]) -> Glide? {
        guard events.count >= 8, let first = events.first, let last = events.last, last.time > first.time else { return nil }
        let total = events.reduce(0) { $0 + $1.distance }
        guard total > 20 else { return nil }
        let tail = events.suffix(4)
        let tailTime = (tail.last?.time ?? 0) - (tail.first?.time ?? 0)
        let tailDistance = tail.dropFirst().reduce(0) { $0 + $1.distance }
        let stop = tailTime > 0 ? tailDistance / tailTime : 0

        // macOS ends the glide once it's slower than some stop speed, so the distance it would still have
        // covered (stop speed × τ) never arrives. Without it the curve bends down at the end and τ reads short,
        // so add it back and refit a few times (τ settles quickly).
        var tau = 0.0
        var line: (slope: Double, intercept: Double, r2: Double)?
        for _ in 0..<4 {
            let full = total + stop * tau
            // Remaining distance after each event. The last 5 % is left out: there macOS rounds to whole points.
            var remaining = full
            var xs: [Double] = []
            var ys: [Double] = []
            for e in events {
                remaining -= e.distance
                guard remaining > full * 0.05 else { break }
                xs.append(e.time - first.time)
                ys.append(log(remaining))
            }
            guard xs.count >= 5, let next = leastSquares(xs, ys), next.slope < 0 else { return nil }
            line = next
            tau = -1 / next.slope
        }
        guard let line else { return nil }
        let start = exp(line.intercept) / tau
        return Glide(timeConstant: tau, startVelocity: start, fingerVelocity: speed(ofLast: 0.05, in: finger),
                     stopVelocity: stop, duration: last.time - first.time, distance: total, fitQuality: line.r2)
    }

    /// Average speed over the last `window` seconds of a finger movement.
    static func speed(ofLast window: Double, in events: [(time: Double, distance: Double)]) -> Double {
        guard let end = events.last?.time else { return 0 }
        let recent = events.filter { $0.time >= end - window }
        guard recent.count >= 2, let start = recent.first?.time, end > start else { return 0 }
        return recent.dropFirst().reduce(0) { $0 + $1.distance } / (end - start)
    }

    static func leastSquares(_ xs: [Double], _ ys: [Double]) -> (slope: Double, intercept: Double, r2: Double)? {
        let n = Double(xs.count)
        guard xs.count == ys.count, n >= 2 else { return nil }
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        var sxy = 0.0, sxx = 0.0, syy = 0.0
        for (x, y) in zip(xs, ys) {
            sxy += (x - mx) * (y - my)
            sxx += (x - mx) * (x - mx)
            syy += (y - my) * (y - my)
        }
        guard sxx > 0 else { return nil }
        let slope = sxy / sxx
        let r2 = syy > 0 ? (sxy * sxy) / (sxx * syy) : 1
        return (slope, my - slope * mx, r2)
    }

    /// Distance of one event in points. Trackpads put the exact amount in the fixed-point field.
    static func magnitude(_ s: ScrollSample) -> Double {
        let y = s.fixedDeltaY != 0 ? s.fixedDeltaY : Double(s.pointDeltaY)
        let x = s.fixedDeltaX != 0 ? s.fixedDeltaX : Double(s.pointDeltaX)
        return (x * x + y * y).squareRoot()
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }
}
