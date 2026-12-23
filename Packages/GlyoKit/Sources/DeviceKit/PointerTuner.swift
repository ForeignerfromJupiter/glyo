import Foundation
import GlyoModel
import IOKit.hid
import os

/// The three pointer properties Glyo writes on a mouse's HID service. Numbers are 16.16 fixed point, as macOS
/// keeps them. Nil = not written / not present.
///
/// Facts (checked on Ashik's Mac, Dec 4, with `hidutil dump services`): an ordinary app's simple HID client may
/// set exactly these three on a mouse; new keys such as `HIDUserPointerAccelCurves` or
/// `HIDUseLinearScalingMouseAcceleration` are refused. macOS's pointer filter then rebuilds that one mouse's
/// accelerator right away:
/// - `HIDMouseAcceleration` < 0 → no accelerator at all (pointer moves 1:1 with the mouse's counts);
/// - type `HIDPointerAcceleration` → macOS's acceleration table at `HIDPointerAcceleration`, even while
///   System Settings has pointer acceleration off (that switch only applies to type `HIDMouseAcceleration`).
public struct PointerProperties: Codable, Equatable, Sendable {
    public var type: String?
    public var mouseAcceleration: Int32?
    public var pointerAcceleration: Int32?

    public init(type: String?, mouseAcceleration: Int32?, pointerAcceleration: Int32?) {
        self.type = type
        self.mouseAcceleration = mouseAcceleration
        self.pointerAcceleration = pointerAcceleration
    }
}

/// Pure decisions about pointer properties, kept apart from IOKit so they can be tested.
public enum PointerPlan {
    public static let typeKey = "HIDPointerAccelerationType"
    public static let mouseKey = "HIDMouseAcceleration"
    public static let pointerKey = "HIDPointerAcceleration"

    public static func fixed(_ value: Double) -> Int32 { Int32((value * 65536).rounded()) }
    public static func double(_ fixed: Int32) -> Double { Double(fixed) / 65536 }

    /// What to write for these settings. Nil = nothing: System Settings decides.
    /// - Parameter systemSpeed: System Settings' tracking speed now, used when no speed of Glyo's own is set.
    public static func wanted(_ settings: PointerSettings, systemSpeed: Double) -> PointerProperties? {
        switch settings.acceleration {
        case nil:
            return nil
        case .on:
            let speed = min(max(settings.speed ?? systemSpeed, PointerSettings.speedRange.lowerBound), PointerSettings.speedRange.upperBound)
            return PointerProperties(type: pointerKey, mouseAcceleration: nil, pointerAcceleration: fixed(speed))
        case .off:
            return PointerProperties(type: mouseKey, mouseAcceleration: fixed(-1), pointerAcceleration: nil)
        }
    }

    /// The keys of `wanted` that `current` no longer has (System Settings or a reconnect wrote over them).
    public static func drifted(current: PointerProperties, wanted: PointerProperties) -> Set<String> {
        var keys: Set<String> = []
        if let t = wanted.type, current.type != t { keys.insert(typeKey) }
        if let m = wanted.mouseAcceleration, current.mouseAcceleration != m { keys.insert(mouseKey) }
        if let p = wanted.pointerAcceleration, current.pointerAcceleration != p { keys.insert(pointerKey) }
        return keys
    }

    /// The values to put back on restore. Whatever macOS wrote over Glyo's values since (a new System Settings
    /// speed, say) is newer than what Glyo saved first, so those keys take the current value.
    public static func updatingOriginal(_ original: PointerProperties, current: PointerProperties, drifted keys: Set<String>) -> PointerProperties {
        var o = original
        if keys.contains(typeKey) { o.type = current.type }
        if keys.contains(mouseKey) { o.mouseAcceleration = current.mouseAcceleration }
        if keys.contains(pointerKey) { o.pointerAcceleration = current.pointerAcceleration }
        return o
    }

    /// The keys these properties set.
    static func keys(_ p: PointerProperties) -> Set<String> {
        var keys: Set<String> = []
        if p.type != nil { keys.insert(typeKey) }
        if p.mouseAcceleration != nil { keys.insert(mouseKey) }
        if p.pointerAcceleration != nil { keys.insert(pointerKey) }
        return keys
    }

    /// Only these keys of `p`.
    static func only(_ keys: Set<String>, of p: PointerProperties) -> PointerProperties {
        PointerProperties(type: keys.contains(typeKey) ? p.type : nil,
                          mouseAcceleration: keys.contains(mouseKey) ? p.mouseAcceleration : nil,
                          pointerAcceleration: keys.contains(pointerKey) ? p.pointerAcceleration : nil)
    }

