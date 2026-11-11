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
    /// Triggers per CGMouseButton number (index 0...31). Left (0) and right (1) are never bound.
    public var buttons: [ButtonTriggers]
    /// Chords: two button numbers and an action number.
    public var chords: [(a: UInt8, b: UInt8, action: UInt16)]
    /// Modifier masks (CGEventFlags bits) for the scroll modifier layers, 0 = off.
    public var precisionMask: UInt64
    public var turboMask: UInt64
    public var horizontalMask: UInt64
    /// `WheelLayer.code` for the diverted thumb wheel, 0 = horizontal scrolling.
    public var thumbWheelLayer: UInt8
    /// Mouse buttons that send keystrokes (M5): from this sender, this key code means this (virtual) button.
    public var keyButtons: [(sender: UInt64, keyCode: UInt16, button: UInt8)] = []
    /// Action number N is `actions[N - 1]`. Only the main thread reads this.
    public var actions: [GlideAction]

    public init(passThrough: Bool, scroll: ScrollParameters = .natural, defaultFlags: DeviceScrollFlags = [.smooth],
                deviceRules: [(senderID: UInt64, flags: DeviceScrollFlags)] = [],
                buttons: [ButtonTriggers] = [], chords: [(a: UInt8, b: UInt8, action: UInt16)] = [],
                precisionMask: UInt64 = 0, turboMask: UInt64 = 0, horizontalMask: UInt64 = 0, thumbWheelLayer: UInt8 = 0,
                keyButtons: [(sender: UInt64, keyCode: UInt16, button: UInt8)] = [], actions: [GlideAction] = []) {
        self.thumbWheelLayer = thumbWheelLayer
        self.keyButtons = keyButtons
        self.passThrough = passThrough
        self.scroll = scroll
        self.defaultFlags = defaultFlags
        self.deviceRules = deviceRules
        self.buttons = buttons
        self.chords = chords
        self.precisionMask = precisionMask
        self.turboMask = turboMask
        self.horizontalMask = horizontalMask
        self.actions = actions
    }

    public static func == (a: RuntimeConfig, b: RuntimeConfig) -> Bool {
        a.passThrough == b.passThrough && a.scroll == b.scroll && a.defaultFlags == b.defaultFlags
            && a.deviceRules.map(\.senderID) == b.deviceRules.map(\.senderID)
            && a.deviceRules.map(\.flags) == b.deviceRules.map(\.flags)
            && a.buttons == b.buttons && a.actions == b.actions
            && a.chords.map { [UInt64($0.a), UInt64($0.b), UInt64($0.action)] } == b.chords.map { [UInt64($0.a), UInt64($0.b), UInt64($0.action)] }
            && a.precisionMask == b.precisionMask && a.turboMask == b.turboMask && a.horizontalMask == b.horizontalMask
            && a.thumbWheelLayer == b.thumbWheelLayer
            && a.keyButtons.map { [$0.sender, UInt64($0.keyCode), UInt64($0.button)] } == b.keyButtons.map { [$0.sender, UInt64($0.keyCode), UInt64($0.button)] }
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

    public static let buttonCount = 32
    public static let maxChords = 16
    @usableFromInline let buttonTable: UnsafeMutablePointer<ButtonTriggers>
    @usableFromInline let chordTable: UnsafeMutablePointer<(UInt8, UInt8, UInt16)>
    public let chordCount: Int
    /// True when any button, chord or scroll modifier is set, so the RT thread has work to do for buttons.
    public let hasButtonBindings: Bool
    public let precisionMask: UInt64
    public let turboMask: UInt64
    public let horizontalMask: UInt64
    public let thumbWheelLayer: UInt8
    public static let maxKeyButtons = 64
    @usableFromInline let keyButtonTable: UnsafeMutablePointer<(UInt64, UInt16, UInt8)>
    public let keyButtonCount: Int
    /// Main thread only: action number N is `actions[N - 1]`.
    public let actions: [GlideAction]

    public init(generation: UInt64, config: RuntimeConfig) {
        buttonTable = .allocate(capacity: Self.buttonCount)
        buttonTable.initialize(repeating: ButtonTriggers(), count: Self.buttonCount)
        for (i, triggers) in config.buttons.prefix(Self.buttonCount).enumerated() where i >= 2 {
            buttonTable[i] = triggers
        }
        chordCount = min(config.chords.count, Self.maxChords)
        chordTable = .allocate(capacity: max(chordCount, 1))
        for (i, chord) in config.chords.prefix(chordCount).enumerated() {
            chordTable[i] = (chord.a, chord.b, chord.action)
        }
        precisionMask = config.precisionMask
        turboMask = config.turboMask
        horizontalMask = config.horizontalMask
        thumbWheelLayer = config.thumbWheelLayer
        keyButtonCount = min(config.keyButtons.count, Self.maxKeyButtons)
        keyButtonTable = .allocate(capacity: max(keyButtonCount, 1))
        for (i, k) in config.keyButtons.prefix(keyButtonCount).enumerated() { keyButtonTable[i] = (k.sender, k.keyCode, k.button) }
        actions = config.actions
        hasButtonBindings = config.buttons.contains { $0.isBound } || chordCount > 0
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
        buttonTable.deallocate()
        chordTable.deallocate()
        keyButtonTable.deallocate()
    }

    /// The virtual button a keystroke from this sender stands for, or 0. RT-safe.
    @inlinable
    public func keyButton(sender: UInt64, keyCode: UInt16) -> UInt8 {
        var i = 0
        while i < keyButtonCount {
            let k = keyButtonTable[i]
            if k.0 == sender && k.1 == keyCode { return k.2 }
            i += 1
        }
        return 0
    }

    /// Triggers for a CGMouseButton number. RT-safe.
    @inlinable
    public func triggers(forButton button: Int64) -> ButtonTriggers {
        guard button >= 2, button < Int64(RuntimeSnapshot.buttonCount) else { return ButtonTriggers() }
        return buttonTable[Int(button)]
    }

    /// Chord action for two buttons pressed together, or 0. RT-safe.
    @inlinable
    public func chordAction(_ a: UInt8, _ b: UInt8) -> UInt16 {
        var i = 0
        while i < chordCount {
            let chord = chordTable[i]
            if (chord.0 == a && chord.1 == b) || (chord.0 == b && chord.1 == a) { return chord.2 }
            i += 1
        }
        return 0
    }

    /// Main thread: the action for an action number.
    public func action(_ number: UInt16) -> GlideAction? {
        let index = Int(number) - 1
        return actions.indices.contains(index) ? actions[index] : nil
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
