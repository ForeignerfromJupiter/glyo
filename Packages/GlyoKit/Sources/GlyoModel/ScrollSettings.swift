/// Scroll feel presets (PRD F2).
public enum ScrollPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case precise
    case natural
    case fast
    /// Easing without momentum. Settings files keep the name it had until 1.0.4, so they work in both directions.
    case noGlide = "mosLike"

    public var id: Self { self }

    public var displayName: String {
        switch self {
        case .precise: "Precise"
        case .natural: "Natural"
        case .fast: "Fast"
        case .noGlide: "No glide"
        }
    }

    public var summary: String {
        switch self {
        case .precise: "Short, exact steps with a brief glide."
        case .natural: "Feels like a trackpad: smooth steps and a natural glide."
        case .fast: "Covers long pages quickly, with a long glide."
        case .noGlide: "Smooth steps that stop as soon as you do."
        }
    }

    /// The preset's starting values. The user can then fine-tune them with sliders.
    public var defaults: ScrollTuning {
        switch self {
        case .precise: ScrollTuning(speed: 0.55, acceleration: 0.6, glide: 0.55, momentum: true)
        case .natural: ScrollTuning(speed: 1.0, acceleration: 1.0, glide: 1.0, momentum: true)
        case .fast: ScrollTuning(speed: 1.4, acceleration: 1.6, glide: 1.35, momentum: true)
        case .noGlide: ScrollTuning(speed: 1.0, acceleration: 0.8, glide: 0, momentum: false)
        }
    }
}

/// The editable curve: three multipliers on top of the base physics (1.0 = Natural).
public struct ScrollTuning: Codable, Equatable, Sendable {
    /// Distance of one slow tick (0.25...2).
    public var speed: Double
    /// How much faster spinning increases the distance per tick (0...3).
    public var acceleration: Double
    /// How long momentum glides after you stop (0...2).
    public var glide: Double
    /// False = stop as soon as the eased step finishes.
    public var momentum: Bool

    public init(speed: Double, acceleration: Double, glide: Double, momentum: Bool) {
        self.speed = speed
        self.acceleration = acceleration
        self.glide = glide
        self.momentum = momentum
    }

    public static let speedRange = 0.25...2.0
    public static let accelerationRange = 0.0...3.0
    public static let glideRange = 0.0...2.0

    public func clamped() -> ScrollTuning {
        ScrollTuning(
            speed: min(max(speed, Self.speedRange.lowerBound), Self.speedRange.upperBound),
            acceleration: min(max(acceleration, Self.accelerationRange.lowerBound), Self.accelerationRange.upperBound),
            glide: min(max(glide, Self.glideRange.lowerBound), Self.glideRange.upperBound),
            momentum: momentum
        )
    }
}

/// How a glide slows down after you stop turning the wheel. Applies to every preset that glides.
public enum GlideCurve: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Glyo's original: loses speed at one steady rate, with a long, soft tail.
    case classic
    /// Measured from Apple's trackpad (Dec 23): a fast glide holds its speed, a slow one settles quickly.
    case trackpad

    public var id: Self { self }

    public var displayName: String {
        switch self {
        case .classic: "Classic"
        case .trackpad: "Trackpad"
        }
    }

    public var summary: String {
        switch self {
        case .classic: "A long, soft slow-down that drifts to a stop."
        case .trackpad: "Slows down like Apple's trackpad: carries on when fast, settles quickly when slow."
        }
    }
}

