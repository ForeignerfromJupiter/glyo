import Foundation
import GlyoModel
import Testing
@testable import ScrollEngine

/// The fitter that measures Apple's trackpad glide in a recording ("Natural" calibration).
@Suite struct TrackpadGlideFitTests {
    /// A two-finger flick as macOS reports it: finger events at `fingerSpeed`, then momentum events at 60 Hz
    /// slowing as v0 · e^(−t/τ) until below `stop`. Deltas in points, in the fixed-point field.
    func flick(start: Double = 0, fingerSpeed: Double = 1500, v0: Double = 2000, tau: Double = 0.3,
               stop: Double = 20, jitter: Bool = false) -> [ScrollSample] {
        func sample(_ t: Double, _ d: Double, phase: Int64, momentum: Int64) -> ScrollSample {
            ScrollSample(time: t, lineDeltaY: 0, lineDeltaX: 0, pointDeltaY: Int64(d.rounded()), pointDeltaX: 0,
                         fixedDeltaY: d, fixedDeltaX: 0, isContinuous: true, scrollPhase: phase, momentumPhase: momentum)
        }
        var out: [ScrollSample] = []
        var t = start
        let dt = 1.0 / 60
        out.append(sample(t, 0, phase: 1, momentum: 0))
        for _ in 0..<8 { t += dt; out.append(sample(t, fingerSpeed * dt, phase: 2, momentum: 0)) }
        t += dt
        out.append(sample(t, 0, phase: 4, momentum: 0))
        var m: Double = 0
        var first = true
        var k = 0
        while true {
            let step = jitter && k % 3 == 0 ? dt * 1.6 : dt
            let v = v0 * exp(-m / tau)
            if v < stop { break }
            let d = v0 * tau * (exp(-m / tau) - exp(-(m + step) / tau))
            m += step
            t += step
            out.append(sample(t, d, phase: 0, momentum: first ? 1 : 2))
            first = false
            k += 1
        }
        out.append(sample(t + dt, 0, phase: 0, momentum: 3))
        return out
    }

    @Test func recoversTheTimeConstantOfOneGlide() throws {
        let glides = TrackpadGlideFit.glides(in: flick(tau: 0.3))
        let g = try #require(glides.first)
        #expect(glides.count == 1)
        #expect(abs(g.timeConstant - 0.3) < 0.015, "τ \(g.timeConstant)")
        #expect(abs(g.startVelocity - 2000) < 150, "start \(g.startVelocity)")
        #expect(abs(g.fingerVelocity - 1500) < 100, "finger \(g.fingerVelocity)")
        #expect(g.stopVelocity > 10 && g.stopVelocity < 40, "stop \(g.stopVelocity)")
        #expect(g.fitQuality > 0.99)
    }

    @Test func unevenEventTimingStillFits() throws {
        let g = try #require(TrackpadGlideFit.glides(in: flick(tau: 0.5, jitter: true)).first)
        #expect(abs(g.timeConstant - 0.5) < 0.03, "τ \(g.timeConstant)")
    }

    @Test func summaryTakesTheMedianOverSeveralFlicks() throws {
        let samples = flick(start: 0, tau: 0.28) + flick(start: 5, tau: 0.32) + flick(start: 10, v0: 3000, tau: 0.30)
        let summary = try #require(TrackpadGlideFit.summary(of: samples))
        #expect(summary.glides.count == 3)
        #expect(abs(summary.timeConstant - 0.30) < 0.015)
        #expect(summary.carryOver > 1, "the glide starts faster than the fingers moved in these flicks")
    }

    @Test func wheelsAndShortTouchesAreIgnored() {
        let wheel = (0..<20).map { i in
            ScrollSample(time: Double(i) * 0.05, lineDeltaY: 1, lineDeltaX: 0, pointDeltaY: 10, pointDeltaX: 0,
                         fixedDeltaY: 1, fixedDeltaX: 0, isContinuous: false, scrollPhase: 0, momentumPhase: 0)
        }
        #expect(TrackpadGlideFit.glides(in: wheel).isEmpty)
        #expect(TrackpadGlideFit.summary(of: wheel) == nil)
    }

    /// Glyo's own glide uses the same model, so the fitter must read ScrollEngine's momentumTime back from
    /// the engine's output. This is what keeps the comparison honest.
    @Test func readsScrollEnginesOwnGlideBack() throws {
        var sim = Simulation()
        sim.run(ticks: ticks(12, every: 0.03), until: 4.0)
        var t = 0.0
        let samples = sim.frames.map { f -> ScrollSample in
            t += 1.0 / sim.hz
            return ScrollSample(time: t, lineDeltaY: 0, lineDeltaX: 0, pointDeltaY: Int64(f.deltaY.rounded()), pointDeltaX: 0,
                                fixedDeltaY: f.deltaY, fixedDeltaX: 0, isContinuous: true,
                                scrollPhase: Int64(f.scrollPhase), momentumPhase: Int64(f.momentumPhase))
        }
        let g = try #require(TrackpadGlideFit.glides(in: samples).first)
        let expected = ScrollParameters.natural.momentumTime * (sim.engine.isFlick ? ScrollParameters.natural.flickBoost : 1)
        #expect(abs(g.timeConstant - expected) < expected * 0.05, "τ \(g.timeConstant), engine \(expected)")
    }
}

/// Reports how "Natural" compares with Apple's trackpad, from real recordings copied into
/// `Tests/Fixtures/feel/` (Settings → Scrolling → Playground → "Trackpad: gentle/hard flick"). Passes with a note
/// when there are none yet.
@Suite struct FeelCalibrationReport {
    @Test func naturalAgainstTrackpadRecordings() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/feel")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let trackpad = files.filter { $0.pathExtension == "json" && $0.lastPathComponent.contains("trackpad") }
        guard !trackpad.isEmpty else {
            print("Feel calibration: no trackpad recordings in Tests/Fixtures/feel yet.")
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var samples: [ScrollSample] = []
        for url in trackpad {
            let recording = try decoder.decode(ScrollRecording.self, from: Data(contentsOf: url))
            samples += recording.samples
        }
        let summary = try #require(TrackpadGlideFit.summary(of: samples), "no clean glides in the recordings")
        let natural = ScrollParameters.natural
        print("""
        Feel calibration (\(summary.glides.count) glides from \(trackpad.count) recording(s)):
          trackpad τ \(String(format: "%.3f", summary.timeConstant)) s   Natural momentumTime \(natural.momentumTime) s (×\(natural.flickBoost) on a flick)
          trackpad stop \(String(format: "%.1f", summary.stopVelocity)) pt/s   Natural momentumStopVelocity \(natural.momentumStopVelocity) pt/s
          trackpad carry-over \(String(format: "%.2f", summary.carryOver))× finger speed
        """)
    }
}
