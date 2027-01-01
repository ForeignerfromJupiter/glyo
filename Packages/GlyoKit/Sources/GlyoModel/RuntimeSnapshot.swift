// GlyoModel: shared value types every module can use.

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

/// Settings that differ by mouse or display within one app (M6 profiles). The RT thread picks one per event:
/// the mouse by its sender ID, the display by the event's location. Slot 0 on each axis means "any other".
public struct RuntimeVariants: Equatable, Sendable {
    public struct Sender: Equatable, Sendable {
        public var senderID: UInt64
        public var slot: UInt8
        public init(senderID: UInt64, slot: UInt8) { self.senderID = senderID; self.slot = slot }
    }

    /// A display's bounds in global (top-left origin) coordinates, as CGDisplayBounds reports them.
    public struct Display: Equatable, Sendable {
        public var x, y, width, height: Double
        public var slot: UInt8
        public init(x: Double, y: Double, width: Double, height: Double, slot: UInt8) {
            self.x = x; self.y = y; self.width = width; self.height = height; self.slot = slot
        }
    }

    public static let maxVariants = 8
    public static let maxSenders = 128
    public static let maxDisplays = 4

    /// 1 + the number of mice with a profile of their own.
    public var deviceSlots: Int
    /// 1 + the number of displays with a profile of their own.
    public var displaySlots: Int
    /// One config per (device slot, display slot), index `device * displaySlots + display`. Index 0 is the
    /// "any mouse, any display" case and must equal the owning config's own settings.
    public var configs: [RuntimeConfig]
    public var senders: [Sender]
    public var displays: [Display]