/// The physics numbers the RT thread uses. It's a plain value type, so reading it never allocates.
public struct ScrollParameters: Equatable, Sendable {
    /// Points moved by one slow tick.
    public var baseDistance: Double
    /// Distance per tick grows by this fraction for every tick per second above `accelerationStartRate`.
    public var accelerationPerTickRate: Double
    public var accelerationStartRate: Double
    /// Upper limit on distance per tick, as a multiple of `baseDistance`.
    public var maxDistanceMultiple: Double
    /// How quickly a tick's distance is played out while the wheel is turning (seconds, exponential).
    public var easingTime: Double
    /// Momentum decay time constant (seconds). Distance glided = start velocity × this (more with `momentumGrowth`).
    public var momentumTime: Double
    /// Added to `momentumTime` for every point/second above `momentumGrowthStart`: a faster glide loses its speed
    /// more slowly. 0 = the same time constant at every speed (the classic curve).
    public var momentumGrowth = 0.0
    public var momentumGrowthStart = 0.0
    /// Momentum only starts above this speed (points/second). Slow, precise scrolling never glides.
    public var momentumMinimumVelocity: Double
    /// Momentum ends below this speed.
    public var momentumStopVelocity: Double
    /// Free-spin flicks (MagSpeed wheels) glide this many times longer (not faster).
    public var flickBoost: Double
    /// Top scroll speed (points/second), in the touch phase and at the start of a glide. A hard
    /// trackpad flick peaks at roughly this speed, so a spinning wheel never outruns one.
    public var maxVelocity: Double
    /// A tick interval below this counts toward free-spin detection (seconds).
    public var freeSpinInterval: Double
    /// Consecutive fast ticks needed to call it a free spin.
    public var freeSpinTicks: Int
    public var momentumEnabled: Bool

    /// Natural: the reference preset, with the classic glide (one time constant, chosen by feel in M2).
    /// `useTrackpadGlide` swaps in the curve measured from a real trackpad.
    public static let natural = ScrollParameters(
        baseDistance: 38, accelerationPerTickRate: 0.045, accelerationStartRate: 8, maxDistanceMultiple: 7,
        easingTime: 0.07, momentumTime: 0.42, momentumMinimumVelocity: 450, momentumStopVelocity: 12,
        flickBoost: 1.6, maxVelocity: 7000, freeSpinInterval: 0.014, freeSpinTicks: 6, momentumEnabled: true
    )

    /// Applies the user's tuning to the Natural base.
    public static func from(_ tuning: ScrollTuning, glideCurve: GlideCurve = .classic) -> ScrollParameters {
        let t = tuning.clamped()
        var p = natural
        if glideCurve == .trackpad { p.useTrackpadGlide() }
        p.baseDistance = natural.baseDistance * t.speed
        p.maxVelocity = natural.maxVelocity * t.speed
        p.accelerationPerTickRate = natural.accelerationPerTickRate * t.acceleration
        p.momentumTime *= t.glide
        p.momentumGrowth *= t.glide
        p.momentumEnabled = t.momentum && t.glide > 0.05
        if !p.momentumEnabled {
            // No glide: a slightly longer ease so steps still feel smooth without a glide.
            p.easingTime = 0.11
        }
        return p
    }

    /// Apple's trackpad glide, measured from ten glides Ashik recorded on Dec 4 (`TrackpadGlideTests`). Gentle and
    /// hard flicks all follow this one curve; the strength of the flick only decides where on it the glide starts.
    /// It matches the recordings to about 1 point per event; the classic curve is about 11 points off.
    mutating func useTrackpadGlide() {
        momentumTime = 0.19
        momentumGrowthStart = 2500
        momentumGrowth = 2.6e-5
        momentumStopVelocity = 200
    }

    /// The decay time constant at `speed` (points/second).
    @inlinable
    public func glideTime(atSpeed speed: Double) -> Double {
        momentumTime + momentumGrowth * max(0, speed - momentumGrowthStart)
    }

    /// Distance covered while a glide slows from `speed` to a standstill: the exact integral of `glideTime`.
    @inlinable
    public func glideDistance(fromSpeed speed: Double) -> Double {
        let above = max(0, speed - momentumGrowthStart)
        return momentumTime * speed + momentumGrowth * above * above / 2
    }

    /// Distance for one tick at the given tick rate (ticks per second): the acceleration curve.
    /// Capped so that distance × rate never exceeds `maxVelocity`.
    @inlinable
    public func distancePerTick(atRate rate: Double) -> Double {
        let extra = max(0, rate - accelerationStartRate) * accelerationPerTickRate
        let curve = baseDistance * min(1 + extra, maxDistanceMultiple)
        guard rate > 0 else { return curve }
        return max(min(curve, maxVelocity / rate), min(baseDistance, curve))
    }
}

