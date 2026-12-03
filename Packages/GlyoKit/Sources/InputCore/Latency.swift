/// Records how long each tap callback took (upgrade 1: the speed rule is measured, not assumed).
///
/// Single writer (the RT thread), any reader. The writer stores a duration and bumps an atomic
/// index: there's no allocation and no lock. Readers copy the most recent samples. A sample being
/// overwritten while it's read only skews statistics, never correctness.
public struct LatencyRing: @unchecked Sendable {
    public let capacity: Int
    private let mask: UInt64
    private let buffer: UnsafeMutablePointer<UInt64>
    private let writeCount = AtomicU64()
    /// Longest duration ever seen, in ticks. Unlike the ring, it never forgets.
    private let maxTicks = AtomicU64()

    /// `capacity` is rounded up to a power of two.
    public init(capacity: Int = 8192) {
        var size = 1
        while size < capacity { size <<= 1 }
        self.capacity = size
        self.mask = UInt64(size - 1)
        buffer = .allocate(capacity: size)
        buffer.initialize(repeating: 0, count: size)
    }

    /// Called by the owner (`RTShared`) when it goes away.
    func deallocate() {
        buffer.deallocate()
        writeCount.deallocate()
        maxTicks.deallocate()
    }

    /// RT thread only.
    @inline(__always) public func record(ticks: UInt64) {
        let index = writeCount.load()
        buffer[Int(index & mask)] = ticks
        writeCount.store(index &+ 1)
        if ticks > maxTicks.load() { maxTicks.store(ticks) }
    }

    /// Total number of samples ever recorded.
    public var totalCount: UInt64 { writeCount.load() }
    public var maxEverTicks: UInt64 { maxTicks.load() }

    /// Copies the most recent samples (up to `capacity`). Main thread or tests only, because it allocates.
    public func recentTicks() -> [UInt64] {
        let count = writeCount.load()
        let available = Int(min(count, UInt64(capacity)))
        var result = [UInt64]()
        result.reserveCapacity(available)
        let start = count - UInt64(available)
        for i in 0..<UInt64(available) {
            result.append(buffer[Int((start + i) & mask)])
        }
        return result
    }
}

/// p50 / p99 / max of callback durations, in microseconds.
public struct LatencySummary: Equatable, Sendable {
    public var sampleCount: Int
    public var p50Micros: Double
    public var p99Micros: Double
    public var maxRecentMicros: Double
    public var maxEverMicros: Double

    public static let empty = LatencySummary(sampleCount: 0, p50Micros: 0, p99Micros: 0, maxRecentMicros: 0, maxEverMicros: 0)

    /// Nearest-rank percentile: the smallest value with at least `p`% of samples at or below it.
    public static func percentile(_ p: Double, ofSorted sorted: [Double]) -> Double {
        precondition(p > 0 && p <= 100)
        guard !sorted.isEmpty else { return 0 }
        let rank = Int((p / 100 * Double(sorted.count)).rounded(.up))
        return sorted[max(0, min(sorted.count - 1, rank - 1))]
    }

    public static func make(fromTicks ticks: [UInt64], maxEverTicks: UInt64, nanosPerTick: (UInt64) -> UInt64 = MachClock.nanoseconds(fromTicks:)) -> LatencySummary {
        let micros = ticks.map { Double(nanosPerTick($0)) / 1000 }.sorted()
        return LatencySummary(
            sampleCount: micros.count,
            p50Micros: percentile(50, ofSorted: micros),
            p99Micros: percentile(99, ofSorted: micros),
            maxRecentMicros: micros.last ?? 0,
            maxEverMicros: Double(nanosPerTick(maxEverTicks)) / 1000
        )
    }
}
