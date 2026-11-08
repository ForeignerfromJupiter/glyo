import CoreGraphics
import Dispatch

/// Checks every 100 ms whether the RT thread is stuck. If it is, the watchdog turns the tap off,
/// so macOS delivers events untouched, and turns it back on once the thread recovers (PRD safety rule).
final class Watchdog: @unchecked Sendable {
    private let session: TapSession
    private let queue = DispatchQueue(label: "io.github.foreignerfromjupiter.Glide.watchdog", qos: .utility)
    private var timer: DispatchSourceTimer?
    /// Only touched on `queue`.
    private var detector = StallDetector()

    init(session: TapSession) {
        self.session = session
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(100), repeating: .milliseconds(100), leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in self?.tick() }
        self.timer = timer
        timer.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        let shared = session.shared
        let busy = shared.busySince.load()
        let transition = detector.check(
            busySinceNanos: busy == 0 ? 0 : MachClock.nanoseconds(fromTicks: busy),
            nowNanos: MachClock.nanoseconds(fromTicks: MachClock.now())
        )
        guard let port = session.port else { return }
        switch transition {
        case .becameStalled:
            shared.watchdogHolding.store(1)
            shared.watchdogTrips.increment()
            CGEvent.tapEnable(tap: port, enable: false)
        case .recovered:
            shared.watchdogHolding.store(0)
            if shared.desiredEnabled.load() == 1 {
                CGEvent.tapEnable(tap: port, enable: true)
            }
        case .none:
            break
        }
    }
}
