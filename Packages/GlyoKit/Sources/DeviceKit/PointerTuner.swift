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

/// Applies per-mouse pointer settings through macOS's own pointer filter, and puts the original values back on
/// pause, quit, emergency off, and the next launch after a crash (a journal file, written before any change).
///
/// Main thread only. Never touches the RT thread or the event tap.
@MainActor
public final class PointerTuner {
    private struct Applied {
        var original: PointerProperties
        var wanted: PointerProperties
    }

    private let journalURL: URL
    private let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    /// By service registry ID (the same number as the mouse's event sender ID).
    private var applied: [UInt64: Applied] = [:]
    private var timer: Timer?
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "pointer")

    public init(journalURL: URL) {
        self.journalURL = journalURL
    }

    /// Makes each mouse match its settings. `targets` pairs each connected mouse's sender IDs with its settings;
    /// mice that aren't listed, or whose settings are empty, get their original values back.
    public func apply(_ targets: [(senderIDs: [UInt64], settings: PointerSettings)]) {
        let systemSpeed = PointerPlan.systemSpeed
        var wantedByID: [UInt64: PointerProperties] = [:]
        for target in targets {
            guard let wanted = PointerPlan.wanted(target.settings, systemSpeed: systemSpeed) else { continue }
            for id in target.senderIDs { wantedByID[id] = wanted }
        }
        let services = pointerServices()
        for (id, wanted) in wantedByID {
            guard let service = services[id] else { continue }
            if applied[id] == nil {
                applied[id] = Applied(original: read(service), wanted: wanted)
                saveJournal()
            }
            applied[id]?.wanted = wanted
            write(wanted, to: service, id: id)
        }
        for id in applied.keys where wantedByID[id] == nil {
            restore(id, service: services[id])
        }
        saveJournal()
        updateTimer()
    }

    /// Puts every mouse back as it was before Glyo changed it.
    public func restoreAll() {
        guard !applied.isEmpty else { return }
        let services = pointerServices()
        for id in Array(applied.keys) { restore(id, service: services[id]) }
        saveJournal()
        updateTimer()
    }

    /// At launch, before anything else: if the last run ended without restoring (a crash), restore now.
    public func restoreFromJournal() {
        guard let data = try? Data(contentsOf: journalURL),
              let saved = try? JSONDecoder().decode([String: PointerProperties].self, from: data) else { return }
        let services = pointerServices()
        for (key, original) in saved {
            guard let id = UInt64(key), let service = services[id] else { continue }
            write(original, to: service, id: id)
        }
        log.notice("Restored pointer settings left by the last run (\(saved.count) services)")
        try? FileManager.default.removeItem(at: journalURL)
    }

    // MARK: Private

    private func restore(_ id: UInt64, service: IOHIDServiceClient?) {
        guard let entry = applied.removeValue(forKey: id) else { return }
        if let service { write(entry.original, to: service, id: id) }
    }

    /// Re-applies where macOS wrote over Glyo's values (System Settings changed, or the mouse reconnected and got
    /// a new service, which `apply` handles on the next device change).
    private func recheck() {
        guard !applied.isEmpty else { return }
        let services = pointerServices()
        var changed = false
        for (id, entry) in applied {
            guard let service = services[id] else {
                applied[id] = nil  // Gone (disconnected); macOS starts the next connection from its defaults.
                changed = true
                continue
            }
            let current = read(service)
            let drifted = PointerPlan.drifted(current: current, wanted: entry.wanted)
            guard !drifted.isEmpty else { continue }
            log.notice("Pointer settings of service \(id) were changed outside Glyo; applying them again")
            applied[id]?.original = PointerPlan.updatingOriginal(entry.original, current: current, drifted: drifted)
            write(entry.wanted, to: service, id: id)
            changed = true
        }
        if changed {
            saveJournal()
            updateTimer()
        }
    }

    private func updateTimer() {
        if applied.isEmpty {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            // Every 3 s, only while Glyo has changed some mouse: three property reads per mouse.
            timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.recheck() }
            }
            timer?.tolerance = 1
        }
    }

    private func pointerServices() -> [UInt64: IOHIDServiceClient] {
        guard let all = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else { return [:] }
        var result: [UInt64: IOHIDServiceClient] = [:]
        for service in all {
            guard IOHIDServiceClientCopyProperty(service, PointerPlan.typeKey as CFString) != nil,
                  let id = (IOHIDServiceClientGetRegistryID(service) as? NSNumber)?.uint64Value else { continue }
            result[id] = service
        }
        return result
    }

    private func read(_ service: IOHIDServiceClient) -> PointerProperties {
        func number(_ key: String) -> Int32? {
            (IOHIDServiceClientCopyProperty(service, key as CFString) as? NSNumber)?.int32Value
        }
        return PointerProperties(type: IOHIDServiceClientCopyProperty(service, PointerPlan.typeKey as CFString) as? String,
                                 mouseAcceleration: number(PointerPlan.mouseKey),
                                 pointerAcceleration: number(PointerPlan.pointerKey))
    }

    private func write(_ properties: PointerProperties, to service: IOHIDServiceClient, id: UInt64) {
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
        if !ok { log.error("macOS refused a pointer setting for service \(id)") }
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
