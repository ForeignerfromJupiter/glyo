import CoreGraphics
import GlideModel

/// One event tap's state on the RT thread.
///
/// `handle(type:event:)` is the hot path. It must never allocate, lock, log or do IO
/// (see CLAUDE.md). Mutable state here is touched only by the RT thread. The exception is
/// `port`, which is set once before the tap is attached and never changes after that.
public final class TapSession: @unchecked Sendable {
    /// Shared memory owned by `InputController` for the whole app lifetime (a struct, so no reference counting).
    public let shared: RTShared
    /// Set once, before the tap's run-loop source is attached.
    public internal(set) var port: CFMachPort? {
        didSet { portBits = port.map { Unmanaged.passUnretained($0).toOpaque() } }
    }
    /// The same port as a plain pointer, so the hot path can use it without reference counting.
    private var portBits: UnsafeMutableRawPointer?

    // RT-thread-only state
    private var recovery: TapRecoveryPolicy
    private var adoptedSnapshotBits: UInt64 = 0
    private var passThrough = true

    public init(shared: RTShared) {
        self.shared = shared
        // Converted once here, so the RT thread works in raw mach ticks and never converts.
        recovery = TapRecoveryPolicy(maxTimeouts: 5, window: MachClock.ticks(fromNanoseconds: 10_000_000_000))
    }

    /// The C function macOS calls for every tapped event, on the RT thread.
    ///
    /// It must be defined here, outside any `@MainActor` type. A closure written inside a main-actor
    /// method inherits main-actor isolation, and Swift 6 then traps at runtime when the RT thread
    /// calls it. That bug crashed Glide on the first mouse event (Nov 9, 2026).
    /// `TapCallbackIsolationTests` guards against it.
    public static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        return Unmanaged<TapSession>.fromOpaque(refcon)
            ._withUnsafeGuaranteedRef { $0.handle(type: type, event: event) }
    }

    /// The events Glide listens to in M0. Mouse-move is deliberately left out: it's the
    /// highest-frequency event, and nothing needs it yet.
    public static let eventMask: CGEventMask = {
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .scrollWheel,
        ]
        return types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
    }()

    /// The tap callback. Runs on the RT thread.
    ///
    /// Upgrade 1, compiler-checked: in optimized builds `@_noLocks` makes the compiler prove this
    /// path never allocates, locks or retains/releases, or the build fails. The check needs the
    /// optimizer's inlining, so debug builds skip it. `make test` runs a release build of the
    /// package for exactly this reason.
    #if DEBUG
    @inline(never)
    public func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        handleBody(type: type, event: event)
    }
    #else
    @inline(never) @_noLocks
    public func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        handleBody(type: type, event: event)
    }
    #endif

    @inline(__always)
    private func handleBody(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let start = MachClock.now()
        shared.busySince.store(start)

        switch type {
        case .tapDisabledByTimeout:
            handleTimeout(atTicks: start)
        case .tapDisabledByUserInput:
            // Secure input (password fields) or similar. The main thread's health check turns the tap back on.
            shared.userInputDisables.increment()
        default:
            shared.eventsSeen.increment()
            adoptLatestSnapshot()
            if type == .scrollWheel {
                shared.recorder.capture(event, timestampTicks: start)
            }
            // M0 is pass-through: every event leaves exactly as it arrived. From M2 on, `passThrough`
            // and the snapshot tables decide what happens here.
        }

        let end = MachClock.now()
        shared.latency.record(ticks: end &- start)
        shared.busySince.store(0)
        return Unmanaged.passUnretained(event)
    }

    @inline(__always)
    private func handleTimeout(atTicks ticks: UInt64) {
        guard shared.desiredEnabled.load() == 1, shared.watchdogHolding.load() == 0 else { return }
        switch recovery.tapDisabledByTimeout(at: ticks) {
        case .reenable:
            // Rare path (macOS just switched the tap off). The call itself is a message to the window server.
            let portBits = self.portBits
            _unsafePerformance {
                if let portBits {
                    CGEvent.tapEnable(tap: Unmanaged<CFMachPort>.fromOpaque(portBits).takeUnretainedValue(), enable: true)
                }
            }
            shared.tapReenables.increment()
        case .giveUp:
            shared.recoveryGaveUp.store(1)
        }
    }

    /// Adopts a newly published snapshot. The main thread owns the object, so we read it through an
    /// unmanaged reference: no retain or release, so it can never be freed on this thread (upgrade 4).
    @inline(__always)
    private func adoptLatestSnapshot() {
        let bits = shared.snapshotSlot.load()
        guard bits != adoptedSnapshotBits, let raw = UnsafeRawPointer(bitPattern: UInt(bits)) else { return }
        adoptedSnapshotBits = bits
        let snapshot = Unmanaged<RuntimeSnapshot>.fromOpaque(raw)
        passThrough = snapshot._withUnsafeGuaranteedRef { $0.passThrough }
        shared.adoptedGeneration.store(snapshot._withUnsafeGuaranteedRef { $0.generation })
    }
}

/// Main-thread side of the snapshot hand-off.
///
/// It keeps every published snapshot alive until the RT thread has moved past it, then frees it
/// here on the main thread.
@MainActor
public final class SnapshotPublisher {
    private let shared: RTShared
    private var generation: UInt64 = 0
    private var live: [RuntimeSnapshot] = []

    public init(shared: RTShared) {
        self.shared = shared
    }

    public var liveCount: Int { live.count }

    public func publish(passThrough: Bool) {
        generation += 1
        let snapshot = RuntimeSnapshot(generation: generation, passThrough: passThrough)
        live.append(snapshot)
        shared.snapshotSlot.store(UInt64(UInt(bitPattern: Unmanaged.passUnretained(snapshot).toOpaque())))
        collectRetired()
    }

    /// Frees snapshots older than the one the RT thread is using.
    public func collectRetired() {
        let adopted = shared.adoptedGeneration.load()
        live.removeAll { $0.generation < adopted }
    }
}
