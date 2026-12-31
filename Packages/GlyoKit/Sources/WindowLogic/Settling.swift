import Foundation

/// Up to four numbers on their way to a new place, without bounce: the same curve as SwiftUI's `.smooth(duration:)`.
/// A new target takes over from wherever it is, at the speed it has.
public struct Settling: Equatable, Sendable {
    public private(set) var value: SIMD4<Double>
    public private(set) var velocity = SIMD4<Double>.zero
    public var target: SIMD4<Double>
    public var duration: Double

    public init(_ value: SIMD4<Double>, duration: Double) {
        self.value = value
        target = value
        self.duration = duration
    }

    public var isResting: Bool { value == target && velocity == .zero }

    public mutating func jump(to place: SIMD4<Double>) {
        value = place
        target = place
        velocity = .zero
    }

    public mutating func advance(by dt: Double) {
        guard !isResting, dt > 0 else { return }
        // Critically damped, solved exactly, so the frame rate doesn't matter.
        let pace = 2 * Double.pi / duration, away = value - target, push = velocity + pace * away, fade = exp(-pace * dt)
        value = target + (away + push * dt) * fade
        velocity = (velocity - pace * dt * push) * fade
        let near = abs(value - target).max(), speed = abs(velocity).max()
        if near < 0.001, speed < 0.05 { jump(to: target) }
    }
}

private func abs(_ v: SIMD4<Double>) -> SIMD4<Double> { v.replacing(with: -v, where: v .< 0) }