/// Per-device scroll options (PRD F2: reverse per axis, per device).
public struct DeviceScrollSettings: Codable, Equatable, Sendable {
    public var smoothScrolling: Bool
    public var reverseVertical: Bool
    public var reverseHorizontal: Bool
    /// Logitech hardware settings (M4). Nil until the user changes one.
    public var logitech: LogitechSettings?
    /// The user's own name for this mouse (M5). Nil = the name Glyo found.
    public var nickname: String?
    /// Who makes a mouse you taught Glyo, when it's not what was written down in setup (Jan 2027).
    public var maker: String?
    /// Pointer speed and acceleration (Dec 4). Nil until the user changes them.
    public var pointer: PointerSettings?

    public init(smoothScrolling: Bool = true, reverseVertical: Bool = false, reverseHorizontal: Bool = false,
                logitech: LogitechSettings? = nil, nickname: String? = nil, maker: String? = nil, pointer: PointerSettings? = nil) {
        self.smoothScrolling = smoothScrolling
        self.reverseVertical = reverseVertical
        self.reverseHorizontal = reverseHorizontal
        self.logitech = logitech
        self.nickname = nickname
        self.maker = maker
        self.pointer = pointer
    }

    public static let `default` = DeviceScrollSettings()
}

/// Everything the user sets that Glyo saves. In M2 that's scrolling; it grows each milestone, and in M6
/// the Profiles module takes it over (global, app, device and display layers).
public struct GlyoSettings: Codable, Equatable, Sendable {
    public struct Scrolling: Codable, Equatable, Sendable {
        public var preset: ScrollPreset
        public var tuning: ScrollTuning
        public var modifiers: ScrollModifiers
        /// How glides slow down. Kept when the preset changes.
        public var glideCurve: GlideCurve

        public init(preset: ScrollPreset = .natural, tuning: ScrollTuning? = nil, modifiers: ScrollModifiers = ScrollModifiers(),
                    glideCurve: GlideCurve = .classic) {
            self.preset = preset
            self.tuning = tuning ?? preset.defaults
            self.modifiers = modifiers
            self.glideCurve = glideCurve
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            preset = try c.decode(ScrollPreset.self, forKey: .preset)
            // Out-of-range numbers (a hand-edited or damaged file, or a shared profile) would crash the sliders.
            tuning = try c.decode(ScrollTuning.self, forKey: .tuning).clamped()
            modifiers = try c.decodeIfPresent(ScrollModifiers.self, forKey: .modifiers) ?? ScrollModifiers()
            glideCurve = try c.decodeIfPresent(GlideCurve.self, forKey: .glideCurve) ?? .classic
        }

        /// What the scroll engine runs with.
        public var parameters: ScrollParameters { .from(tuning, glideCurve: glideCurve) }

        /// Picks a preset: its own speed, acceleration and glide length. The held keys and glide curve stay as they are.
        public mutating func choose(_ preset: ScrollPreset) {
            self.preset = preset
            tuning = preset.defaults
        }

        /// True when the sliders still match the preset's own values.
        public var matchesPreset: Bool { tuning == preset.defaults }
    }

    /// 2 (M6): adds profiles and the action ring. Version 1 files load unchanged as the global settings.
    public static let currentVersion = 2

    public var version: Int
    public var scrolling: Scrolling
    /// Per-device overrides, keyed by `PointingDevice.id`. A device without an entry uses the defaults.
    public var devices: [String: DeviceScrollSettings]
    /// Button triggers by button number (M3). Per-device and per-app layers arrive with Profiles in M6.
    public var buttons: [ButtonBinding]
    public var chords: [ChordBinding]
    /// What a diverted thumb wheel does (PRD F3). Nil = scroll horizontally, which needs no divert.
    public var thumbWheel: WheelLayer?
    /// Unknown mice whose setup the user cancelled: setup doesn't open by itself for them again (M5).
    public var setupDeclined: Set<String> = []
    /// Mice turned off by clicking them in the menu (Dec 31). `MouseSwitch` has the rules.
    public var offMice: Set<String> = []
    /// App, mouse and display profiles (M6). The settings above are the global profile.
    public var profiles: [Profile] = []
    /// The global action ring (M6). App profiles can have their own.
    public var ring: ActionRingConfig = .default
    /// With a video in front (YouTube, Netflix, IINA…), the horizontal wheel seeks with ← and → (Nov 13, Ashik's ask).
    public var mediaSeek: Bool = true
    /// With the pointer over a video player, the vertical wheel turns the volume (Nov 17, Ashik's ask).
    public var mediaVolume: Bool = true
    /// Scrolling a page keeps going when a video slides under the pointer, until a short pause (Dec 24, Ashik's ask).
    public var mediaVolumeWaits: Bool = true
    /// How the pointer looks, on the whole Mac (Jan 1).
    public var pointerLook = PointerLook()

