import CoreGraphics
import Foundation
import GlyoModel
import HIDPP

/// Turns diverted HID++ input (Logitech buttons, raw movement, thumb wheel) into ordinary mouse events
/// tagged for Glyo, posted at the HID level. Glyo's own event tap then handles them exactly like real
/// buttons and wheels: the same recognizer, gestures, chords and smooth scrolling (see TapSession).
///
/// Runs on the HID++ input queue. Never on the RT thread.
enum DivertedEventPoster {
    static func button(_ number: Int, down: Bool, sender: UInt64 = 0) {
        let location = CGEvent(source: nil)?.location ?? .zero
        guard let event = CGEvent(mouseEventSource: nil, mouseType: down ? .otherMouseDown : .otherMouseUp,
                                  mouseCursorPosition: location, mouseButton: CGMouseButton(rawValue: UInt32(number)) ?? .center) else { return }
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(number))
        event.setIntegerValueField(.eventSourceUserData, value: DivertedInput.buttonUserData(sender: sender))
        event.post(tap: .cghidEventTap)
    }

    /// Raw movement while a diverted button is held (the pointer itself stays still).
    static func drag(_ number: Int, dx: Int, dy: Int, sender: UInt64 = 0) {
        let location = CGEvent(source: nil)?.location ?? .zero
        guard let event = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDragged,
                                  mouseCursorPosition: location, mouseButton: CGMouseButton(rawValue: UInt32(number)) ?? .center) else { return }
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(number))
        event.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx))
        event.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy))
        event.setIntegerValueField(.eventSourceUserData, value: DivertedInput.buttonUserData(sender: sender))
        event.post(tap: .cghidEventTap)
    }

    /// Part of a notch (at most one) from the diverted hi-res main wheel, as a vertical line scroll with the
    /// fraction in the fixed-point delta. Positive = content moves down, like any wheel event.
    static func mainWheelStep(_ notches: Double, sender: UInt64) {
        guard notches != 0, let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
                                               wheel1: 0, wheel2: 0, wheel3: 0) else { return }
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: notches)
        event.setIntegerValueField(.eventSourceUserData, value: DivertedInput.mainWheelUserData(sender: sender))
        event.post(tap: .cghidEventTap)
    }

    /// One horizontal wheel step from the thumb wheel. If Glyo's tap is ever out of the way, this is
    /// still a normal sideways scroll, so nothing breaks.
    static func thumbWheelStep(_ direction: Int32) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: 0, wheel2: direction, wheel3: 0) else { return }
        event.setIntegerValueField(.eventSourceUserData, value: DivertedInput.thumbWheelUserData)
        event.post(tap: .cghidEventTap)
    }
}

/// Routes one Logitech device's HID++ notifications. Notifications arrive on the HID input queue, and
/// setup happens on the HID++ work queue, so the small amount of shared state sits behind a lock.
/// Neither queue is the RT thread.
final class SessionInputRouter: @unchecked Sendable {
    struct Config: Equatable {
        var reprogIndex: UInt8?
        var thumbIndex: UInt8?
        var batteryIndex: UInt8?
        var unifiedBatteryIndex: UInt8?
        var unifiedHasPercent = false
        var wirelessIndex: UInt8?
        var hiResIndex: UInt8?
        /// Diverted thumb wheel units per native wheel step.
        var thumbUnitsPerStep = 1
        /// +1 or -1: which way positive rotation scrolls (includes the user's "reverse" setting).
        var thumbSign: Int32 = -1
        /// The mouse's sender ID (from DeviceMonitor), so per-mouse profiles reach its virtual buttons. 0: unknown.
        var senderID: UInt64 = 0
        /// The main wheel is diverted in high resolution; its movement becomes `mainWheelStep`s.
        var mainWheelDiverted = false
        /// Hi-res counts per notch (0x2121 capability).
        var hiResMultiplier = 1
    }

    private let lock = NSLock()
    private var config = Config()
    private var held: [UInt16] = []
    private var touching = false
    private var accumulator = 0

