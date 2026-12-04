import Testing
import GlyoModel
@testable import ScrollEngine

/// Drives an engine with ticks at given times and a display at a given refresh rate.
struct Simulation {
    var engine: ScrollEngine
    var hz: Double
    var frames: [ScrollEngine.Frame] = []
    var time = 0.0

    init(parameters: ScrollParameters = .natural, hz: Double = 120) {
        engine = ScrollEngine(parameters: parameters)
        self.hz = hz
    }

    /// Runs frames until `until`, delivering each tick at its time.
    mutating func run(ticks: [(time: Double, lines: Double)], axis: ScrollEngine.Axis = .vertical, until end: Double,
                      notch: Double = 1) {
        var pending = ticks.sorted { $0.time < $1.time }[...]
        while time < end {
            time += 1 / hz
            while let next = pending.first, next.time <= time {
                engine.tick(axis: axis, lines: next.lines, at: next.time, notch: notch)
                pending = pending.dropFirst()
            }
            let out = engine.frame(at: time)
            if let f = out.first { frames.append(f) }
            if let f = out.second { frames.append(f) }
        }
    }

    var totalY: Double { frames.reduce(0) { $0 + $1.deltaY } }
    var totalX: Double { frames.reduce(0) { $0 + $1.deltaX } }
    var momentumFrames: [ScrollEngine.Frame] { frames.filter { $0.momentumPhase != 0 } }
}

/// Evenly spaced ticks: `count` ticks, `interval` seconds apart, starting at `start`.
func ticks(_ count: Int, every interval: Double, from start: Double = 0.01, lines: Double = 1) -> [(time: Double, lines: Double)] {
    (0..<count).map { (start + Double($0) * interval, lines) }
}

@Suite struct ScrollEngineFeelTests {
    /// PRD F2: "a single slow tick moves a consistent small distance".
    @Test func singleSlowTickMovesExactlyTheBaseDistance() {
        for hz in [60.0, 120.0, 144.0] {
            var sim = Simulation(hz: hz)
            sim.run(ticks: [(0.01, 1)], until: 1.0)
            #expect(abs(sim.totalY - ScrollParameters.natural.baseDistance) < 0.01, "\(hz) Hz moved \(sim.totalY)")
            #expect(sim.momentumFrames.isEmpty, "a single tick never glides")
            #expect(sim.frames.first?.scrollPhase == 1, "starts with began")
            #expect(sim.frames.last?.scrollPhase == 4, "ends with ended")
            #expect(sim.engine.isActive == false)
        }
    }

    @Test func slowTicksStayPreciseAndNeverGlyo() {
        var sim = Simulation()
        sim.run(ticks: ticks(5, every: 0.25), until: 2.0)
        #expect(abs(sim.totalY - 5 * ScrollParameters.natural.baseDistance) < 0.05)
        #expect(sim.momentumFrames.isEmpty)
    }

    /// PRD F2: "a fast spin then release decelerates smoothly".
    @Test func fastSpinGlidesAndDeceleratesSmoothly() {
        var sim = Simulation()
        sim.run(ticks: ticks(12, every: 0.03), until: 4.0)
        let momentum = sim.momentumFrames
        #expect(momentum.first?.momentumPhase == 1)
        #expect(momentum.last?.momentumPhase == 3)
        let speeds = momentum.dropLast().map { abs($0.deltaY) }
        for (a, b) in zip(speeds, speeds.dropFirst()) {
            #expect(b <= a + 1e-9, "momentum must only slow down")
        }
        #expect(sim.totalY > 12 * ScrollParameters.natural.baseDistance, "acceleration plus glide go further than slow ticks")
        #expect(sim.engine.isActive == false, "the glide ends on its own")
    }

    /// PRD F2: "scrolling the opposite way cancels momentum instantly".
    @Test func oppositeDirectionCancelsMomentumImmediately() {
        var sim = Simulation()
        sim.run(ticks: ticks(12, every: 0.03), until: 0.7)
        #expect(sim.engine.phase == .momentum)
        let before = sim.frames.count
        sim.run(ticks: [(0.705, -1)], until: 2.0)
        let after = sim.frames[before...]
        #expect(after.first?.momentumPhase == 3, "the very next frame ends the glide")
        #expect(after.dropFirst().allSatisfy { $0.deltaY <= 0 }, "nothing moves the old way afterwards")
        #expect(after.contains { $0.scrollPhase == 1 }, "a new gesture begins the other way")
    }

