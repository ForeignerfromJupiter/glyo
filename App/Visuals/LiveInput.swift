import Foundation
import GlyoModel
import InputCore
import Observation

/// What the mouse is doing right now, for the settings window's diagram and activity feed.
///
/// It reads a few atomics the event tap keeps (pressed buttons, wheel tick counters), 30 times a
/// second, and only while a view that shows it is on screen. Nothing here touches the RT thread.
@MainActor
@Observable
final class LiveInput {
    enum WheelDirection: Equatable { case up, down, left, right }

    struct Event: Identifiable, Equatable {
        let id: Int
        var symbol: String
        var text: String
        var detail: String?
        var count = 1
        var at: Date
    }

    private(set) var pressedButtons: Set<Int> = []
    private(set) var wheelPulse: WheelDirection?
    private(set) var events: [Event] = []
    /// The last physical button pressed, so a view can jump to its settings.
    private(set) var lastPressed: (button: Int, at: Date)?

    /// The wheel or the thumb wheel moved, and how many steps. For "Check this mouse".
    private(set) var lastTurn: (way: WheelDirection, steps: Int, at: Date)?

    @ObservationIgnored private let shared: RTShared
    @ObservationIgnored private var timer: Timer?
    private var watchers = 0
    @ObservationIgnored private var lastMask: UInt64 = 0
    @ObservationIgnored private var lastWheel: [UInt64] = [0, 0, 0, 0]
    @ObservationIgnored private var pulseClearAt: Date?
    @ObservationIgnored private var nextID = 0
    /// Buttons pressed recently, so an action that follows can say what triggered it.
    @ObservationIgnored private var recentButton: (button: Int, at: Date)?

    init(shared: RTShared) {
        self.shared = shared
    }

    /// Called when the diagram appears or goes away (the app then previews Logitech buttons).
    @ObservationIgnored var onWatchingChange: (() -> Void)?
    var isWatching: Bool { watchers > 0 }

    /// Views call `watch()` on appear and `unwatch()` on disappear. Polling runs only while someone watches.
    func watch() {
        watchers += 1
        if watchers == 1 { onWatchingChange?() }
        guard timer == nil else { return }
        lastMask = shared.pressedButtons.load()
        lastWheel = counters()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    #if DEBUG
    func pretend(press button: Int) { lastPressed = (button, Date()) }
    func pretend(turn way: WheelDirection, steps: Int) { lastTurn = (way, steps, Date()) }
    #endif

    func unwatch() {
        watchers = max(0, watchers - 1)
        guard watchers == 0 else { return }
        timer?.invalidate()
        timer = nil
        pressedButtons = []
        wheelPulse = nil
        onWatchingChange?()
    }

    /// An action Glyo performed (from the main thread's action handler).
    func noteAction(_ action: GlyoAction) {
        guard timer != nil else { return }
        var detail: String?
        if let recent = recentButton, Date().timeIntervalSince(recent.at) < 1.5 {
            detail = "from \(ButtonNames.name(for: recent.button))"
        }
        append(symbol: "bolt.fill", text: "Glyo did: \(action.title)", detail: detail)
    }

    func noteWheelLayer(_ layer: WheelLayer, direction: Int) {
        guard timer != nil else { return }
        append(symbol: "dial.medium", text: "Wheel layer: \(layer.title) \(direction > 0 ? "up" : "down")", coalesce: true)
    }

    /// A Logitech-side event (battery, SmartShift switched, ...).
    func note(symbol: String, text: String, detail: String? = nil) {
        guard timer != nil else { return }
        append(symbol: symbol, text: text, detail: detail)
    }

    // MARK: Polling

    private func counters() -> [UInt64] {
        [shared.wheelUp.load(), shared.wheelDown.load(), shared.wheelLeft.load(), shared.wheelRight.load()]
    }

    private func poll() {
        let now = Date()
        let mask = shared.pressedButtons.load()
        if mask != lastMask {
            let changed = mask ^ lastMask
            for bit in 0..<64 where changed & (UInt64(1) << UInt64(bit)) != 0 {
                let down = mask & (UInt64(1) << UInt64(bit)) != 0
                if down {
                    lastPressed = (bit, now)
                    recentButton = (bit, now)
                    append(symbol: bit == VirtualButton.thumbTouch ? "hand.point.up.left" : "cursorarrow.click",
                           text: bit == VirtualButton.thumbTouch ? "Thumb on the thumb wheel" : "\(ButtonNames.name(for: bit)) pressed")
                }
            }
            lastMask = mask
            pressedButtons = Set((0..<64).filter { mask & (UInt64(1) << UInt64($0)) != 0 })
        }

        let wheel = counters()
        let directions: [WheelDirection] = [.up, .down, .left, .right]
        for i in 0..<4 where wheel[i] != lastWheel[i] {
            let ticks = Int(wheel[i] &- lastWheel[i])
            wheelPulse = directions[i]
            lastTurn = (directions[i], ticks, now)
            pulseClearAt = now.addingTimeInterval(0.25)
            let name = i < 2 ? "Wheel" : "Thumb wheel / tilt"
            let way = ["up", "down", "left", "right"][i]
            append(symbol: i < 2 ? "arrow.up.and.down" : "arrow.left.and.right", text: "\(name) scrolled \(way)",
                   detail: "smoothed by Glyo", coalesce: true, by: ticks)
        }
        lastWheel = wheel
        if let clear = pulseClearAt, now >= clear {
            wheelPulse = nil
            pulseClearAt = nil
        }
    }

    private func append(symbol: String, text: String, detail: String? = nil, coalesce: Bool = false, by count: Int = 1) {
        let now = Date()
        if coalesce, var last = events.first, last.text == text, now.timeIntervalSince(last.at) < 1.2 {
            last.count += count
            last.at = now
            events[0] = last
            return
        }
        nextID += 1
        events.insert(Event(id: nextID, symbol: symbol, text: text, detail: detail, count: count, at: now), at: 0)
        if events.count > 8 { events.removeLast(events.count - 8) }
    }
}

/// Plain names for button numbers, for places that don't know the mouse's own control names.
enum ButtonNames {
    static func name(for button: Int) -> String {
        switch button {
        case 0: "Left button"
        case 1: "Right button"
        case 2: "Middle button"
        case 3: "Back button"
        case 4: "Forward button"
        case VirtualButton.gesture: "Gesture button"
        case VirtualButton.modeShift: "SmartShift button"
        case VirtualButton.thumbTouch: "Thumb wheel touch"
        default: "Button \(button + 1)"
        }
    }

    /// Device-file control ID for a button number.
    static func controlID(for button: Int) -> String? {
        switch button {
        case 0: "left"
        case 1: "right"
        case 2: "middle"
        case 3: "back"
        case 4: "forward"
        case VirtualButton.gesture: "gesture"
        case VirtualButton.modeShift: "smartshift"
        case VirtualButton.thumbTouch: "thumbwheel"
        default: nil
        }
    }
}