    public init(scrolling: Scrolling = Scrolling(), devices: [String: DeviceScrollSettings] = [:],
                buttons: [ButtonBinding] = [], chords: [ChordBinding] = [], thumbWheel: WheelLayer? = nil) {
        version = Self.currentVersion
        self.scrolling = scrolling
        self.devices = devices
        self.buttons = buttons
        self.chords = chords
        self.thumbWheel = thumbWheel
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Older versions decode with defaults for what they didn't have, then count as the current version.
        _ = try c.decodeIfPresent(Int.self, forKey: .version)
        version = Self.currentVersion
        scrolling = try c.decodeIfPresent(Scrolling.self, forKey: .scrolling) ?? Scrolling()
        devices = try c.decodeIfPresent([String: DeviceScrollSettings].self, forKey: .devices) ?? [:]
        buttons = try c.decodeIfPresent([ButtonBinding].self, forKey: .buttons) ?? []
        chords = try c.decodeIfPresent([ChordBinding].self, forKey: .chords) ?? []
        thumbWheel = try c.decodeIfPresent(WheelLayer.self, forKey: .thumbWheel)
        setupDeclined = try c.decodeIfPresent(Set<String>.self, forKey: .setupDeclined) ?? []
        offMice = try c.decodeIfPresent(Set<String>.self, forKey: .offMice) ?? []
        profiles = try c.decodeIfPresent([Profile].self, forKey: .profiles) ?? []
        ring = try c.decodeIfPresent(ActionRingConfig.self, forKey: .ring)?.upgradingEarlierDefault ?? .default
        mediaSeek = try c.decodeIfPresent(Bool.self, forKey: .mediaSeek) ?? true
        mediaVolume = try c.decodeIfPresent(Bool.self, forKey: .mediaVolume) ?? true
        mediaVolumeWaits = try c.decodeIfPresent(Bool.self, forKey: .mediaVolumeWaits) ?? true
        pointerLook = try c.decodeIfPresent(PointerLook.self, forKey: .pointerLook) ?? PointerLook()
    }

    /// These settings with one glide curve everywhere: in the global scrolling and in every profile that has its own.
    public func withGlideCurve(_ curve: GlideCurve) -> GlyoSettings {
        var s = self
        s.scrolling.glideCurve = curve
        for i in s.profiles.indices { s.profiles[i].overrides.scrolling?.glideCurve = curve }
        return s
    }

    /// Logitech settings for one mouse (empty if never changed).
    public func logitech(for id: String) -> LogitechSettings {
        devices[id]?.logitech ?? LogitechSettings()
    }

    /// Pointer settings for one mouse (empty if never changed: System Settings decides).
    public func pointer(for id: String) -> PointerSettings {
        devices[id]?.pointer ?? PointerSettings()
    }

    public func binding(for button: Int) -> ButtonBinding {
        buttons.first { $0.button == button } ?? ButtonBinding(button: button)
    }

    public func deviceSettings(for id: String) -> DeviceScrollSettings {
        devices[id] ?? .default
    }

    /// Builds what the RT thread needs. `devices` pairs each connected mouse's ID with its event-service IDs.
    ///
    /// `keyButtons` lists, per mouse, the buttons that send keystrokes (learned in setup). Only those with
    /// something bound are handed to the RT thread; every other keystroke passes through untouched.
    public func runtimeConfig(devices connected: [(id: String, senderIDs: [UInt64])], passThrough: Bool = false,
                              keyButtons: [(senderIDs: [UInt64], keyCode: Int, button: Int)] = []) -> RuntimeConfig {
        var pool = ActionPool()
        return runtimeConfig(devices: connected, passThrough: passThrough, keyButtons: keyButtons, actionPool: &pool)
    }