    /// System Settings → Mouse → Tracking speed (0...3), from the global `com.apple.mouse.scaling` preference.
    public static var systemSpeed: Double {
        let value = CFPreferencesCopyValue("com.apple.mouse.scaling" as CFString, kCFPreferencesAnyApplication,
                                           kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? NSNumber
        return min(max(value?.doubleValue ?? 1, PointerSettings.speedRange.lowerBound), PointerSettings.speedRange.upperBound)
    }

    /// System Settings → Mouse → Advanced → Pointer acceleration is off (`com.apple.mouse.linear`).
    public static var systemAccelerationOff: Bool {
        (CFPreferencesCopyValue("com.apple.mouse.linear" as CFString, kCFPreferencesAnyApplication,
                                kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? NSNumber)?.boolValue ?? false
    }
}

/// Reads and writes the pointer properties of mice by service registry ID. The real one talks to macOS; tests
/// use a fake mouse.
@MainActor
public protocol PointerServiceAccess: AnyObject {
    /// Registry IDs of every service that has a pointer accelerator now. Called once per pass, before read/write.
    func currentIDs() -> Set<UInt64>
    func read(_ id: UInt64) -> PointerProperties?
    /// False if macOS refused a value.
    func write(_ properties: PointerProperties, to id: UInt64) -> Bool
}

/// macOS's HID event system, through the simple client any app may use.
@MainActor
public final class HIDPointerServiceAccess: PointerServiceAccess {
    private let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    private var services: [UInt64: IOHIDServiceClient] = [:]

    public init() {}

    public func currentIDs() -> Set<UInt64> {
        services = [:]
        guard let all = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else { return [] }
        for service in all {
            guard IOHIDServiceClientCopyProperty(service, PointerPlan.typeKey as CFString) != nil,
                  let id = (IOHIDServiceClientGetRegistryID(service) as? NSNumber)?.uint64Value else { continue }
            services[id] = service
        }
        return Set(services.keys)
    }

    public func read(_ id: UInt64) -> PointerProperties? {
        guard let service = services[id] else { return nil }
        func number(_ key: String) -> Int32? {
            (IOHIDServiceClientCopyProperty(service, key as CFString) as? NSNumber)?.int32Value
        }
        return PointerProperties(type: IOHIDServiceClientCopyProperty(service, PointerPlan.typeKey as CFString) as? String,
                                 mouseAcceleration: number(PointerPlan.mouseKey),
                                 pointerAcceleration: number(PointerPlan.pointerKey))
    }

    public func write(_ properties: PointerProperties, to id: UInt64) -> Bool {
        guard let service = services[id] else { return false }
        var ok = true
        // Values first, then the type: the filter rebuilds the accelerator on each write, and the type picks
        // which value it reads.
        if let m = properties.mouseAcceleration {
            ok = IOHIDServiceClientSetProperty(service, PointerPlan.mouseKey as CFString, NSNumber(value: m)) && ok
        }
        if let p = properties.pointerAcceleration {
            ok = IOHIDServiceClientSetProperty(service, PointerPlan.pointerKey as CFString, NSNumber(value: p)) && ok
        }
        if let t = properties.type {
            ok = IOHIDServiceClientSetProperty(service, PointerPlan.typeKey as CFString, t as CFString) && ok
        }
        return ok
    }
}

/// Applies per-mouse pointer settings through macOS's own pointer filter, and puts the original values back on
/// pause, quit, emergency off, and the next launch after a crash (a journal file, written before any change).
///
/// It keeps what each mouse should have (`desired`) and checks every 3 s while anything is desired, so a mouse
/// whose service shows up late (a reconnect) still gets its settings, and values System Settings writes over are
/// applied again. Values are written only when they differ, because each write rebuilds the mouse's accelerator.
///
/// Main thread only. Never touches the RT thread or the event tap.
@MainActor
public final class PointerTuner {
    private struct Applied {
        /// The values to put back, only for keys Glyo has written: the others stay whatever System Settings makes them.
        var original: PointerProperties
        /// What Glyo wrote last.
        var wanted: PointerProperties
        /// Rewrites in a row after something else wrote over Glyo's values.
        var rewrites = 0
    }

    /// After this many rewrites in a row the mouse doesn't keep Glyo's values (or something keeps fighting
    /// them): Glyo stops and leaves that mouse to System Settings until its settings change.
    static let maxRewrites = 3

    private let journalURL: URL
    private let access: PointerServiceAccess
    private let systemSpeed: () -> Double
    /// By service registry ID (the same number as the mouse's event sender ID).
    private var desired: [UInt64: PointerSettings] = [:]
    private var applied: [UInt64: Applied] = [:]
    /// Mice Glyo gave up on, with the settings it gave up on (tried again when those change).
    private var givenUp: [UInt64: PointerSettings] = [:]
    private var timer: Timer?
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "pointer")

    public init(journalURL: URL, access: PointerServiceAccess? = nil, systemSpeed: (() -> Double)? = nil) {
        self.journalURL = journalURL
        self.access = access ?? HIDPointerServiceAccess()
        self.systemSpeed = systemSpeed ?? { PointerPlan.systemSpeed }
    }

    /// Makes each mouse match its settings. `targets` pairs each connected mouse's sender IDs with its settings;
    /// mice that aren't listed, or whose settings are empty, get their original values back.
    public func apply(_ targets: [(senderIDs: [UInt64], settings: PointerSettings)]) {
        var next: [UInt64: PointerSettings] = [:]
        for target in targets where !target.settings.isEmpty {
            for id in target.senderIDs { next[id] = target.settings }
        }
        desired = next
        givenUp = givenUp.filter { next[$0.key] == $0.value }
        sync()
    }

    /// Puts every mouse back as it was before Glyo changed it, and stops until the next `apply`.
    public func restoreAll() {
        desired = [:]
        givenUp = [:]
        sync()
    }

    /// At launch, before anything else: if the last run ended without restoring (a crash), restore now.
    public func restoreFromJournal() {
        guard let data = try? Data(contentsOf: journalURL),
              let saved = try? JSONDecoder().decode([String: PointerProperties].self, from: data) else { return }
        let ids = access.currentIDs()
        var restored = 0
        for (key, original) in saved {
            // A mouse that has reconnected since has a new service, which macOS set up from System Settings.
            guard let id = UInt64(key), ids.contains(id) else { continue }
            if access.write(original, to: id) { restored += 1 }
        }
        log.notice("Restored pointer settings left by the last run (\(restored) of \(saved.count) services)")
        try? FileManager.default.removeItem(at: journalURL)
    }

    /// Mice Glyo currently has its own values on (for tests and the debug menu).
    public var appliedIDs: Set<UInt64> { Set(applied.keys) }

    // MARK: Private

    private func sync() {
        let ids = access.currentIDs()
        let speed = systemSpeed()
        var journalChanged = false

        for (id, settings) in desired where givenUp[id] == nil {
            guard ids.contains(id), let wanted = PointerPlan.wanted(settings, systemSpeed: speed),
                  let current = access.read(id) else { continue }
            guard var entry = applied[id] else {
                // First change to this mouse: journal its values before writing.
                applied[id] = Applied(original: PointerPlan.only(PointerPlan.keys(wanted), of: current), wanted: wanted)
                saveJournal()
                write(wanted, to: id)
                continue
            }
            // Keys that no longer hold what Glyo wrote: System Settings (or something else) wrote over them, so
            // their current values are what to restore later.
            let overwritten = PointerPlan.drifted(current: current, wanted: entry.wanted)
            if overwritten.isEmpty {
                entry.rewrites = 0
            } else {
                entry.original = PointerPlan.updatingOriginal(entry.original, current: current, drifted: overwritten)
                entry.rewrites += 1
                journalChanged = true
                log.notice("Pointer settings of service \(id) were changed outside Glyo")
            }
            if entry.rewrites > Self.maxRewrites {
                log.error("Service \(id) doesn't keep Glyo's pointer settings; leaving it to System Settings")
                givenUp[id] = settings
                applied[id] = nil
                _ = access.write(entry.original, to: id)
                continue
            }
            // On ↔ Off writes another key: note its value first, as for the first change.
            let added = PointerPlan.keys(wanted).subtracting(PointerPlan.keys(entry.original))
            if !added.isEmpty {
                entry.original = PointerPlan.updatingOriginal(entry.original, current: current, drifted: added)
                applied[id] = entry
                saveJournal()
            }
            if !PointerPlan.drifted(current: current, wanted: wanted).isEmpty {
                write(wanted, to: id)
            }
            entry.wanted = wanted
            applied[id] = entry
        }

        for id in Array(applied.keys) where desired[id] == nil || givenUp[id] != nil {
            guard let entry = applied.removeValue(forKey: id) else { continue }
            journalChanged = true
            // Gone (disconnected): macOS sets up the next connection from System Settings.
            if ids.contains(id) { _ = access.write(entry.original, to: id) }
        }

        if journalChanged { saveJournal() }
        updateTimer()
    }

    private func write(_ properties: PointerProperties, to id: UInt64) {
        if !access.write(properties, to: id) { log.error("macOS refused a pointer setting for service \(id)") }
    }

    private func updateTimer() {
        if desired.isEmpty {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            // Every 3 s, only while some mouse has its own pointer settings: a few property reads per mouse.
            timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.sync() }
            }
            timer?.tolerance = 1
        }
    }

    private func saveJournal() {
        if applied.isEmpty {
            try? FileManager.default.removeItem(at: journalURL)
            return
        }
        let saved = Dictionary(uniqueKeysWithValues: applied.map { (String($0.key), $0.value.original) })
        do {
            try FileManager.default.createDirectory(at: journalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: journalURL, options: .atomic)
        } catch {
            log.error("Couldn't save the pointer journal: \(error.localizedDescription, privacy: .public)")
        }
    }
}
