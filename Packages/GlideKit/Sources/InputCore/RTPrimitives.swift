import Darwin
import GlideRTSupport

// Building blocks that are safe to use on the real-time thread: memory is allocated once,
// up front, on the main thread. Reads and writes after that are plain atomics, with no
// allocation and no locks.

/// A 64-bit value shared between threads without locks.
///
/// The C11 atomics underneath are lock-free on arm64 and x86_64. `_unsafePerformance` tells the
/// compiler's no-allocation checker to trust those C calls, because it can't see into them.
///
/// A struct around a raw pointer, not a class, so using it involves no reference counting.
/// That's what lets the compiler prove the hot path never allocates (upgrade 1). The owner
/// (`RTShared`) frees it.
public struct AtomicU64: @unchecked Sendable {
    private let storage: UnsafeMutablePointer<UInt64>

    public init(_ initial: UInt64 = 0) {
        storage = .allocate(capacity: 1)
        storage.initialize(to: initial)
    }

    func deallocate() { storage.deallocate() }

    @inline(__always) public func load() -> UInt64 { _unsafePerformance { glide_atomic_load_u64(storage) } }
    @inline(__always) public func store(_ value: UInt64) { _unsafePerformance { glide_atomic_store_u64(storage, value) } }
    /// Returns the value before the add.
    @inline(__always) @discardableResult
    public func add(_ delta: UInt64) -> UInt64 { _unsafePerformance { glide_atomic_add_u64(storage, delta) } }
    @inline(__always) public func increment() { _unsafePerformance { _ = glide_atomic_add_u64(storage, 1) } }
    @inline(__always) public func compareExchange(expected: UInt64, desired: UInt64) -> Bool {
        _unsafePerformance { glide_atomic_cas_u64(storage, expected, desired) != 0 }
    }
}

/// `mach_absolute_time` and conversion to real time.
public enum MachClock {
    /// `mach_absolute_time` reads the shared commpage: no allocation, no lock. `_unsafePerformance` tells the
    /// compiler's no-allocation checker to trust this OS call.
    @inline(__always) public static func now() -> UInt64 { _unsafePerformance { mach_absolute_time() } }

    /// Ticks to nanoseconds factor (1 on Intel, 125/3 on Apple silicon).
    public static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(info.denom))
    }()

    public static func nanoseconds(fromTicks ticks: UInt64) -> UInt64 {
        ticks.multipliedReportingOverflow(by: timebase.numer).partialValue / timebase.denom
    }

    public static func ticks(fromNanoseconds ns: UInt64) -> UInt64 {
        ns.multipliedReportingOverflow(by: timebase.denom).partialValue / timebase.numer
    }
}
