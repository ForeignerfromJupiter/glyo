import ActionEngine
import CoreGraphics
import Dispatch
import Foundation
import GestureEmulation
import GlyoModel
import GlyoRTSupport

/// Message from the RT thread to the main thread: "perform this action" or "one wheel-layer step".
public struct ActionMessage: Equatable, Sendable {
    /// Reserved `layer` code: a button whose hold action fired was released (M6, the action ring).
    public static let holdReleaseLayer: UInt8 = 0xFF
    /// Reserved `layer` code: one wheel tick while the action ring is open (direction +1 up, -1 down).
    public static let ringScrollLayer: UInt8 = 0xFE

    public var generation: UInt64
    /// 1-based action number from that generation's snapshot, 0 for wheel-layer steps.
    public var action: UInt16
    /// `WheelLayer.code`, 0 for plain actions.
    public var layer: UInt8
    /// +1 or -1 for wheel-layer steps.
    public var direction: Int8

    @inlinable
    public var packed: UInt64 {
        UInt64(action) | UInt64(layer) << 16 | UInt64(UInt8(bitPattern: direction)) << 24 | (generation & 0xFFFF_FFFF) << 32
    }

    public init(generation: UInt64, action: UInt16, layer: UInt8, direction: Int8) {
        self.generation = generation
        self.action = action
        self.layer = layer
        self.direction = direction
    }

    public init(packed: UInt64) {
        action = UInt16(packed & 0xFFFF)
        layer = UInt8((packed >> 16) & 0xFF)
        direction = Int8(bitPattern: UInt8((packed >> 24) & 0xFF))
        generation = packed >> 32
    }
}

/// Lock-free single-producer (RT thread) / single-consumer (main thread) queue of action messages.
public struct ActionMailbox: @unchecked Sendable {
    public static let capacity: UInt64 = 256
    @usableFromInline let slots: UnsafeMutablePointer<UInt64>
    @usableFromInline let head = AtomicU64()   // next write (RT)
    @usableFromInline let tail = AtomicU64()   // next read (main)
    /// The main thread's wake-up source, as a plain pointer (no reference counting on the RT thread).
    @usableFromInline let signal: UnsafeMutablePointer<UnsafeMutableRawPointer?>

    public init() {
        slots = .allocate(capacity: Int(Self.capacity))
        slots.initialize(repeating: 0, count: Int(Self.capacity))
        signal = .allocate(capacity: 1)
        signal.initialize(to: nil)
    }

    func deallocate() {
        slots.deallocate()
        head.deallocate()
        tail.deallocate()
        signal.deallocate()
    }

    /// RT thread. Drops the message if the main thread has fallen 256 messages behind.
    @inline(__always)
    func push(_ message: UInt64) {
        let h = head.load()
        guard h &- tail.load() < Self.capacity else { return }
        slots[Int(h % Self.capacity)] = message
        head.store(h &+ 1)
        if let source = signal.pointee {
            // dispatch_source_merge_data: an atomic add plus a wake-up. No allocation, no lock.
            _unsafePerformance { glyo_signal_source(source) }
        }
    }

    /// Main thread.
    func drain(_ body: (UInt64) -> Void) {
        var t = tail.load()
        let h = head.load()
        while t != h {
            body(slots[Int(t % Self.capacity)])
            t &+= 1
        }
        tail.store(t)
    }
}

/// Runs the button recognizer on the RT thread (PRD F4, F5, F6).
///
/// The tap callback calls `down`, `drag`, `up` and `wheel`, all allocation-free. Anything that needs new
/// events (a replayed click, zoom gesture events, freezing the pointer during a pan) goes into a small
/// work ring that a run-loop timer on the RT thread drains right after the callback returns. That's the
/// same allowed exception as the scroll display link: posting events outside the tap callback.
public final class ButtonDriver: NSObject, @unchecked Sendable {
    enum Work {
        case click(button: UInt8, location: CGPoint)
        case zoom(magnification: Double)
        case zoomEnd
        case freezePointer(Bool)
    }

