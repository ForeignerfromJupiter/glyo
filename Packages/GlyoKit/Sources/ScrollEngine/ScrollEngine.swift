import Foundation
import GlyoModel

/// Wheel ticks in, trackpad-style scroll frames out (PRD F2).
///
/// The model:
/// - **Touch phase** ("finger on the trackpad"): every tick adds a distance to a pending pool, taken
///   from the acceleration curve at the current tick rate. Each display frame plays out part of that
///   pool on an exponential ease, so one tick becomes one smooth movement of an exact total distance.
/// - **Momentum phase** ("finger lifted"): when ticks stop after a quick scroll, the wheel's recent
///   speed carries on and decays, at one rate (classic) or slower while fast (trackpad). Rapid tick bursts (a free-spinning MagSpeed wheel)
///   glide longer.
/// - Turning the wheel the other way cancels any glide immediately.
///
/// All of this is a fixed-size value type with no allocation and no OS calls, so it can run on the RT
/// thread and be unit-tested exactly. Time is in seconds on any monotonic clock. Every step uses exact
/// exponential integration, so 60 Hz and 120 Hz displays produce the same motion.
public struct ScrollEngine: Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        case touching
        case momentum
    }

    /// One output frame: what to post this display refresh.
    public struct Frame: Equatable, Sendable {
        public var deltaX: Double
        public var deltaY: Double
        /// CGScrollPhase raw value: 0 none, 1 began, 2 changed, 4 ended, 8 cancelled.
        public var scrollPhase: Int64
        /// CGMomentumScrollPhase raw value: 0 none, 1 begin, 2 continue, 3 end.
        public var momentumPhase: Int64

        public static let none = Frame(deltaX: 0, deltaY: 0, scrollPhase: 0, momentumPhase: 0)
    }

    /// Up to two frames can be due at once (for example "touch ended" and then "momentum begin").
    public struct Output: Equatable, Sendable {
        public var first: Frame?
        public var second: Frame?
        public var count: Int { (first == nil ? 0 : 1) + (second == nil ? 0 : 1) }
        static let empty = Output(first: nil, second: nil)
    }

    public enum Axis: Sendable { case vertical, horizontal }

    public var parameters: ScrollParameters
    /// Settable only so `tick` can be inlined into the RT hot path; treat it as read-only.
    public var phase: Phase = .idle
    /// True once a free spin was detected in the current gesture.
    public var isFlick = false

    // Pending distance still to be played out in the touch phase (points).
    @usableFromInline var pendingX = 0.0
    @usableFromInline var pendingY = 0.0
    // Momentum velocity (points/second).
    @usableFromInline var velocityX = 0.0
    @usableFromInline var velocityY = 0.0
    // Smoothed wheel speed while ticks arrive (points/second). Becomes the momentum start velocity.
    @usableFromInline var tickVelocityX = 0.0
    @usableFromInline var tickVelocityY = 0.0
    @usableFromInline var smoothedRate = 0.0
    @usableFromInline var lastTickTime = -Double.infinity
    // Speed is measured in whole notches. A hi-res wheel sends fractions of a notch; they gather here until a
    // whole notch is reached, so 15 small steps count as one notch, not as a wheel spun 15× faster (or a free spin).
    @usableFromInline var notchProgress = 0.0
    @usableFromInline var lastNotchTime = -Double.infinity
    /// Notches that arrived within 2 ms of the previous one: one wheel report holding several notches
    /// (a fast spin), split into events microseconds apart. They count toward the next speed reading instead of
    /// reading as an absurd rate.
    @usableFromInline var burstNotches = 0.0
    @usableFromInline var lastFrameTime: Double?
    @usableFromInline var lastDirectionY = 0.0
    @usableFromInline var lastDirectionX = 0.0
    @usableFromInline var ticksInGesture = 0
    @usableFromInline var fastTickRun = 0
    @usableFromInline var needsBegan = false
    @usableFromInline var cancelMomentumPending = false
    @usableFromInline var isPanning = false
    @usableFromInline var panVelocityX = 0.0
    @usableFromInline var panVelocityY = 0.0
    @usableFromInline var lastPanTime = 0.0

    public init(parameters: ScrollParameters) {
        self.parameters = parameters
    }

    /// True while frames still need to be produced (keep the display link running).
    public var isActive: Bool { phase != .idle || needsBegan || cancelMomentumPending }

    // MARK: Input

    /// One wheel tick (or several, for a large `lines`). `lines` is signed: positive = content moves down.
    /// `notch` is how much of one wheel notch this event is: 1 for an ordinary wheel, 1/15 for one step of a
    /// hi-res wheel. `lines` already includes any precision/turbo scaling; `notch` never does.
    @inlinable
    public mutating func tick(axis: Axis, lines: Double, at time: Double, notch: Double = 1) {
        guard lines != 0, lines.isFinite, time.isFinite else { return }
        let direction: Double = lines > 0 ? 1 : -1

        // Reversing direction stops everything at once (PRD F2 acceptance).
        let previous = axis == .vertical ? lastDirectionY : lastDirectionX
        if previous != 0, previous != direction {
            if phase == .momentum { cancelMomentumPending = true }
            resetMotion(keepPhase: phase == .touching)
        } else if phase == .momentum {
            // Same direction during a glide: take over smoothly from the current glide speed.
            cancelMomentumPending = true
            pendingX += velocityX * parameters.easingTime
            pendingY += velocityY * parameters.easingTime
            velocityX = 0
            velocityY = 0
            phase = .idle
        }
        if axis == .vertical { lastDirectionY = direction } else { lastDirectionX = direction }

        // Notch rate (notches per second), smoothed so one irregular notch doesn't jolt the curve. A whole tick is
        // one notch; hi-res fractions are added up first (a quiet gap starts the count again).
        let part = notch.isFinite ? min(max(notch, 0.001), 1) : 1
        if time - lastTickTime > 0.5 {
            // A quiet gap: start counting again, and forget the old speed (an ordinary wheel's first notch after a
            // gap reads as slow too; a hi-res wheel would otherwise keep the old speed until a whole notch is in).
            notchProgress = 0
            smoothedRate = 0
            burstNotches = 0
        }
        notchProgress += part
        lastTickTime = time
        let wholeNotch = notchProgress >= 0.999
        if wholeNotch {
            notchProgress = max(notchProgress - 1, 0)
            let interval = time - lastNotchTime
            if interval >= 0, interval < 0.002 {   // 2 ms: faster than any hand turns a notched wheel
                burstNotches += 1
            } else {
                let notches = 1 + burstNotches
                burstNotches = 0
                let instantRate = interval > 0 && interval < 0.5 ? notches / interval : 0
                smoothedRate = smoothedRate == 0 || instantRate == 0 ? instantRate : smoothedRate * 0.5 + instantRate * 0.5
                lastNotchTime = time
            }

            // Free-spin detection: a run of very fast notches.
            if interval > 0, interval < parameters.freeSpinInterval {
                fastTickRun += 1
                if fastTickRun >= parameters.freeSpinTicks { isFlick = true }
            } else if interval > parameters.freeSpinInterval * 3 {
                fastTickRun = 0
            }
        }

        // `lines / part` is the precision/turbo scale (1 when neither is held).
        let distance = parameters.distancePerTick(atRate: smoothedRate) * abs(lines) * direction
        if wholeNotch {
            let wheelVelocity = smoothedRate > 0 ? distance / part * smoothedRate : 0
            switch axis {
            case .vertical: tickVelocityY = tickVelocityY == 0 ? wheelVelocity : tickVelocityY * 0.6 + wheelVelocity * 0.4
            case .horizontal: tickVelocityX = tickVelocityX == 0 ? wheelVelocity : tickVelocityX * 0.6 + wheelVelocity * 0.4
            }
            ticksInGesture += 1
        }
        switch axis {
        case .vertical: pendingY += distance
        case .horizontal: pendingX += distance
        }
        if phase != .touching {
            phase = .touching
            needsBegan = true
        }
    }

    // MARK: Drag to pan (PRD F5)

    /// Pointer movement while a pan button is held. The content follows the hand directly
    /// (dragging down shows what's above), and the recent hand speed is tracked for the glide on release.
    @inlinable
    public mutating func pan(deltaX: Double, deltaY: Double, at time: Double) {
        guard deltaX.isFinite, deltaY.isFinite, time.isFinite else { return }
        if phase == .momentum {
            cancelMomentumPending = true
            velocityX = 0
            velocityY = 0
            phase = .idle
        }
        if phase != .touching {
            phase = .touching
            needsBegan = true
            panVelocityX = 0
            panVelocityY = 0
            lastPanTime = time
        }
        isPanning = true
        pendingX += deltaX
        pendingY += deltaY
        let dt = max(time - lastPanTime, 0.004)
        panVelocityX = panVelocityX * 0.5 + (deltaX / dt) * 0.5
        panVelocityY = panVelocityY * 0.5 + (deltaY / dt) * 0.5
        lastPanTime = time
        lastTickTime = time
        lastNotchTime = time
    }

    /// The pan button was released. It glides on if the hand was still moving.
    @inlinable
    public mutating func panRelease(at time: Double) {
        guard isPanning else { return }
        isPanning = false
        let stillMoving = time - lastPanTime < 0.06
        tickVelocityX = stillMoving ? panVelocityX : 0
        tickVelocityY = stillMoving ? panVelocityY : 0
        ticksInGesture = 3
        lastTickTime = -.infinity
        lastNotchTime = -.infinity
    }

    // MARK: Output

    /// Advances to `time` (normally the display's next-frame timestamp) and returns the frames to post.
    public mutating func frame(at time: Double) -> Output {
        guard time.isFinite else { return .empty }
        let dt = lastFrameTime.map { min(max(time - $0, 0), 1.0 / 20) } ?? (1.0 / 120)
        lastFrameTime = time
        var output = Output.empty

        if cancelMomentumPending {
            cancelMomentumPending = false
            output.first = Frame(deltaX: 0, deltaY: 0, scrollPhase: 0, momentumPhase: 3)
        }

        switch phase {
        case .idle:
            lastFrameTime = nil
            return output

        case .touching:
            // Panning follows the hand almost directly; wheel ticks ease out.
            let ease = 1 - exp(-dt / (isPanning ? 0.012 : parameters.easingTime))
            let stepX = pendingX * ease
            let stepY = pendingY * ease
            pendingX -= stepX
            pendingY -= stepY
            let began = needsBegan
            needsBegan = false
            append(&output, Frame(deltaX: stepX, deltaY: stepY, scrollPhase: began ? 1 : 2, momentumPhase: 0))

            if isPanning { return output }
            let quietFor = time - lastTickTime
            let endDelay = gestureEndDelay
            guard quietFor >= endDelay else { return output }
            let speed = (tickVelocityX * tickVelocityX + tickVelocityY * tickVelocityY).squareRoot()
            let glides = parameters.momentumEnabled && ticksInGesture >= 3 && speed >= parameters.momentumMinimumVelocity
            if glides {
                // Hand the remaining distance and the wheel's speed over to momentum.
                // Free-spin flicks glide longer, not faster.
                glideScale = isFlick ? parameters.flickBoost : 1
                let time = parameters.glideTime(atSpeed: speed) * glideScale
                velocityX = tickVelocityX + pendingX / time
                velocityY = tickVelocityY + pendingY / time
                let startSpeed = (velocityX * velocityX + velocityY * velocityY).squareRoot()
                if startSpeed > parameters.maxVelocity {
                    velocityX *= parameters.maxVelocity / startSpeed
                    velocityY *= parameters.maxVelocity / startSpeed
                }
                pendingX = 0
                pendingY = 0
                append(&output, Frame(deltaX: 0, deltaY: 0, scrollPhase: 4, momentumPhase: 0))
                phase = .momentum
                needsMomentumBegin = true
                return output
            }
            // No glide: finish the ease, then end once the remainder is invisible.
            if abs(pendingX) < 0.25, abs(pendingY) < 0.25 {
                // Flush the sub-pixel remainder into the "ended" frame, so totals are exact.
                append(&output, Frame(deltaX: pendingX, deltaY: pendingY, scrollPhase: 4, momentumPhase: 0))
                endGesture()
            }
            return output

        case .momentum:
            // The time constant may depend on the speed, so read it half a frame ahead (exact when it doesn't).
            let before = (velocityX * velocityX + velocityY * velocityY).squareRoot()
            let halfway = before * exp(-dt / 2 / (parameters.glideTime(atSpeed: before) * glideScale))
            let decay = exp(-dt / (parameters.glideTime(atSpeed: halfway) * glideScale))
            // The distance between the two speeds is exact, so a glide's length never depends on the refresh rate.
            let distance = (parameters.glideDistance(fromSpeed: before)
                - parameters.glideDistance(fromSpeed: before * decay)) * glideScale
            let dx = before > 0 ? velocityX / before * distance : 0
            let dy = before > 0 ? velocityY / before * distance : 0
            velocityX *= decay
            velocityY *= decay
            let begin = needsMomentumBegin
            needsMomentumBegin = false
            let speed = (velocityX * velocityX + velocityY * velocityY).squareRoot()
            if speed < parameters.momentumStopVelocity {
                append(&output, Frame(deltaX: dx, deltaY: dy, scrollPhase: 0, momentumPhase: begin ? 1 : 3))
                if begin { append(&output, Frame(deltaX: 0, deltaY: 0, scrollPhase: 0, momentumPhase: 3)) }
                endGesture()
            } else {
                append(&output, Frame(deltaX: dx, deltaY: dy, scrollPhase: 0, momentumPhase: begin ? 1 : 2))
            }
            return output
        }
    }

    @usableFromInline var needsMomentumBegin = false
    /// Stretches the current glide's slow-down (more than 1 for free-spin flicks).
    @usableFromInline var glideScale = 1.0

    /// How long without a tick before the "finger" lifts. Slow scrolling ends quickly, and steady
    /// scrolling keeps one gesture going between ticks.
    @usableFromInline var gestureEndDelay: Double {
        let interval = smoothedRate > 0 ? 1 / smoothedRate : 0
        return min(max(parameters.easingTime * 1.2, interval * 1.6), 0.2)
    }

    mutating func append(_ output: inout Output, _ frame: Frame) {
        if output.first == nil { output.first = frame } else { output.second = frame }
    }

    @inlinable
    mutating func resetMotion(keepPhase: Bool) {
        pendingX = 0
        pendingY = 0
        velocityX = 0
        velocityY = 0
        tickVelocityX = 0
        tickVelocityY = 0
        smoothedRate = 0
        notchProgress = 0
        burstNotches = 0
        ticksInGesture = 0
        fastTickRun = 0
        isFlick = false
        needsMomentumBegin = false
        isPanning = false
        if !keepPhase { phase = .idle }
    }

    mutating func endGesture() {
        resetMotion(keepPhase: false)
        lastDirectionX = 0
        lastDirectionY = 0
        needsBegan = false
        lastFrameTime = nil
    }

    /// Stops instantly, for pause and emergency off. Returns the frame that tells apps the gesture is over.
    public mutating func cancel() -> Frame? {
        defer { endGesture(); cancelMomentumPending = false }
        switch phase {
        case .touching: return Frame(deltaX: 0, deltaY: 0, scrollPhase: 8, momentumPhase: 0)
        case .momentum: return Frame(deltaX: 0, deltaY: 0, scrollPhase: 0, momentumPhase: 3)
        case .idle: return nil
        }
    }
}