    /// PRD F2: "no stutter at 120 Hz", and the same motion at any refresh rate.
    @Test func motionIsIndependentOfRefreshRate() {
        var a = Simulation(hz: 60)
        var b = Simulation(hz: 120)
        a.run(ticks: ticks(15, every: 0.025), until: 5.0)
        b.run(ticks: ticks(15, every: 0.025), until: 5.0)
        #expect(abs(a.totalY - b.totalY) / b.totalY < 0.03, "60 Hz \(a.totalY) vs 120 Hz \(b.totalY)")
    }

    @Test func noFrameIsAJoltAt120Hz() {
        var sim = Simulation(hz: 120)
        sim.run(ticks: ticks(20, every: 0.02), until: 4.0)
        let deltas = sim.frames.map(\.deltaY).filter { $0 != 0 }
        let biggest = deltas.map(abs).max() ?? 0
        #expect(biggest < 120, "largest single frame \(biggest) pt would look like a jump")
    }

    /// PRD F2: rapid bursts (MagSpeed free-spin) switch to a long flick glide.
    @Test func freeSpinBurstGlidesFurther() {
        var ratchet = Simulation()
        ratchet.run(ticks: ticks(10, every: 0.03), until: 5.0)
        var flick = Simulation()
        flick.run(ticks: ticks(10, every: 0.008), until: 5.0)
        #expect(flick.engine.isFlick == false, "flag resets when the gesture ends")
        let ratchetGlyo = ratchet.momentumFrames.reduce(0) { $0 + $1.deltaY }
        let flickGlyo = flick.momentumFrames.reduce(0) { $0 + $1.deltaY }
        #expect(flickGlyo > ratchetGlyo * 1.3, "flick \(flickGlyo) vs ratchet \(ratchetGlyo)")
    }

    @Test func freeSpinDetectionNeedsARun() {
        var engine = ScrollEngine(parameters: .natural)
        for i in 0..<4 { engine.tick(axis: .vertical, lines: 1, at: Double(i) * 0.008) }
        #expect(engine.isFlick == false)
        for i in 4..<10 { engine.tick(axis: .vertical, lines: 1, at: Double(i) * 0.008) }
        #expect(engine.isFlick == true)
    }

    @Test func horizontalAxisWorksTheSame() {
        var sim = Simulation()
        sim.run(ticks: [(0.01, -1)], axis: .horizontal, until: 1.0)
        #expect(abs(sim.totalX + ScrollParameters.natural.baseDistance) < 0.01)
        #expect(sim.totalY == 0)
    }

    @Test func sameDirectionDuringGlyoContinuesWithoutAJump() {
        var sim = Simulation()
        sim.run(ticks: ticks(12, every: 0.03), until: 0.8)
        #expect(sim.engine.phase == .momentum)
        let before = sim.frames.count
        sim.run(ticks: [(0.805, 1)], until: 3.0)
        let after = sim.frames[before...]
        #expect(after.first?.momentumPhase == 3)
        #expect(after.allSatisfy { $0.deltaY >= 0 })
    }

    @Test func cancelEndsTheGestureForApps() {
        var engine = ScrollEngine(parameters: .natural)
        engine.tick(axis: .vertical, lines: 1, at: 0)
        _ = engine.frame(at: 0.008)
        #expect(engine.cancel()?.scrollPhase == 8)
        #expect(engine.isActive == false)
        #expect(engine.cancel() == nil)
    }

    @Test func survivesNonsenseInput() {
        var engine = ScrollEngine(parameters: .natural)
        engine.tick(axis: .vertical, lines: .nan, at: 0)
        engine.tick(axis: .vertical, lines: .infinity, at: 0)
        engine.tick(axis: .vertical, lines: 0, at: 0)
        #expect(engine.isActive == false)
        engine.tick(axis: .vertical, lines: 1, at: 1)
        _ = engine.frame(at: .nan)
        _ = engine.frame(at: 1)          // dt 0
        _ = engine.frame(at: 1000)       // huge dt is clamped
        let out = engine.frame(at: 1000.01)
        for frame in [out.first, out.second].compactMap({ $0 }) {
            #expect(frame.deltaY.isFinite)
        }
    }
}

