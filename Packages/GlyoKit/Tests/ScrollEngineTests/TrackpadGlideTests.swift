import Foundation
import GlyoModel
import Testing
@testable import ScrollEngine

/// The "Trackpad" glide curve against real glides of Apple's trackpad (Ashik's recordings, Dec 4, macOS 27).
@Suite struct TrackpadGlideTests {
    /// Points moved in each momentum event, one event every 10 ms. Only glides that ran to a stop on their own.
    static let recorded: [(name: String, points: [Double])] = [
        ("gentle 2", [
            34, 40, 43, 44, 46, 43, 48, 45, 45, 43, 42, 38, 37, 35, 35, 33, 30, 28, 28, 27, 25, 23, 23, 21, 20,
            18, 18, 18, 16, 16, 15, 14, 14, 12, 12, 12, 10, 10, 10, 9, 8, 8, 8, 7, 7, 7, 6, 6, 6, 6, 5, 5, 5,
            4, 4, 4, 4, 4, 3, 3, 3, 3, 3, 3
        ]),
        ("gentle 3", [
            28, 35, 38, 39, 39, 38, 41, 42, 40, 38, 37, 35, 33, 32, 30, 28, 28, 26, 25, 23, 23, 21, 20, 20, 18,
            16, 16, 14, 14, 14, 13, 12, 12, 10, 10, 9, 9, 9, 8, 8, 8, 7, 7, 7, 6, 6, 6, 6, 5, 5, 4, 4, 4, 4, 4,
            4, 3, 3, 3, 3
        ]),
        ("gentle 6", [
            72, 80, 82, 81, 81, 77, 77, 76, 71, 71, 67, 67, 63, 61, 59, 57, 57, 52, 50, 49, 47, 45, 43, 42, 40,
            38, 37, 35, 33, 31, 30, 28, 28, 26, 25, 23, 21, 21, 20, 18, 18, 17, 16, 15, 14, 14, 13, 12, 12, 12,
            10, 10, 9, 9, 8, 8, 7, 7, 7, 6, 6, 6, 6, 5, 5, 5, 4, 4, 4, 4, 4, 3, 3, 3, 3, 3, 3, 3, 3, 3, 2, 2,
            2, 1, 3, 2, 2, 2, 2, 1
        ]),
        ("hard 1", [
            137, 138, 135, 128, 122, 119, 109, 105, 102, 100, 99, 96, 93, 92, 89, 86, 82, 83, 80, 78, 76, 73,
            73, 69, 65, 65, 63, 61, 59, 57, 55, 52, 50, 48, 45, 45, 42, 40, 38, 37, 35, 33, 32, 30, 30, 28, 26,
            25, 23, 23, 22, 20, 18, 18, 18, 16, 16, 14, 14, 13, 13, 12, 12, 10, 10, 9, 9, 8, 8, 8, 7, 7, 7, 6,
            6, 6, 6, 5, 5, 4, 4, 4, 4, 4, 3, 3, 3, 3, 3, 3, 3, 3
        ]),
        ("hard 2", [
            120, 124, 123, 116, 114, 108, 102, 97, 96, 93, 90, 89, 86, 84, 81, 80, 78, 74, 73, 71, 69, 67, 63,
            63, 61, 57, 57, 53, 52, 50, 47, 47, 43, 42, 40, 38, 36, 35, 33, 31, 30, 30, 28, 26, 25, 23, 23, 21,
            20, 18, 18, 16, 16, 15, 14, 14, 13, 12, 12, 10, 10, 10, 9, 9, 8, 8, 7, 7, 7, 7, 6, 6, 6, 5, 5, 5,
            4, 4, 4, 4, 4, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 2, 2, 3, 2, 2, 2, 2, 1
        ]),
        ("hard 3", [
            123, 128, 124, 118, 116, 111, 103, 98, 95, 94, 93, 88, 87, 86, 83, 81, 78, 76, 75, 73, 71, 67, 67,
            63, 63, 59, 57, 55, 54, 50, 50, 47, 45, 43, 42, 40, 38, 35, 35, 33, 31, 30, 28, 27, 25, 25, 23, 23,
            21, 20, 18, 18, 16, 16, 14, 14, 14, 12, 12, 12, 10, 10, 10, 9, 8, 8, 8, 7, 7, 7, 7, 6, 6, 6, 6, 5,
            5, 4, 4, 4, 4, 4, 4, 3, 3, 3, 3, 3, 3, 3
        ])
    ]