    public init(deviceSlots: Int, displaySlots: Int, configs: [RuntimeConfig], senders: [Sender], displays: [Display]) {
        self.deviceSlots = deviceSlots
        self.displaySlots = displaySlots
        self.configs = configs
        self.senders = senders
        self.displays = displays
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
    /// `WheelLayer.code` for a mouse's own horizontal wheel (tilt wheel, or a thumb wheel Glyo hasn't diverted),
    /// 0 = scroll horizontally. Set to seek while a video is in front.
    public var horizontalWheelLayer: UInt8 = 0
    /// Mouse buttons that send keystrokes (M5): from this sender, this key code means this (virtual) button.
    public var keyButtons: [(sender: UInt64, keyCode: UInt16, button: UInt8)] = []
    /// Action number N is `actions[N - 1]`. Only the main thread reads this.
    public var actions: [GlyoAction]
    /// The ring each "open the ring" opens, by its action number. Only the main thread reads this too.
    public var rings: [Int: ActionRingConfig] = [:]
    /// Per-mouse and per-display variants (M6). Nil when no mouse or display has a profile.
    public var variants: RuntimeVariants?

    public init(passThrough: Bool, scroll: ScrollParameters = .natural, defaultFlags: DeviceScrollFlags = [.smooth],
                deviceRules: [(senderID: UInt64, flags: DeviceScrollFlags)] = [],
                buttons: [ButtonTriggers] = [], chords: [(a: UInt8, b: UInt8, action: UInt16)] = [],
                precisionMask: UInt64 = 0, turboMask: UInt64 = 0, horizontalMask: UInt64 = 0, thumbWheelLayer: UInt8 = 0,
                keyButtons: [(sender: UInt64, keyCode: UInt16, button: UInt8)] = [], actions: [GlyoAction] = []) {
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
            && a.buttons == b.buttons && a.actions == b.actions && a.rings == b.rings
            && a.chords.map { [UInt64($0.a), UInt64($0.b), UInt64($0.action)] } == b.chords.map { [UInt64($0.a), UInt64($0.b), UInt64($0.action)] }
            && a.precisionMask == b.precisionMask && a.turboMask == b.turboMask && a.horizontalMask == b.horizontalMask
            && a.thumbWheelLayer == b.thumbWheelLayer && a.horizontalWheelLayer == b.horizontalWheelLayer
            && a.keyButtons.map { [$0.sender, UInt64($0.keyCode), UInt64($0.button)] } == b.keyButtons.map { [$0.sender, UInt64($0.keyCode), UInt64($0.button)] }
            && a.variants == b.variants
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
    public let horizontalWheelLayer: UInt8
    public static let maxKeyButtons = 64
    @usableFromInline let keyButtonTable: UnsafeMutablePointer<(UInt64, UInt16, UInt8)>
    public let keyButtonCount: Int
    /// Main thread only: action number N is `actions[N - 1]`.
    public let actions: [GlyoAction]

    // Variants (M6): child snapshots for mice and displays with profiles of their own. Owned through `children`;
    // the RT thread reads them through the raw `variantTable` only.
    public let variantDeviceSlots: Int
    public let variantDisplaySlots: Int
    @usableFromInline let variantTable: UnsafeMutablePointer<UnsafeMutableRawPointer?>
    @usableFromInline let variantSenders: UnsafeMutablePointer<(UInt64, UInt8)>
    public let variantSenderCount: Int
    @usableFromInline let variantDisplays: UnsafeMutablePointer<(Double, Double, Double, Double, UInt8)>
    public let variantDisplayCount: Int
    private let children: [RuntimeSnapshot]
    /// True when the RT thread has to pick a variant per event.
    public let hasVariants: Bool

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
        horizontalWheelLayer = config.horizontalWheelLayer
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
        // Variants: index 0 is this snapshot itself; the others are children built from the same generation.
        let v = config.variants
        let deviceSlots = max(1, v?.deviceSlots ?? 1)
        let displaySlots = max(1, v?.displaySlots ?? 1)
        let count = min(deviceSlots * displaySlots, RuntimeVariants.maxVariants)
        var kids: [RuntimeSnapshot] = []
        variantTable = .allocate(capacity: count)
        variantTable.initialize(repeating: nil, count: count)
        if let v {
            for index in 1..<count where index < v.configs.count {
                var child = v.configs[index]
                child.variants = nil
                kids.append(RuntimeSnapshot(generation: generation, config: child))
                variantTable[index] = Unmanaged.passUnretained(kids[kids.count - 1]).toOpaque()
            }
        }
        children = kids
        variantDeviceSlots = count > 1 ? deviceSlots : 1
        variantDisplaySlots = count > 1 ? displaySlots : 1
        let senders = (v?.senders ?? []).prefix(RuntimeVariants.maxSenders)
        variantSenderCount = senders.count
        variantSenders = .allocate(capacity: max(senders.count, 1))
        for (i, s) in senders.enumerated() { variantSenders[i] = (s.senderID, s.slot) }
        let displays = (v?.displays ?? []).prefix(RuntimeVariants.maxDisplays)
        variantDisplayCount = displays.count
        variantDisplays = .allocate(capacity: max(displays.count, 1))
        for (i, d) in displays.enumerated() { variantDisplays[i] = (d.x, d.y, d.width, d.height, d.slot) }
        hasVariants = count > 1
        needsSenderLookup = config.deviceRules.contains { $0.flags != config.defaultFlags } || variantSenderCount > 0
        variantTable[0] = Unmanaged.passUnretained(self).toOpaque()
    }

    /// The snapshot to use for an event from this sender at this location: a child for a mouse or display
    /// with a profile, otherwise this one. RT-safe: fixed tables, no allocation, no retain.
    @inlinable
    public func variant(sender: UInt64, x: Double, y: Double) -> UnsafeMutableRawPointer? {
        var deviceSlot = 0
        if sender != 0 {
            var i = 0
            while i < variantSenderCount {
                let s = variantSenders[i]
                if s.0 == sender { deviceSlot = Int(s.1); break }
                i += 1
            }
        }
        var displaySlot = 0
        var j = 0
        while j < variantDisplayCount {
            let d = variantDisplays[j]
            if x >= d.0, y >= d.1, x < d.0 + d.2, y < d.1 + d.3 { displaySlot = Int(d.4); break }
            j += 1
        }
        let index = deviceSlot * variantDisplaySlots + displaySlot
        guard index > 0, index < variantDeviceSlots * variantDisplaySlots else { return variantTable[0] }
        return variantTable[index] ?? variantTable[0]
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
        variantTable.deallocate()
        variantSenders.deallocate()
        variantDisplays.deallocate()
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
    public func action(_ number: UInt16) -> GlyoAction? {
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