    /// Posts a virtual button's press or release (number, down, sender). Tests replace it.
    var postButton: @Sendable (Int, Bool, UInt64) -> Void = { DivertedEventPoster.button($0, down: $1, sender: $2) }
    var onBattery: (@Sendable (BatteryReading) -> Void)?
    var onReconnect: (@Sendable () -> Void)?
    var onWheelModeChanged: (@Sendable () -> Void)?
    var onActivity: (@Sendable () -> Void)?

    func configure(_ change: (inout Config) -> Void) {
        lock.withLock { change(&config) }
    }

    /// Forget held buttons (after pause or reconnect), releasing any that were down.
    func releaseAll() {
        let (buttons, wasTouching, sender): ([UInt16], Bool, UInt64) = lock.withLock {
            defer { held = []; touching = false; accumulator = 0 }
            return (held, touching, config.senderID)
        }
        for cid in buttons { if let n = VirtualButton.number(forControlID: cid) { postButton(n, false, sender) } }
        if wasTouching { postButton(VirtualButton.thumbTouch, false, sender) }
    }

    /// Glyo gave this button back to the mouse, for example because the app in front changed. From now on the mouse
    /// reports it some other way, so a press that's still held ends here.
    func release(control cid: UInt16) {
        let (wasHeld, sender): (Bool, UInt64) = lock.withLock {
            let was = held.contains(cid)
            held.removeAll { $0 == cid }
            return (was, config.senderID)
        }
        if wasHeld, let n = VirtualButton.number(forControlID: cid) { postButton(n, false, sender) }
    }

    /// The same for the thumb wheel's touch.
    func releaseThumbTouch() {
        let (was, sender): (Bool, UInt64) = lock.withLock {
            defer { touching = false; accumulator = 0 }
            return (touching, config.senderID)
        }
        if was { postButton(VirtualButton.thumbTouch, false, sender) }
    }

    /// Returns true when the report was a notification this device handles.
    @discardableResult
    func handle(_ report: HIDPPReport) -> Bool {
        guard report.softwareIDNibble == 0 else { return false }   // events carry software ID 0
        let c = lock.withLock { config }
        let index = report.subID
        let event = report.function
        let p = report.parameters

        if index == c.reprogIndex {
            if event == 0 {
                let now = ReprogControls.parseDivertedButtons(p)
                let (pressed, released): ([UInt16], [UInt16]) = lock.withLock {
                    defer { held = now }
                    return (now.filter { !held.contains($0) }, held.filter { !now.contains($0) })
                }
                for cid in released { if let n = VirtualButton.number(forControlID: cid) { postButton(n, false, c.senderID) } }
                for cid in pressed { if let n = VirtualButton.number(forControlID: cid) { postButton(n, true, c.senderID) } }
                onActivity?()
                return true
            }
            if event == 1, let move = ReprogControls.parseRawXY(p) {
                let first = lock.withLock { held.first }
                if let first, let n = VirtualButton.number(forControlID: first) { DivertedEventPoster.drag(n, dx: move.dx, dy: move.dy, sender: c.senderID) }
                return true
            }
            return true
        }
        if index == c.thumbIndex, event == 0, let e = ThumbWheel.Event.parse(p) {
            let (touchChanged, steps): (Bool?, Int) = lock.withLock {
                var changed: Bool?
                if e.touch != touching { touching = e.touch; changed = e.touch }
                accumulator += e.rotation
                let per = max(c.thumbUnitsPerStep, 1)
                let whole = accumulator / per   // rounds toward zero, keeping the remainder for next time
                accumulator -= whole * per
                if e.phase == .stop || e.phase == .inactive { accumulator = 0 }
                return (changed, whole)
            }
            if let down = touchChanged { postButton(VirtualButton.thumbTouch, down, c.senderID) }
            if steps != 0 {
                let direction: Int32 = steps > 0 ? c.thumbSign : -c.thumbSign
                for _ in 0..<min(abs(steps), 8) { DivertedEventPoster.thumbWheelStep(direction) }
            }
            onActivity?()
            return true
        }
        if index == c.unifiedBatteryIndex, event == 0, let b = BatteryReading.parseUnified(p, hasPercent: c.unifiedHasPercent) {
            onBattery?(b)
            return true
        }
        if index == c.batteryIndex, event == 0, let b = BatteryReading.parseBatteryStatus(p) {
            onBattery?(b)
            return true
        }
        if index == c.wirelessIndex, event == 0 {
            // The mouse reconnected (or woke) and forgot every temporary divert.
            // Buttons that were down never send their release now, so Glyo ends those presses itself.
            releaseAll()
            onReconnect?()
            return true
        }
        if index == c.hiResIndex, event == 0 {
            guard c.mainWheelDiverted, let move = HiResWheel.Movement.parse(Array(p)) else { return true }
            // Away from the user scrolls up with traditional scrolling; macOS's "natural" setting flips it.
            // (Posted events skip the system's own flip, so Glyo applies it here.)
            let natural = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
            var remaining = move.notches(multiplier: c.hiResMultiplier) * (natural ? -1 : 1)
            // At most one notch per event, so the scroll engine counts notches right; at most 8 per report.
            var sent = 0
            while remaining != 0, sent < 8 {
                let part = remaining > 0 ? min(remaining, 1) : max(remaining, -1)
                DivertedEventPoster.mainWheelStep(part, sender: c.senderID)
                remaining -= part
                sent += 1
            }
            onActivity?()
            return true
        }
        if index == c.hiResIndex, event == 1 {
            onWheelModeChanged?()
            return true
        }
        return false
    }
}

