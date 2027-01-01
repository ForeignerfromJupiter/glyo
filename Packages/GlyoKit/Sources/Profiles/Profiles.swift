// Profiles (PRD F7): which profiles apply where, and the settings they add up to.
// Pure: no OS calls, so everything here is unit-tested with plain values.
import Foundation
import GlyoModel

/// Where Glyo is right now, as far as profiles care.
public struct ProfileContext: Hashable, Sendable {
    /// Bundle ID of the frontmost app.
    public var app: String?
    /// `PointingDevice.id` of the mouse in use.
    public var device: String?
    /// UUID of the display the pointer is on.
    public var display: String?

    public init(app: String? = nil, device: String? = nil, display: String? = nil) {
        self.app = app
        self.device = device
        self.display = display
    }
}

/// Settings after every matching profile is applied.
public struct ResolvedSettings: Equatable, Sendable {
    /// The global settings with the matching profiles' changes laid over them.
    public var settings: GlyoSettings
    /// The app's or the display's profile turns Glyo off here. Whether one mouse is off is for `MouseSwitch` alone, which
    /// also counts that mouse's profile, so the menu, the window and the event tap can't disagree.
    public var glyoOff: Bool
    /// The ring to open: the most specific profile's own ring, or the global one.
    public var ring: ActionRingConfig
    /// The profiles that applied, least specific first.
    public var applied: [Profile]
}

public enum ProfileResolver {
    /// Profiles are laid over the global settings in this order, so the most specific one wins.
    public static let order: [ProfileMatch.Kind] = [.app, .device, .display]

    /// The profiles that apply here, least specific first. Within one kind the first profile in the list wins,
    /// so a settings file with two profiles for the same app behaves predictably.
    public static func matching(_ settings: GlyoSettings, _ context: ProfileContext) -> [Profile] {
        order.compactMap { kind in
            let id: String? = switch kind {
            case .app: context.app
            case .device: context.device
            case .display: context.display
            }
            return settings.profiles.first { $0.match.kind == kind && $0.match.matches(id) }
        }
    }

    public static func resolve(_ settings: GlyoSettings, _ context: ProfileContext) -> ResolvedSettings {
        let applied = matching(settings, context)
        var result = settings
        var ring = settings.ring
        for profile in applied {
            apply(profile.overrides, to: &result)
            if let own = profile.ring { ring = own }
        }
        return ResolvedSettings(settings: result, glyoOff: applied.contains { $0.glyoOff && $0.match.kind != .device }, ring: ring, applied: applied)
    }

    /// Lays one profile's changes over settings, field by field.
    public static func apply(_ overrides: ProfileOverrides, to settings: inout GlyoSettings) {
        if let scrolling = overrides.scrolling { settings.scrolling = scrolling }
        for binding in overrides.buttons {
            settings.buttons.removeAll { $0.button == binding.button }
            if !binding.isEmpty { settings.buttons.append(binding) }
        }
        settings.buttons.sort { $0.button < $1.button }
        if let chords = overrides.chords { settings.chords = chords }
        if let thumb = overrides.thumbWheel { settings.thumbWheel = thumb.layer }
    }

    /// The distinct device and display situations worth compiling for one app: every mouse and display that
    /// has a profile of its own, plus "anything else". The RT thread picks between these per event.
    public static func variantKeys(_ settings: GlyoSettings, app: String?, devices: [String], displays: [String]) -> [ProfileContext] {
        let profiledDevices = devices.filter { id in settings.profiles.contains { $0.match.kind == .device && $0.match.matches(id) } }
        let profiledDisplays = displays.filter { id in settings.profiles.contains { $0.match.kind == .display && $0.match.matches(id) } }
        var keys: [ProfileContext] = []
        for device in [nil] + profiledDevices.map(Optional.some) {
            for display in [nil] + profiledDisplays.map(Optional.some) {
                keys.append(ProfileContext(app: app, device: device, display: display))
            }
        }
        return keys
    }
}

/// Identifies this module; kept for the wiring test.
public enum ProfilesModule {
    public static let name = "Profiles"
}