    struct State {
        var secondsPerTick = 0.0
        var generation: UInt64 = 0
        /// The snapshot the current press, and a click still waiting for a second one, took their actions from.
        var pressGeneration: UInt64 = 0
        var pendingGeneration: UInt64 = 0
        /// The mouse whose key-button was pressed last (its release may come after its settings are gone).
        var keySender: UInt64 = 0
        var location = CGPoint.zero
        var workHead = 0
        var workTail = 0
        var deadlineTimer: UnsafeMutableRawPointer?
        var workTimer: UnsafeMutableRawPointer?
        var idleTimer: UnsafeMutableRawPointer?
        var zoomActive = false
        var pointerFrozen = false
        var ready = false
        /// Mirror of the recognizer's held button, refreshed after every recognizer call.
        var heldButton: UInt8 = 0
        /// Key codes last seen for mouse key-buttons 27...31, to replay a plain press as the original keystroke.
        var keyCodes: (UInt16, UInt16, UInt16, UInt16, UInt16) = (0, 0, 0, 0, 0)
    }

    static let workCapacity = 64
    private let recognizer: UnsafeMutablePointer<ButtonRecognizer>
    private let work: UnsafeMutablePointer<Work>
    private let state: UnsafeMutablePointer<State>
    private let shared: RTShared
    private let scroll: Unmanaged<ScrollDriver>
    private let scrollOwner: ScrollDriver
    private var timers: [CFRunLoopTimer] = []

    init(shared: RTShared, scroll: ScrollDriver) {
        self.shared = shared
        scrollOwner = scroll
        self.scroll = Unmanaged.passUnretained(scroll)
        recognizer = .allocate(capacity: 1)
        recognizer.initialize(to: ButtonRecognizer())
        work = .allocate(capacity: Self.workCapacity)
        work.initialize(repeating: .zoomEnd, count: Self.workCapacity)
        state = .allocate(capacity: 1)
        var initial = State()
        initial.secondsPerTick = Double(MachClock.timebase.numer) / Double(MachClock.timebase.denom) / 1e9
        state.initialize(to: initial)
        super.init()
    }

    deinit {
        recognizer.deallocate()
        work.deallocate()
        state.deallocate()
    }

    // MARK: Setup (RT thread, once)

