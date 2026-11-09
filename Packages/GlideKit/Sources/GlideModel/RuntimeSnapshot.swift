// GlideModel: shared value types every module can use.

/// Per-device behaviour packed into a few bits, so the RT thread reads it without allocating.
public struct DeviceScrollFlags: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    /// Smooth (trackpad-style) scrolling. Off means ticks pass through, reversed if asked.
    public static let smooth = DeviceScrollFlags(rawValue: 1 << 0)
    public static let reverseVertical = DeviceScrollFlags(rawValue: 1 << 1)
    public static let reverseHorizontal = DeviceScrollFlags(rawValue: 1 << 2)

    // Bit tests for the RT thread: `@inlinable` and free of generic OptionSet code, so the compiler's
    // no-lock check can prove them.
    @inlinable public var isSmooth: Bool { rawValue & 0b001 != 0 }
    @inlinable public var reversesVertical: Bool { rawValue & 0b010 != 0 }
    @inlinable public var reversesHorizontal: Bool { rawValue & 0b100 != 0 }

    public init(_ settings: DeviceScrollSettings) {
        var flags: DeviceScrollFlags = []
        if settings.smoothScrolling { flags.insert(.smooth) }
        if settings.reverseVertical { flags.insert(.reverseVertical) }
        if settings.reverseHorizontal { flags.insert(.reverseHorizontal) }
        self = flags
    }
}

/// Everything the main thread hands the RT thread in one go. Built off the RT thread.
public struct RuntimeConfig: Equatable, Sendable {
    /// When true, the tap leaves every event untouched.
    public var passThrough: Bool
    public var scroll: ScrollParameters
    /// Flags for mice without a rule of their own (and for when the sender is unknown).
    public var defaultFlags: DeviceScrollFlags
    /// Per-device rules, keyed by the HID event-service registry IDs of each mouse.
    public var deviceRules: [(senderID: UInt64, flags: DeviceScrollFlags)]

    public init(passThrough: Bool, scroll: ScrollParameters = .natural, defaultFlags: DeviceScrollFlags = [.smooth], deviceRules: [(senderID: UInt64, flags: DeviceScrollFlags)] = []) {
        self.passThrough = passThrough
        self.scroll = scroll
        self.defaultFlags = defaultFlags
        self.deviceRules = deviceRules
    }

    public static func == (a: RuntimeConfig, b: RuntimeConfig) -> Bool {
        a.passThrough == b.passThrough && a.scroll == b.scroll && a.defaultFlags == b.defaultFlags
            && a.deviceRules.map(\.senderID) == b.deviceRules.map(\.senderID)
            && a.deviceRules.map(\.flags) == b.deviceRules.map(\.flags)
    }
}

/// The read-only settings the real-time thread works from.
///
/// The main thread builds a new snapshot whenever settings, the frontmost app or the connected
/// devices change, and publishes it to the RT thread. The RT thread only ever reads it. Everything in
/// it is a plain value or a fixed table allocated here, so reading it never allocates. The main thread
/// owns and frees snapshots (upgrade 4).
public final class RuntimeSnapshot: @unchecked Sendable {
    /// Increases by one with every published snapshot. The RT thread acknowledges the
    /// generation it has adopted, which tells the main thread when older snapshots can be freed.
    public let generation: UInt64
    public let passThrough: Bool
    public let scroll: ScrollParameters
    public let defaultFlags: DeviceScrollFlags
    /// True when any rule differs from the default, so the RT thread has to look up the sender.
    public let needsSenderLookup: Bool

    @usableFromInline let senderIDs: UnsafeMutablePointer<UInt64>
    @usableFromInline let flags: UnsafeMutablePointer<UInt8>
    public let ruleCount: Int

    public init(generation: UInt64, config: RuntimeConfig) {
        self.generation = generation
        passThrough = config.passThrough
        scroll = config.scroll
        defaultFlags = config.defaultFlags
        ruleCount = config.deviceRules.count
        senderIDs = .allocate(capacity: max(ruleCount, 1))
        flags = .allocate(capacity: max(ruleCount, 1))
        for (i, rule) in config.deviceRules.enumerated() {
            senderIDs[i] = rule.senderID
            flags[i] = rule.flags.rawValue
        }
        needsSenderLookup = config.deviceRules.contains { $0.flags != config.defaultFlags }
    }

    /// Convenience for the M0-style pass-through snapshot.
    public convenience init(generation: UInt64, passThrough: Bool) {
        self.init(generation: generation, config: RuntimeConfig(passThrough: passThrough))
    }

    deinit {
        senderIDs.deallocate()
        flags.deallocate()
    }

    /// Flags for the device whose event service sent the event. RT-safe: a linear scan of a small table.
    /// `@inlinable` so the RT thread's compile-time no-lock check can see inside it.
    @inlinable
    public func flags(forSender sender: UInt64) -> DeviceScrollFlags {
        guard sender != 0 else { return defaultFlags }
        var i = 0
        while i < ruleCount {
            if senderIDs[i] == sender { return DeviceScrollFlags(rawValue: flags[i]) }
            i += 1
        }
        return defaultFlags
    }
}
