/// Scroll feel presets (PRD F2).
public enum ScrollPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case precise
    case natural
    case fast
    /// Easing without momentum, like the Mos app.
    case mosLike

    public var id: Self { self }

    public var displayName: String {
        switch self {
        case .precise: "Precise"
        case .natural: "Natural"
        case .fast: "Fast"
        case .mosLike: "Mos-like"
        }
    }

    public var summary: String {
        switch self {
        case .precise: "Short, exact steps with a brief glide."
        case .natural: "Feels like a trackpad: smooth steps and a natural glide."
        case .fast: "Covers long pages quickly, with a long glide."
        case .mosLike: "Smooth steps that stop right away, without a glide."
        }
    }

    /// The preset's starting values. The user can then fine-tune them with sliders.
    public var defaults: ScrollTuning {
        switch self {
        case .precise: ScrollTuning(speed: 0.55, acceleration: 0.6, glide: 0.55, momentum: true)
        case .natural: ScrollTuning(speed: 1.0, acceleration: 1.0, glide: 1.0, momentum: true)
        case .fast: ScrollTuning(speed: 1.4, acceleration: 1.6, glide: 1.35, momentum: true)
        case .mosLike: ScrollTuning(speed: 1.0, acceleration: 0.8, glide: 0, momentum: false)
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
    /// Momentum decay time constant (seconds). Distance glided = start velocity × this.
    public var momentumTime: Double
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

    /// Natural: the reference preset. Momentum timing follows Apple's normal scroll deceleration
    /// (about 0.998 per millisecond, so roughly a 0.5 s time constant), scaled to feel right for
    /// wheel input. Calibrated against Ashik's trackpad recordings during M2.
    public static let natural = ScrollParameters(
        baseDistance: 38, accelerationPerTickRate: 0.045, accelerationStartRate: 8, maxDistanceMultiple: 7,
        easingTime: 0.07, momentumTime: 0.42, momentumMinimumVelocity: 450, momentumStopVelocity: 12,
        flickBoost: 1.6, maxVelocity: 7000, freeSpinInterval: 0.014, freeSpinTicks: 6, momentumEnabled: true
    )

    /// Applies the user's tuning to the Natural base.
    public static func from(_ tuning: ScrollTuning) -> ScrollParameters {
        let t = tuning.clamped()
        var p = natural
        p.baseDistance = natural.baseDistance * t.speed
        p.maxVelocity = natural.maxVelocity * t.speed
        p.accelerationPerTickRate = natural.accelerationPerTickRate * t.acceleration
        p.momentumTime = natural.momentumTime * t.glide
        p.momentumEnabled = t.momentum && t.glide > 0.05
        if !p.momentumEnabled {
            // Mos-like: a slightly longer ease so steps still feel smooth without a glide.
            p.easingTime = 0.11
        }
        return p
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

    public init(smoothScrolling: Bool = true, reverseVertical: Bool = false, reverseHorizontal: Bool = false) {
        self.smoothScrolling = smoothScrolling
        self.reverseVertical = reverseVertical
        self.reverseHorizontal = reverseHorizontal
    }

    public static let `default` = DeviceScrollSettings()
}

/// Everything the user sets that Glide saves. In M2 that's scrolling; it grows each milestone, and in M6
/// the Profiles module takes it over (global, app, device and display layers).
public struct GlideSettings: Codable, Equatable, Sendable {
    public struct Scrolling: Codable, Equatable, Sendable {
        public var preset: ScrollPreset
        public var tuning: ScrollTuning

        public init(preset: ScrollPreset = .natural, tuning: ScrollTuning? = nil) {
            self.preset = preset
            self.tuning = tuning ?? preset.defaults
        }

        /// True when the sliders still match the preset's own values.
        public var matchesPreset: Bool { tuning == preset.defaults }
    }

    public static let currentVersion = 1

    public var version: Int
    public var scrolling: Scrolling
    /// Per-device overrides, keyed by `PointingDevice.id`. A device without an entry uses the defaults.
    public var devices: [String: DeviceScrollSettings]

    public init(scrolling: Scrolling = Scrolling(), devices: [String: DeviceScrollSettings] = [:]) {
        version = Self.currentVersion
        self.scrolling = scrolling
        self.devices = devices
    }

    public func deviceSettings(for id: String) -> DeviceScrollSettings {
        devices[id] ?? .default
    }

    /// Builds what the RT thread needs. `devices` pairs each connected mouse's ID with its event-service IDs.
    public func runtimeConfig(devices connected: [(id: String, senderIDs: [UInt64])], passThrough: Bool = false) -> RuntimeConfig {
        let defaultFlags = DeviceScrollFlags(DeviceScrollSettings.default)
        var rules: [(senderID: UInt64, flags: DeviceScrollFlags)] = []
        var seen = Set<UInt64>()
        for device in connected {
            let flags = DeviceScrollFlags(deviceSettings(for: device.id))
            for sender in device.senderIDs where seen.insert(sender).inserted {
                rules.append((sender, flags))
            }
        }
        return RuntimeConfig(
            passThrough: passThrough,
            scroll: ScrollParameters.from(scrolling.tuning),
            defaultFlags: defaultFlags,
            deviceRules: rules
        )
    }
}
