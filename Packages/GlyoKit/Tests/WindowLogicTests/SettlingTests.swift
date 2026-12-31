import SwiftUI
import Testing
@testable import WindowLogic

@Suite struct SettlingTests {
    private func run(_ s: inout Settling, for seconds: Double, step: Double = 1.0 / 60) {
        var t = 0.0
        while t < seconds - 0.0001 { s.advance(by: step); t += step }
    }

    /// The same curve as SwiftUI's `.smooth(duration:)`, so the drawing and the words beside it move as one.
    @Test func movesLikeSmooth() {
        var s = Settling(SIMD4(0, 10, 0, 0), duration: 0.4)
        s.target = SIMD4(1, 20, 0, 0)
        let smooth = Spring(duration: 0.4, bounce: 0)
        for frame in 1...30 {
            s.advance(by: 1.0 / 60)
            #expect(abs(s.value.x - smooth.value(target: 1.0, time: Double(frame) / 60)) < 0.002)
        }
        #expect(s.value.x > 0.95 && s.value.y <= 20)
    }

    @Test func theFrameRateDoesNotChangeThePath() {
        var slow = Settling(.zero, duration: 0.36), fast = slow
        slow.target = SIMD4(repeating: 100)
        fast.target = slow.target
        run(&slow, for: 0.2, step: 1.0 / 60)
        run(&fast, for: 0.2, step: 1.0 / 120)
        #expect(abs(slow.value.x - fast.value.x) < 0.001)
    }

    /// A click halfway takes over from where it is, at the speed it has: no jump and no stop.
    @Test func aNewTargetHalfwayKeepsItsSpeed() {
        var s = Settling(.zero, duration: 0.4)
        s.target = SIMD4(100, 0, 0, 0)
        run(&s, for: 0.1)
        let place = s.value.x, speed = s.velocity.x
        #expect(speed > 100)
        s.duration = 0.32
        s.target = .zero
        #expect(s.value.x == place && s.velocity.x == speed)
        s.advance(by: 0.001)
        #expect(s.value.x > place)
        run(&s, for: 1)
        #expect(s.isResting && s.value == .zero)
    }

    @Test func aLongPauseEndsAtTheTarget() {
        var s = Settling(.zero, duration: 0.4)
        s.target = SIMD4(1, 2, 3, 4)
        s.advance(by: 5)
        #expect(s.value == s.target && s.isResting)
    }
}