/// Turns settings plus profiles into what the RT thread runs, for the frontmost app: one config for "any mouse,
/// any display", plus variants for each mouse and display with a profile of its own, and one for the mice that are off.
public enum ProfileCompiler {
    public struct DisplayInfo: Equatable, Sendable {
        public var uuid: String
        /// Global bounds (top-left origin), as CGDisplayBounds reports them.
        public var x, y, width, height: Double
        public init(uuid: String, x: Double, y: Double, width: Double, height: Double) {
            self.uuid = uuid; self.x = x; self.y = y; self.width = width; self.height = height
        }
    }

    /// - Parameter off: mice Glyo leaves alone (`MouseSwitch.offNow`).
    public static func compile(_ settings: GlyoSettings, app: String?, off: Set<String> = [],
                               devices: [(id: String, senderIDs: [UInt64])], displays: [DisplayInfo],
                               passThrough: Bool = false, mediaContext: Bool = false, browseRows: Bool = false,
                               keyButtons: [(senderIDs: [UInt64], keyCode: Int, button: Int)] = []) -> RuntimeConfig {
        func hasProfile(_ kind: ProfileMatch.Kind, _ id: String) -> Bool {
            settings.profiles.contains { $0.match.kind == kind && $0.match.matches(id) }
        }
        // Keep the grid within the RT thread's fixed table: up to 3 displays, then as many mice as still fit.
        let profiledDisplays = Array(displays.filter { hasProfile(.display, $0.uuid) }.prefix(RuntimeVariants.maxDisplays - 1))
        let displaySlots = 1 + profiledDisplays.count
        // Every mouse that's off can share one slot: nothing happens there. It comes first, so it always fits.
        let offDevices = devices.filter { off.contains($0.id) }
        let offSenders = Set(offDevices.flatMap(\.senderIDs))
        let offSlots = offSenders.isEmpty ? 0 : 1
        let maxDevices = RuntimeVariants.maxVariants / displaySlots - 1 - offSlots
        let profiledDevices = Array(devices.filter { hasProfile(.device, $0.id) && !off.contains($0.id) }.prefix(max(0, maxDevices)))
        let deviceSlots = 1 + offSlots + profiledDevices.count
        let keyButtons = keyButtons.filter { offSenders.isDisjoint(with: $0.senderIDs) }

        var pool = ActionPool()
        var configs: [RuntimeConfig] = []
        for d in 0..<deviceSlots {
            let isOff = d > 0 && d <= offSlots
            for p in 0..<displaySlots {
                let context = ProfileContext(app: app,
                                             device: d <= offSlots ? nil : profiledDevices[d - 1 - offSlots].id,
                                             display: p == 0 ? nil : profiledDisplays[p - 1].uuid)
                var resolved = ProfileResolver.resolve(settings, context)
                resolved.settings.ring = resolved.ring
                configs.append(resolved.settings.runtimeConfig(devices: devices, passThrough: passThrough || isOff || resolved.glyoOff,
                                                               keyButtons: keyButtons, actionPool: &pool))
            }
        }
        for i in configs.indices {
            configs[i].actions = pool.actions
            configs[i].rings = pool.rings
            // A video in front: the horizontal wheel seeks. On a video site's browse page (Netflix rows, Hotstar
            // trays), whose rows move only with their ‹ › arrows, it presses those arrows (Ashik, Nov 14).
            // Either way, only when the thumb wheel has no job of its own.
            let auto: WheelLayer? = mediaContext ? .seek : (browseRows ? .pageRows : nil)
            if let auto, settings.mediaSeek,
               configs[i].thumbWheelLayer == 0 || configs[i].thumbWheelLayer == WheelLayer.horizontalScroll.code {
                configs[i].thumbWheelLayer = auto.code
                configs[i].horizontalWheelLayer = auto.code
            }
        }
        var root = configs[0]
        if configs.count > 1 {
            var senders = offSenders.sorted().map { RuntimeVariants.Sender(senderID: $0, slot: 1) }
            for (i, device) in profiledDevices.enumerated() {
                for sender in device.senderIDs { senders.append(.init(senderID: sender, slot: UInt8(i + 1 + offSlots))) }
            }
            let rects = profiledDisplays.enumerated().map { i, d in
                RuntimeVariants.Display(x: d.x, y: d.y, width: d.width, height: d.height, slot: UInt8(i + 1))
            }
            root.variants = RuntimeVariants(deviceSlots: deviceSlots, displaySlots: displaySlots, configs: configs,
                                            senders: senders, displays: rects)
        }
        return root
    }
}