@Suite struct ScrollPresetTests {
    private func distance(_ preset: ScrollPreset) -> Double {
        var sim = Simulation(parameters: .from(preset.defaults))
        sim.run(ticks: ticks(12, every: 0.03), until: 6.0)
        return sim.totalY
    }

    @Test func presetsAreOrderedBySpeed() {
        #expect(distance(.precise) < distance(.natural))
        #expect(distance(.natural) < distance(.fast))
    }

    @Test func mosLikeNeverGlides() {
        var sim = Simulation(parameters: .from(ScrollPreset.mosLike.defaults))
        sim.run(ticks: ticks(20, every: 0.01), until: 4.0)
        #expect(sim.momentumFrames.isEmpty)
        #expect(sim.totalY > 0)
    }

    @Test func naturalTuningIsExactlyTheNaturalParameters() {
        #expect(ScrollParameters.from(ScrollPreset.natural.defaults) == .natural)
    }

    /// The curve: faster spinning always scrolls faster, but never beyond the top speed
    /// (unless every tick is already at its minimum distance).
    @Test func accelerationCurveSpeedIsMonotonicAndCapped() {
        let p = ScrollParameters.natural
        var previousSpeed = 0.0
        for rate in stride(from: 1.0, through: 400, by: 1) {
            let d = p.distancePerTick(atRate: rate)
            let speed = d * rate
            #expect(speed >= previousSpeed - 1e-9, "speed dropped at \(rate) ticks/s")
            #expect(speed <= max(p.maxVelocity, p.baseDistance * rate) + 1e-9)
            #expect(d >= p.baseDistance - 1e-9, "a tick never moves less than a slow tick")
            previousSpeed = speed
        }
        #expect(p.distancePerTick(atRate: 2) == p.baseDistance, "slow ticks are never accelerated")
    }

    @Test func tuningIsClampedToSafeRanges() {
        let wild = ScrollTuning(speed: 99, acceleration: -4, glide: 50, momentum: true).clamped()
        #expect(wild.speed == ScrollTuning.speedRange.upperBound)
        #expect(wild.acceleration == 0)
        #expect(wild.glide == ScrollTuning.glideRange.upperBound)
    }
}

@Suite struct PanTests {
    @Test func panFollowsTheHandExactlyAndStopsWhenReleasedStill() {
        var engine = ScrollEngine(parameters: .natural)
        var total = 0.0
        var t = 0.0
        for _ in 0..<20 {
            t += 0.008
            engine.pan(deltaX: 0, deltaY: 3, at: t)
            let out = engine.frame(at: t)
            total += (out.first?.deltaY ?? 0) + (out.second?.deltaY ?? 0)
        }
        t += 0.2   // hand stops, then releases
        engine.panRelease(at: t)
        var momentum = 0
        for _ in 0..<200 {
            t += 1.0 / 120
            let out = engine.frame(at: t)
            for f in [out.first, out.second].compactMap({ $0 }) {
                total += f.deltaY
                if f.momentumPhase != 0 { momentum += 1 }
            }
        }
        #expect(abs(total - 60) < 0.5, "moved \(total) for 60 points of hand movement")
        #expect(momentum == 0, "no glide when released without moving")
        #expect(engine.isActive == false)
    }

    @Test func flingingThePanGlides() {
        var engine = ScrollEngine(parameters: .natural)
        var t = 0.0
        var frames: [ScrollEngine.Frame] = []
        for _ in 0..<15 {
            t += 0.008
            engine.pan(deltaX: 12, deltaY: 0, at: t)   // 1500 pt/s
            let out = engine.frame(at: t)
            frames += [out.first, out.second].compactMap { $0 }
        }
        engine.panRelease(at: t + 0.01)
        for _ in 0..<600 {
            t += 1.0 / 120
            let out = engine.frame(at: t)
            frames += [out.first, out.second].compactMap { $0 }
        }
        #expect(frames.contains { $0.momentumPhase == 1 })
        #expect(frames.last { $0.momentumPhase != 0 }?.momentumPhase == 3)
        #expect(frames.allSatisfy { $0.deltaX >= 0 })
    }
}

/// A hi-res wheel (Logitech 0x2121) reports each notch as 15 small steps. They must feel like the notches they
/// add up to, not like a wheel spun 15 times faster.
@Suite struct HiResWheelTests {
    /// `notches` notches, `interval` seconds apart, each split into `parts` evenly spaced steps.
    func hiRes(_ notches: Int, every interval: Double, parts: Int = 15) -> [(time: Double, lines: Double)] {
        (0..<(notches * parts)).map { (0.01 + Double($0) * interval / Double(parts), 1 / Double(parts)) }
    }