    /// Like `runtimeConfig(devices:passThrough:keyButtons:)`, numbering actions in a shared pool so several
    /// configs (profile variants) agree on what action N is. The returned config's `actions` and `rings` are the pool so far.
    public func runtimeConfig(devices connected: [(id: String, senderIDs: [UInt64])], passThrough: Bool,
                              keyButtons: [(senderIDs: [UInt64], keyCode: Int, button: Int)],
                              actionPool pool: inout ActionPool) -> RuntimeConfig {
        let defaultFlags = DeviceScrollFlags(DeviceScrollSettings.default)
        var rules: [(senderID: UInt64, flags: DeviceScrollFlags)] = []
        var seen = Set<UInt64>()
        for device in connected {
            let flags = DeviceScrollFlags(deviceSettings(for: device.id))
            for sender in device.senderIDs where seen.insert(sender).inserted {
                rules.append((sender, flags))
            }
        }
        // Actions get numbers 1...N in first-use order; the RT thread only ever sees the numbers.
        func number(_ action: GlyoAction?) -> UInt16 {
            guard let action else { return 0 }
            return pool.number(action, ring: ring)
        }
        var table = [ButtonTriggers](repeating: ButtonTriggers(), count: RuntimeSnapshot.buttonCount)
        for binding in buttons where binding.button >= 2 && binding.button < RuntimeSnapshot.buttonCount {
            var t = ButtonTriggers()
            t.click = number(binding.click)
            t.doubleClick = number(binding.doubleClick)
            t.hold = number(binding.hold)
            t.dragUp = number(binding.dragUp)
            t.dragDown = number(binding.dragDown)
            t.dragLeft = number(binding.dragLeft)
            t.dragRight = number(binding.dragRight)
            t.dragToPan = binding.dragToPan
            t.wheelLayer = binding.wheelLayer?.code ?? 0
            t.keepsClickWhenMoved = binding.button >= 3 || binding.click == .actionRing
            table[binding.button] = t
        }
        let chordTable: [(a: UInt8, b: UInt8, action: UInt16)] = chords.compactMap { chord in
            let pair = chord.buttons.sorted()
            guard pair.count == 2, pair[0] >= 2, pair[1] < RuntimeSnapshot.buttonCount else { return nil }
            return (UInt8(pair[0]), UInt8(pair[1]), number(chord.action))
        }
        // A chord's buttons must be handled by Glyo, even if they have nothing else bound.
        for chord in chordTable {
            table[Int(chord.a)].chordMember = true
            table[Int(chord.b)].chordMember = true
        }
        var config = RuntimeConfig(
            passThrough: passThrough,
            scroll: scrolling.parameters,
            defaultFlags: defaultFlags,
            deviceRules: rules,
            buttons: table,
            chords: chordTable,
            precisionMask: scrolling.modifiers.precision?.flag ?? 0,
            turboMask: scrolling.modifiers.turbo?.flag ?? 0,
            horizontalMask: scrolling.modifiers.horizontal?.flag ?? 0,
            thumbWheelLayer: thumbWheel?.code ?? 0,
            keyButtons: keyButtons.flatMap { k -> [(sender: UInt64, keyCode: UInt16, button: UInt8)] in
                let bound = !binding(for: k.button).isEmpty || chords.contains { $0.buttons.contains(k.button) }
                guard bound, VirtualButton.isVirtual(k.button), (0...127).contains(k.keyCode) else { return [] }
                return k.senderIDs.map { (sender: $0, keyCode: UInt16(k.keyCode), button: UInt8(k.button)) }
            },
            actions: pool.actions
        )
        config.rings = pool.rings
        return config
    }
}

/// The actions of one or more configs, each with a number. "Open the ring" gets one number per ring, so the press itself
/// says whose ring it opens: the mouse's, the display's, the app's or the one for everywhere.
public struct ActionPool {
    public private(set) var actions: [GlyoAction] = []
    public private(set) var rings: [Int: ActionRingConfig] = [:]

    public init() {}

    mutating func number(_ action: GlyoAction, ring: ActionRingConfig) -> UInt16 {
        let isRing = action == .actionRing
        if let index = actions.indices.first(where: { actions[$0] == action && (!isRing || rings[$0 + 1] == ring) }) { return UInt16(index + 1) }
        actions.append(action)
        if isRing { rings[actions.count] = ring }
        return UInt16(actions.count)
    }
}