    static let interval = 0.01
    static let trackpad = ScrollParameters.from(ScrollPreset.natural.defaults, glideCurve: .trackpad)

    /// Points per event when the engine glides from `speed`.
    static func glide(_ parameters: ScrollParameters, from speed: Double, events: Int, hz: Double = 100) -> [Double] {
        var engine = ScrollEngine(parameters: parameters)
        engine.phase = .momentum
        engine.velocityY = speed
        var time = 0.0
        _ = engine.frame(at: time)
        engine.velocityY = speed
        return (0..<events).map { _ in
            time += 1 / hz
            return engine.frame(at: time).first?.deltaY ?? 0
        }
    }

    /// Root-mean-square difference in points per event, starting the engine at the recorded speed. The first events
    /// are left out: Apple eases into the glide there.
    static func mismatch(_ parameters: ScrollParameters, _ points: [Double]) -> Double {
        let glide = Array(points.dropFirst(5))
        let start = (glide[0] + glide[1] + glide[2]) / 3 / interval
        return stride(from: 0.98, through: 1.1, by: 0.01).map { scale in
            let ours = Self.glide(parameters, from: start * scale, events: glide.count)
            return (zip(ours, glide).reduce(0) { $0 + pow($1.0 - $1.1, 2) } / Double(glide.count)).squareRoot()
        }.min() ?? .infinity
    }

    @Test(arguments: recorded.indices) func matchesEveryRecordedGlide(_ index: Int) {
        let glide = Self.recorded[index]
        let error = Self.mismatch(Self.trackpad, glide.points)
        #expect(error < 2.5, "\(glide.name): \(error) points per event off")
        #expect(error < Self.mismatch(.natural, glide.points) / 2, "\(glide.name): closer than the classic curve")
    }

    @Test func stopsAboutWhenTheTrackpadStops() {
        for glide in Self.recorded {
            let start = glide.points.max()! / Self.interval
            let events = Self.glide(Self.trackpad, from: start, events: 400).filter { $0 > 0 }.count
            #expect(abs(events - glide.points.count) < 25, "\(glide.name): \(events) events, recorded \(glide.points.count)")
        }
    }

    @Test func theGlideIsTheSameAtEveryRefreshRate() {
        // A long glide without the stop speed, so only the slow-down is compared.
        var parameters = Self.trackpad
        parameters.momentumStopVelocity = 1
        let expected = parameters.glideDistance(fromSpeed: 7000)
        for hz in [60.0, 100, 120] {
            let total = Self.glide(parameters, from: 7000, events: Int(hz * 4), hz: hz).reduce(0, +)
            #expect(abs(total - expected) < 1, "\(hz) Hz: \(total) instead of \(expected)")
        }
        // Half a second in, 60 and 120 Hz are at the same place.
        let at60 = Self.glide(parameters, from: 7000, events: 30, hz: 60).reduce(0, +)
        let at120 = Self.glide(parameters, from: 7000, events: 60, hz: 120).reduce(0, +)
        #expect(abs(at60 - at120) < 2)
    }

    @Test func classicIsUnchanged() {
        #expect(ScrollParameters.from(ScrollPreset.natural.defaults) == .natural)
        // v0 · τ · (1 − e^(−t/τ)), as it always was.
        let p = ScrollParameters.natural
        let half = Self.glide(p, from: 3000, events: 60, hz: 120).reduce(0, +)
        #expect(abs(half - 3000 * p.momentumTime * (1 - exp(-0.5 / p.momentumTime))) < 0.001)
    }

    @Test func glideLengthStillStretchesTheTrackpadCurve() {
        var long = ScrollPreset.natural.defaults
        long.glide = 2
        let doubled = ScrollParameters.from(long, glideCurve: .trackpad)
        #expect(abs(doubled.glideDistance(fromSpeed: 6000) - 2 * Self.trackpad.glideDistance(fromSpeed: 6000)) < 0.001)
        #expect(!ScrollParameters.from(ScrollPreset.mosLike.defaults, glideCurve: .trackpad).momentumEnabled)
    }
}