    @Test func slowHiResScrollingMatchesWholeNotches() {
        var whole = Simulation()
        whole.run(ticks: ticks(5, every: 0.25), until: 3.0)
        var fine = Simulation()
        fine.run(ticks: hiRes(5, every: 0.25), until: 3.0, notch: 1.0 / 15)
        #expect(abs(fine.totalY - whole.totalY) < whole.totalY * 0.05, "hi-res \(fine.totalY) vs whole \(whole.totalY)")
        #expect(fine.momentumFrames.isEmpty, "slow scrolling never glides")
    }

    @Test func oneQuickNotchIsNotAFreeSpin() {
        var sim = Simulation()
        sim.run(ticks: hiRes(1, every: 0.1), until: 2.0, notch: 1.0 / 15)
        #expect(sim.engine.isFlick == false)
        #expect(sim.momentumFrames.isEmpty, "one notch, however finely reported, doesn't glide")
        #expect(abs(sim.totalY - ScrollParameters.natural.baseDistance) < ScrollParameters.natural.baseDistance * 0.1)
    }

    @Test func fastHiResSpinStillGlides() {
        var whole = Simulation()
        whole.run(ticks: ticks(12, every: 0.03), until: 4.0)
        var fine = Simulation()
        fine.run(ticks: hiRes(12, every: 0.03), until: 4.0, notch: 1.0 / 15)
        #expect(!fine.momentumFrames.isEmpty)
        #expect(abs(fine.totalY - whole.totalY) < whole.totalY * 0.15, "hi-res \(fine.totalY) vs whole \(whole.totalY)")
    }

    /// Precision (×0.3) scales the distance of ordinary ticks; it must not be mistaken for hi-res fractions.
    @Test func precisionScalingKeepsWholeNotchTiming() {
        var plain = Simulation()
        plain.run(ticks: ticks(12, every: 0.03), until: 4.0)
        var precise = Simulation()
        precise.run(ticks: ticks(12, every: 0.03, lines: 0.3), until: 4.0)
        #expect(abs(precise.totalY - plain.totalY * 0.3) < plain.totalY * 0.3 * 0.02)
    }
}


/// Fixes from the Dec 4 review of finer wheel steps.
@Suite struct HiResSpeedReadingTests {
    /// A pause forgets the old speed right away, as it does for an ordinary wheel, instead of keeping it until the
    /// next whole notch is in.
    @Test func aPauseForgetsTheOldSpeed() {
        var engine = ScrollEngine(parameters: .natural)
        for i in 0..<20 { engine.tick(axis: .vertical, lines: 1, at: 0.01 + Double(i) * 0.03) }
        #expect(engine.smoothedRate > 20)
        engine.tick(axis: .vertical, lines: 1.0 / 15, at: 0.6 + 0.6, notch: 1.0 / 15)
        #expect(engine.smoothedRate == 0)
    }

    /// One report holding several notches is split into events microseconds apart. That reads as the report's
    /// real speed, not as thousands of notches a second.
    @Test func notchesInOneReportReadAsTheRealSpeed() {
        var engine = ScrollEngine(parameters: .natural)
        var time = 0.01
        // 1.6 notches every 8 ms (200 notches a second), each report split into ≤1-notch events 20 µs apart.
        var carry = 0.0
        for _ in 0..<20 {
            var remaining = 1.6 + carry
            carry = 0
            var t = time
            while remaining > 0 {
                let part = min(remaining, 1)
                engine.tick(axis: .vertical, lines: part, at: t, notch: part)
                remaining -= part
                t += 0.00002
            }
            time += 0.008
        }
        #expect(engine.smoothedRate > 100 && engine.smoothedRate < 400, "rate \(engine.smoothedRate)")
    }

    /// An ordinary wheel's reading is unchanged: evenly spaced ticks read as their own rate.
    @Test func evenTicksReadAsTheirRate() {
        var engine = ScrollEngine(parameters: .natural)
        for i in 0..<10 { engine.tick(axis: .vertical, lines: 1, at: 0.01 + Double(i) * 0.05) }
        #expect(abs(engine.smoothedRate - 20) < 0.5)
    }
}