    /// Creates the two RT run-loop timers. Must run on the RT thread.
    func attach() {
        guard !state.pointee.ready else { return }
        let deadline = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, .greatestFiniteMagnitude, 1e9, 0, 0) { [weak self] _ in
            self?.deadlineFired()
        }
        let drain = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, .greatestFiniteMagnitude, 1e9, 0, 0) { [weak self] _ in
            self?.drainWork()
        }
        let idle = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, .greatestFiniteMagnitude, 1e9, 0, 0) { [weak self] _ in
            self?.thumbZoomIdle()
        }
        guard let deadline, let drain, let idle else { return }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), deadline, .commonModes)
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), drain, .commonModes)
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), idle, .commonModes)
        timers = [deadline, drain, idle]
        state.pointee.deadlineTimer = Unmanaged.passUnretained(deadline).toOpaque()
        state.pointee.workTimer = Unmanaged.passUnretained(drain).toOpaque()
        state.pointee.idleTimer = Unmanaged.passUnretained(idle).toOpaque()
        state.pointee.ready = true
    }

    @inline(__always) var isReady: Bool { state.pointee.ready }

    // MARK: Hot path (tap callback)
    //
    // Calls into ButtonRecognizer are wrapped in `_unsafePerformance`: Swift 6.4's no-lock check can't see
    // across into the ActionEngine module for this type (unlike ScrollEngine, for reasons not yet
    // understood). The recognizer is a fixed-size value type with no allocation. It's covered by its unit
    // tests and by the callback benchmark, which includes button events.

    @inline(__always)
    func noteKeyCode(_ code: UInt16, sender: UInt64, forButton button: UInt8) {
        state.pointee.keySender = sender
        switch button {
        case 27: state.pointee.keyCodes.0 = code
        case 28: state.pointee.keyCodes.1 = code
        case 29: state.pointee.keyCodes.2 = code
        case 30: state.pointee.keyCodes.3 = code
        case 31: state.pointee.keyCodes.4 = code
        default: break
        }
    }

    /// The key-button Glyo is holding for this key and mouse, or 0.
    @inline(__always)
    func ownedKeyButton(_ code: UInt16, sender: UInt64) -> UInt8 {
        if state.pointee.keySender != sender { return 0 }
        let codes = state.pointee.keyCodes
        if codes.0 == code, owns(27) { return 27 }
        if codes.1 == code, owns(28) { return 28 }
        if codes.2 == code, owns(29) { return 29 }
        if codes.3 == code, owns(30) { return 30 }
        if codes.4 == code, owns(31) { return 31 }
        return 0
    }

    /// A key-button is held right now (any of 27...31).
    @inline(__always)
    var holdsKeyButton: Bool {
        if owns(27) { return true }
        if owns(28) { return true }
        if owns(29) { return true }
        if owns(30) { return true }
        return owns(31)
    }

    /// True while the recognizer has taken this button's press (see `ButtonRecognizer.owns`).
    @inline(__always)
    func owns(_ button: UInt8) -> Bool {
        let recognizer = self.recognizer
        return _unsafePerformance { recognizer.pointee.owns(button) }
    }

    /// A press Glyo won't handle, of a button whose last release got lost (see `ButtonRecognizer.forget`).
    @inline(__always)
    func forget(_ button: UInt8, ticks: UInt64) {
        let recognizer = self.recognizer
        let result = _unsafePerformance { (recognizer.pointee.forget(button), recognizer.pointee.heldButton()) }
        state.pointee.heldButton = result.1
        if let effect = result.0 { perform(effect, ticks: ticks, generation: state.pointee.pressGeneration) }
    }

    @inline(__always)
    func setGeneration(_ generation: UInt64) { state.pointee.generation = generation }

    /// The button currently held and managed by the recognizer (0 if none), for chord lookups.
    @inline(__always)
    var activeButton: UInt8 { state.pointee.heldButton }

    @inline(__always)
    func down(button: UInt8, triggers: ButtonTriggers, chordAction: UInt16, holdIsOpen: Bool, ticks: UInt64,
              location: CGPoint) -> ButtonRecognizer.Decision {
        state.pointee.location = location
        let time = seconds(ticks), recognizer = self.recognizer
        let result = _unsafePerformance { (recognizer.pointee.down(button: button, triggers: triggers, chordAction: chordAction, holdIsOpen: holdIsOpen, at: time), recognizer.pointee.heldButton()) }
        let output = result.0
        // A chord's action belongs to this press; anything else fired here is an earlier click that was waiting.
        // (Plain ifs: an && here would retain self, which the no-lock check rejects.)
        var from = state.pointee.pendingGeneration
        if chordAction != 0, state.pointee.heldButton != 0 { from = state.pointee.generation }
        state.pointee.heldButton = result.1
        apply(output, ticks: ticks, generation: from)
        if result.1 == button { state.pointee.pressGeneration = state.pointee.generation }
        return output.decision
    }

    @inline(__always)
    func drag(deltaX: Double, deltaY: Double, ticks: UInt64, location: CGPoint) -> ButtonRecognizer.Decision {
        state.pointee.location = location
        let time = seconds(ticks), recognizer = self.recognizer
        let result = _unsafePerformance { (recognizer.pointee.drag(deltaX: deltaX, deltaY: deltaY, at: time), recognizer.pointee.heldButton()) }
        let output = result.0
        state.pointee.heldButton = result.1
        apply(output, ticks: ticks, generation: state.pointee.pressGeneration)
        return output.decision
    }

    @inline(__always)
    func up(button: UInt8, ticks: UInt64, location: CGPoint) -> ButtonRecognizer.Decision {
        state.pointee.location = location
        let time = seconds(ticks), recognizer = self.recognizer
        let result = _unsafePerformance { (recognizer.pointee.up(button: button, at: time), recognizer.pointee.heldButton()) }
        let output = result.0
        state.pointee.heldButton = result.1
        state.pointee.pendingGeneration = state.pointee.pressGeneration
        apply(output, ticks: ticks, generation: state.pointee.pressGeneration)
        return output.decision
    }

    /// One step of the diverted thumb wheel's layer (PRD F3). Zoom from the thumb wheel has no button
    /// release to end it, so it ends after a short pause instead.
    @inline(__always)
    func thumbWheelStep(layer: UInt8, lines: Double, ticks: UInt64) {
        perform(.wheel(layer: layer, lines: lines), ticks: ticks, generation: state.pointee.generation)
        if layer == WheelLayerCode.zoom, let timer = state.pointee.idleTimer {
            _unsafePerformance {
                CFRunLoopTimerSetNextFireDate(Unmanaged<CFRunLoopTimer>.fromOpaque(timer).takeUnretainedValue(), CFAbsoluteTimeGetCurrent() + 0.25)
            }
        }
    }

    /// Returns true if a held button turned the wheel into a layer (the scroll event is then swallowed).
    @inline(__always)
    func wheel(lines: Double, ticks: UInt64) -> Bool {
        let time = seconds(ticks), recognizer = self.recognizer
        guard let output = _unsafePerformance({ recognizer.pointee.wheel(lines: lines, at: time) }) else { return false }
        apply(output, ticks: ticks, generation: state.pointee.pressGeneration)
        return true
    }

    @inline(__always)
    private func seconds(_ ticks: UInt64) -> Double { Double(ticks) * state.pointee.secondsPerTick }

    @inline(__always)
    private func apply(_ output: ButtonRecognizer.Output, ticks: UInt64, generation: UInt64) {
        if let effect = output.first { perform(effect, ticks: ticks, generation: generation) }
        if let effect = output.second { perform(effect, ticks: ticks, generation: generation) }
        scheduleDeadline(ticks: ticks)
    }

    @inline(__always)
    private func perform(_ effect: ButtonRecognizer.Effect, ticks: UInt64, generation: UInt64) {
        switch effect {
        case let .fire(action):
            guard action != 0 else { return }
            shared.actions.push(ActionMessage(generation: generation, action: action, layer: 0, direction: 0).packed)
        case let .replayClick(button):
            enqueue(.click(button: button, location: state.pointee.location))
        case .panBegin:
            enqueue(.freezePointer(true))
        case let .pan(dx, dy):
            let location = state.pointee.location
            scroll._withUnsafeGuaranteedRef { $0.pan(deltaX: dx, deltaY: dy, ticks: ticks, location: location) }
        case .panEnd:
            scroll._withUnsafeGuaranteedRef { $0.panRelease(ticks: ticks) }
            enqueue(.freezePointer(false))
        case let .wheel(layer, lines):
            // A hi-res fraction of a notch: it only keeps the layer held (and the event swallowed).
            if lines == 0 { return }
            if layer == WheelLayerCode.zoom {
                enqueue(.zoom(magnification: lines * 0.05))
            } else if layer == WheelLayerCode.horizontalScroll {
                let location = state.pointee.location
                scroll._withUnsafeGuaranteedRef { $0.input(linesY: 0, linesX: lines, ticks: ticks, location: location, flags: CGEventFlags(rawValue: 0)) }
            } else {
                let direction: Int8 = lines > 0 ? 1 : -1
                shared.actions.push(ActionMessage(generation: state.pointee.generation, action: 0, layer: layer, direction: direction).packed)
            }
        case let .wheelLayerEnd(layer):
            if layer == WheelLayerCode.zoom { enqueue(.zoomEnd) }
        case .holdEnd:
            shared.actions.push(ActionMessage(generation: state.pointee.generation, action: 0,
                                              layer: ActionMessage.holdReleaseLayer, direction: -1).packed)
        }
    }

    @inline(__always)
    private func enqueue(_ item: Work) {
        let head = state.pointee.workHead
        let next = (head + 1) % ButtonDriver.workCapacity
        guard next != state.pointee.workTail else { return }   // full: drop rather than block
        work[head] = item
        state.pointee.workHead = next
        if let timer = state.pointee.workTimer {
            _unsafePerformance {
                CFRunLoopTimerSetNextFireDate(Unmanaged<CFRunLoopTimer>.fromOpaque(timer).takeUnretainedValue(), CFAbsoluteTimeGetCurrent())
            }
        }
    }

    @inline(__always)
    private func scheduleDeadline(ticks: UInt64) {
        guard let timer = state.pointee.deadlineTimer else { return }
        let fireDate: Double
        let recognizer = self.recognizer
        if let deadline = _unsafePerformance({ recognizer.pointee.nextDeadline }) {
            fireDate = deadline - seconds(ticks)
        } else {
            fireDate = .greatestFiniteMagnitude
        }
        _unsafePerformance {
            let date = fireDate == .greatestFiniteMagnitude ? fireDate : CFAbsoluteTimeGetCurrent() + max(fireDate, 0)
            CFRunLoopTimerSetNextFireDate(Unmanaged<CFRunLoopTimer>.fromOpaque(timer).takeUnretainedValue(), date)
        }
    }

    // MARK: Timer callbacks (RT thread, outside the tap callback)

    private func deadlineFired() {
        let now = MachClock.now()
        // Still pressed: this is its hold. Otherwise it's a click that waited for a second one.
        let generation = state.pointee.heldButton != 0 ? state.pointee.pressGeneration : state.pointee.pendingGeneration
        let output = recognizer.pointee.deadline(at: seconds(now))
        state.pointee.heldButton = recognizer.pointee.heldButton()
        apply(output, ticks: now, generation: generation)
    }

    private func thumbZoomIdle() {
        // A held button's zoom layer ends with the button, so leave that one alone.
        guard state.pointee.heldButton == 0 else { return }
        drainWork()
        run(.zoomEnd)
    }

    private func drainWork() {
        while state.pointee.workTail != state.pointee.workHead {
            let item = work[state.pointee.workTail]
            state.pointee.workTail = (state.pointee.workTail + 1) % ButtonDriver.workCapacity
            run(item)
        }
    }

    private func run(_ item: Work) {
        switch item {
        case let .click(button, location):
            // A mouse key-button replays the keystroke it really sent.
            if button >= 27, button <= 31 {
                let k = state.pointee.keyCodes
                let code = [k.0, k.1, k.2, k.3, k.4][Int(button) - 27]
                let source = CGEventSource(stateID: .hidSystemState)
                for down in [true, false] {
                    guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
                    event.setIntegerValueField(.eventSourceUserData, value: ScrollGestureEvents.glyoEventSourceUserData)
                    event.post(tap: .cgSessionEventTap)
                }
                return
            }
            // A virtual Logitech button has nothing to replay: apps never see those.
            if VirtualButton.isVirtual(Int(button)) { return }
            let mouseButton = CGMouseButton(rawValue: UInt32(button)) ?? .center
            for type in [CGEventType.otherMouseDown, .otherMouseUp] {
                guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: location, mouseButton: mouseButton) else { continue }
                event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
                event.setIntegerValueField(.eventSourceUserData, value: ScrollGestureEvents.glyoEventSourceUserData)
                event.post(tap: .cgSessionEventTap)
            }
        case let .zoom(magnification):
            if !state.pointee.zoomActive {
                state.pointee.zoomActive = true
                ZoomGestureEvents.zoom(phase: .began, magnification: 0)?.post(tap: .cgSessionEventTap)
            }
            ZoomGestureEvents.zoom(phase: .changed, magnification: magnification)?.post(tap: .cgSessionEventTap)
        case .zoomEnd:
            if state.pointee.zoomActive {
                state.pointee.zoomActive = false
                ZoomGestureEvents.zoom(phase: .ended, magnification: 0)?.post(tap: .cgSessionEventTap)
            }
        case let .freezePointer(frozen):
            // During drag to pan the pointer stays put while the content moves (it still reports movement).
            state.pointee.pointerFrozen = frozen
            CGAssociateMouseAndMouseCursorPosition(frozen ? 0 : 1)
        }
    }

    /// Pause, emergency off, quit: forget everything and make sure the pointer is free (PRD safety).
    func cancel() {
        if let effect = recognizer.pointee.cancel() { perform(effect, ticks: MachClock.now(), generation: state.pointee.generation) }
        state.pointee.heldButton = 0
        drainWork()
        if state.pointee.zoomActive { run(.zoomEnd) }
        if state.pointee.pointerFrozen { run(.freezePointer(false)) }
    }
}

/// `WheelLayer.code` values as plain constants for the RT thread.
enum WheelLayerCode {
    static let zoom: UInt8 = 1
    static let volume: UInt8 = 2
    static let horizontalScroll: UInt8 = 6
}