/// "Diverts active" note (upgrade 2). Written before Glyo takes over anything on a mouse, cleared after
/// it gives it back. If Glyo crashes, the next launch releases whatever is listed before doing anything else.
final class DivertJournal: @unchecked Sendable {
    struct Entry: Codable, Equatable {
        var controls: [UInt16] = []
        var thumbWheel = false
        /// The main wheel was diverted in high resolution. Optional so older notes (without it) still decode.
        var mainWheel: Bool?
        var isEmpty: Bool { controls.isEmpty && !thumbWheel && mainWheel != true }
    }

    private let url: URL
    private let lock = NSLock()
    private var entries: [String: Entry]

    init(directory: URL) {
        url = directory.appendingPathComponent("diverts-active.json")
        entries = (try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: url))) ?? [:]
    }

    func entry(for id: String) -> Entry? { lock.withLock { entries[id] } }
    var all: [String: Entry] { lock.withLock { entries } }

    /// Records the full set for one device. Synchronous on purpose: the note must be on disk before the divert.
    func set(_ entry: Entry, for id: String) {
        lock.withLock {
            guard entries[id] != entry else { return }
            entries[id] = entry.isEmpty ? nil : entry
            if entries.isEmpty {
                try? FileManager.default.removeItem(at: url)
            } else {
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
            }
        }
    }
}

/// The values a mouse had before Glyo first changed them (PRD: back up, offer "Restore device defaults").
final class LogitechBackupStore: @unchecked Sendable {
    struct Backup: Codable, Equatable {
        var wheelMode: UInt8?
        var autoDisengage: UInt8?
        var torque: UInt8?
        var dpi: Int?
        var reportRateMs: Int?
    }

    private let url: URL
    private let lock = NSLock()
    private var backups: [String: Backup]

    init(directory: URL) {
        url = directory.appendingPathComponent("logitech-backups.json")
        backups = (try? JSONDecoder().decode([String: Backup].self, from: Data(contentsOf: url))) ?? [:]
    }

    func backup(for key: String) -> Backup? { lock.withLock { backups[key] } }

    /// Fills in only fields that aren't backed up yet, so the first original value is the one kept.
    func record(for key: String, _ fill: (inout Backup) -> Void) {
        lock.withLock {
            var b = backups[key] ?? Backup()
            fill(&b)
            guard backups[key] != b else { return }
            backups[key] = b
            save()
        }
    }

    /// What's still to be put back. Nothing left: the mouse is as it was.
    func keep(_ left: Backup, for key: String) {
        lock.withLock {
            backups[key] = left == Backup() ? nil : left
            save()
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(backups).write(to: url, options: .atomic)
    }
}

/// Developer self-test (launch with `-GlyoSelfTest YES`): posts the same tagged events a diverted
/// Logitech button and thumb wheel produce, so the app can check its own tap receives them.
public enum DivertedInputSelfTest {
    public static func postButton(_ number: Int, down: Bool) { DivertedEventPoster.button(number, down: down) }
    public static func postThumbStep(_ direction: Int32) { DivertedEventPoster.thumbWheelStep(direction) }
}
