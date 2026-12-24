import Foundation

/// Everything the RT thread shares with the rest of the app. It's all fixed-size and lock-free.
///
/// It's created once on the main thread and lives for the whole app. Each tap session writes into
/// it, and the main thread (and the watchdog) read it.
///
/// It's a struct of raw-pointer handles, so copies share the same memory and using it involves
/// no reference counting. That's what lets the compiler's `@_noAllocation` check pass on the
/// hot path. Memory is freed only by an explicit `deallocate()`.
public struct RTShared: @unchecked Sendable {
    // Telemetry (shown in the ⌥ debug menu)
    public let latency = LatencyRing()
    public let recorder = ScrollRecorder()
    public let eventsSeen = AtomicU64()
    public let tapReenables = AtomicU64()
    public let userInputDisables = AtomicU64()
    public let watchdogTrips = AtomicU64()

    // Safety flags
    /// Mach ticks when the RT thread started its current piece of work, 0 when idle.
    public let busySince = AtomicU64()
    /// 1 if the tap should be on. Read by the RT thread and the watchdog before they re-enable it.
    public let desiredEnabled = AtomicU64()
    /// 1 while the watchdog holds the tap off because the RT thread stalled.
    public let watchdogHolding = AtomicU64()
    /// Set by the RT thread when macOS keeps disabling the tap (see `TapRecoveryPolicy`).
    public let recoveryGaveUp = AtomicU64()

    // Snapshot hand-off (see `SnapshotPublisher`)
    /// Bit pattern of the current `RuntimeSnapshot` pointer. The main thread owns the object.
    public let snapshotSlot = AtomicU64()
    /// Generation of the snapshot the RT thread is currently using.
    public let adoptedGeneration = AtomicU64()
    /// Event-service ID of the last mouse whose sender was looked up (debug menu).
    public let lastScrollSender = AtomicU64()
    /// Actions for the main thread to perform (button triggers).
    public let actions = ActionMailbox()
    /// 1 while the action ring is open (M6): wheel ticks go to the ring instead of the app.
    public let ringCapturesWheel = AtomicU64()
    /// The video player on screen (Nov 17, Ashik's ask), packed by `packVideoRegion`, 0 when none. Vertical
    /// wheel ticks over it change the volume.
    public let videoRegion = AtomicU64()
    /// 1 = a page scroll under way keeps the wheel when a video slides under the pointer (`PageScrollRun`).
    public let videoWaitsForPause = AtomicU64()

    // Live input, for the settings window's mouse diagram (read by the main thread only while it's shown)
    /// Bit N set while mouse button N is held (0 left, 1 right, 2 middle, ..., 24+ virtual Logitech buttons).
    public let pressedButtons = AtomicU64()
    /// Wheel ticks seen, per direction, ever-increasing.
    public let wheelUp = AtomicU64()
    public let wheelDown = AtomicU64()
    public let wheelLeft = AtomicU64()
    public let wheelRight = AtomicU64()

    public init() {
        // Touch the lazily computed timebase here, on the main thread, so the RT thread never
        // pays for the one-time initialization.
        _ = MachClock.timebase
    }

    /// Frees all shared memory. Only call once nothing (no tap session, no watchdog) can touch it.
    public func deallocate() {
        latency.deallocate()
        recorder.deallocate()
        actions.deallocate()
        for atomic in [eventsSeen, tapReenables, userInputDisables, watchdogTrips, busySince, ringCapturesWheel, videoRegion, videoWaitsForPause,
                       desiredEnabled, watchdogHolding, recoveryGaveUp, snapshotSlot, adoptedGeneration, lastScrollSender,
                       pressedButtons, wheelUp, wheelDown, wheelLeft, wheelRight] {
            atomic.deallocate()
        }
    }
}

/// Packs a screen rect (top-left origin, points) into one word, so the RT thread reads it in one atomic load:
/// min x, min y, max x, max y as 16-bit signed numbers. An empty rect packs to 0 ("no video").
@inlinable
public func packVideoRegion(minX: Double, minY: Double, maxX: Double, maxY: Double) -> UInt64 {
    guard maxX - minX >= 1, maxY - minY >= 1 else { return 0 }
    func bits(_ v: Double) -> UInt64 { UInt64(UInt16(bitPattern: Int16(max(-32768, min(32767, v.rounded()))))) }
    return bits(minX) | bits(minY) << 16 | bits(maxX) << 32 | bits(maxY) << 48
}

/// True if (x, y) lies inside a packed region. Four compares, no allocation.
@inlinable
public func videoRegionContains(_ packed: UInt64, x: Double, y: Double) -> Bool {
    if packed == 0 { return false }
    let minX = Double(Int16(bitPattern: UInt16(truncatingIfNeeded: packed)))
    let minY = Double(Int16(bitPattern: UInt16(truncatingIfNeeded: packed >> 16)))
    let maxX = Double(Int16(bitPattern: UInt16(truncatingIfNeeded: packed >> 32)))
    let maxY = Double(Int16(bitPattern: UInt16(truncatingIfNeeded: packed >> 48)))
    return x >= minX && x < maxX && y >= minY && y < maxY
}
