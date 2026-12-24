import ActionEngine
import CoreGraphics
import GestureEmulation
import GlyoModel
import GlyoRTSupport

/// One event tap's state on the RT thread.
///
/// `handle(type:event:)` is the hot path. It must never allocate, lock, log or do IO
/// (see CLAUDE.md). Mutable state here is touched only by the RT thread. The exception is
/// `port`, which is set once before the tap is attached and never changes after that.
public final class TapSession: @unchecked Sendable {
    /// Shared memory owned by `InputController` for the whole app lifetime (a struct, so no reference counting).
    public let shared: RTShared
    /// Set once, before the tap's run-loop source is attached.
    public internal(set) var port: CFMachPort? {
        didSet { portBits = port.map { Unmanaged.passUnretained($0).toOpaque() } }
    }
    /// The same port as a plain pointer, so the hot path can use it without reference counting.
    private var portBits: UnsafeMutableRawPointer?

    // RT-thread-only state
    private var recovery: TapRecoveryPolicy
    private var adoptedSnapshotBits: UInt64 = 0
    /// The variant (M6 profiles) whose scroll parameters the scroll driver has now.
    private var scrollVariantBits: UInt64 = 0
    /// Hi-res wheel steps gathered toward a whole notch before they drive a layer (volume, zoom, the ring).
    private var hiResLayerNotches = 0.0
    /// The same, for hi-res steps passed on to apps as ordinary ticks.
    private var hiResPassNotches = 0.0
    /// The page scroll under way, so a video sliding under the pointer doesn't turn it into volume.
    var pageScroll: PageScrollRun
    private var passThrough = true
    /// The scroll driver, kept alive by `driverOwner` and used through a plain pointer on the hot path.
    private let driverOwner: ScrollDriver?
    private let driverRef: Unmanaged<ScrollDriver>?
    private let buttonsOwner: ButtonDriver?
    private let buttonsRef: Unmanaged<ButtonDriver>?

    public init(shared: RTShared, driver: ScrollDriver? = nil, buttons: ButtonDriver? = nil) {
        self.shared = shared
        driverOwner = driver
        driverRef = driver.map { Unmanaged.passUnretained($0) }
        buttonsOwner = buttons
        buttonsRef = buttons.map { Unmanaged.passUnretained($0) }
        // Converted once here, so the RT thread works in raw mach ticks and never converts.
        recovery = TapRecoveryPolicy(maxTimeouts: 5, window: MachClock.ticks(fromNanoseconds: 10_000_000_000))
        pageScroll = PageScrollRun(pauseTicks: MachClock.ticks(fromNanoseconds: 800_000_000))
    }

    /// The C function macOS calls for every tapped event, on the RT thread.
    ///
    /// It must be defined here, outside any `@MainActor` type. A closure written inside a main-actor
    /// method inherits main-actor isolation, and Swift 6 then traps at runtime when the RT thread
    /// calls it. That bug crashed Glyo on the first mouse event (Nov 9, 2026).
    /// `TapCallbackIsolationTests` guards against it.
    public static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        return Unmanaged<TapSession>.fromOpaque(refcon)
            ._withUnsafeGuaranteedRef { $0.handle(type: type, event: event) }
    }

    /// The events Glyo listens to in M0. Mouse-move is deliberately left out: it's the
    /// highest-frequency event, and nothing needs it yet.
    public static let eventMask: CGEventMask = {
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .scrollWheel,
            // M5: some mice send keystrokes for extra buttons. Key events are checked only against the small
            // table of learned mouse key-buttons, by sender; they're never read further, stored or logged.
            .keyDown, .keyUp,
        ]
        return types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
    }()

    /// The tap callback. Runs on the RT thread.
    ///
    /// Upgrade 1, compiler-checked: in optimized builds `@_noLocks` makes the compiler prove this
    /// path never allocates, locks or retains/releases, or the build fails. The check needs the
    /// optimizer's inlining, so debug builds skip it. `make test` runs a release build of the
    /// package for exactly this reason.
    #if DEBUG
    @inline(never)
    public func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        handleBody(type: type, event: event)
    }
    #else
    @inline(never) @_noLocks
    public func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        handleBody(type: type, event: event)
    }
    #endif

    @inline(__always)
    private func handleBody(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let start = MachClock.now()
        shared.busySince.store(start)

        switch type {
        case .tapDisabledByTimeout:
            handleTimeout(atTicks: start)
        case .tapDisabledByUserInput:
            // Secure input (password fields) or similar. The main thread's health check turns the tap back on.
            shared.userInputDisables.increment()
        case .scrollWheel:
            shared.eventsSeen.increment()
            adoptLatestSnapshot()
            shared.recorder.capture(event, timestampTicks: start)
            let result = handleScroll(event, ticks: start)
            finish(start: start)
            return result
        case .leftMouseDown, .rightMouseDown, .leftMouseUp, .rightMouseUp:
            shared.eventsSeen.increment()
            adoptLatestSnapshot()
            notePress(button: type == .leftMouseDown || type == .leftMouseUp ? 0 : 1,
                      down: type == .leftMouseDown || type == .rightMouseDown)
        case .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            shared.eventsSeen.increment()
            adoptLatestSnapshot()
            let result = handleButton(type: type, event: event, ticks: start)
            finish(start: start)
            return result
        case .keyDown, .keyUp:
            adoptLatestSnapshot()
            let result = handleKey(down: type == .keyDown, event: event, ticks: start)
            finish(start: start)
            return result
        default:
            shared.eventsSeen.increment()
            adoptLatestSnapshot()
        }
        finish(start: start)
        return Unmanaged.passUnretained(event)
    }

    /// Live input for the settings diagram: one atomic store. Only the RT thread writes this mask.
    @inline(__always)
    private func notePress(button: Int64, down: Bool) {
        guard button >= 0, button < 64 else { return }
        let bit = UInt64(1) << UInt64(button)
        let mask = shared.pressedButtons.load()
        shared.pressedButtons.store(down ? mask | bit : mask & ~bit)
    }

    @inline(__always)
    private func noteWheel(y: Double, x: Double) {
        if y > 0 { shared.wheelUp.increment() } else if y < 0 { shared.wheelDown.increment() }
        if x > 0 { shared.wheelLeft.increment() } else if x < 0 { shared.wheelRight.increment() }
    }

    @inline(__always)
    private func finish(start: UInt64) {
        let end = MachClock.now()
        shared.latency.record(ticks: end &- start)
        shared.busySince.store(0)
    }

    /// Plain values read from a scroll event in one go.
    private struct ScrollFields {
        var continuous: Int64
        var scrollPhase: Int64
        var momentumPhase: Int64
        var userData: Int64
        var lineY: Int64
        var lineX: Int64
        var fixedY: Double
        var fixedX: Double
        var location: CGPoint
        var flags: CGEventFlags
    }

    /// Wheel ticks from a mouse go to the scroll engine and are swallowed (Glyo posts the smooth version).
    /// Trackpads and the Magic Mouse already send phased, continuous scrolling, so they pass through untouched.
    /// A wheel re-posted by software without phases (Logi Options+) counts as a wheel.
    /// For layers that step once per notch: hi-res steps add up until a whole notch is reached (a change of
    /// direction starts again). Ordinary wheel ticks pass straight through.
    @inline(__always)
    private func layerLines(_ lines: Double, hiRes: Bool) -> Double {
        if !hiRes { return lines }
        var gathered = hiResLayerNotches
        let step = wholeNotchStep(lines, gathered: &gathered)
        hiResLayerNotches = gathered
        return step
    }

    /// A hi-res step that Glyo won't smooth (Glyo or smoothing is off for this app or mouse): apps get an
    /// ordinary wheel tick once a whole notch has gathered, and nothing before that. Changes the event in place.
    @inline(__always)
    private func passHiResAsTick(_ lines: Double, eventBits: UnsafeMutableRawPointer) -> Unmanaged<CGEvent>? {
        var gathered = hiResPassNotches
        let step = wholeNotchStep(lines, gathered: &gathered)
        hiResPassNotches = gathered
        if step == 0 { return nil }
        _unsafePerformance {
            let e = Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue()
            e.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: step > 0 ? 1 : -1)
            e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: step)
            e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: step > 0 ? 10 : -10)
        }
        return Unmanaged<CGEvent>.fromOpaque(eventBits)
    }

    @inline(__always)
    private func handleScroll(_ event: CGEvent, ticks: UInt64) -> Unmanaged<CGEvent>? {
        let passed = Unmanaged.passUnretained(event)
        let eventBits = passed.toOpaque()
        guard !passThrough, let raw = UnsafeRawPointer(bitPattern: UInt(adoptedSnapshotBits)) else {
            // Glyo is off (for this app, say) but the Logitech wheel may still be diverted in high resolution:
            // apps then need whole ticks, which an untouched hi-res event isn't.
            let hiRes: (userData: Int64, line: Int64, fixed: Double) = _unsafePerformance {
                let e = Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue()
                return (e.getIntegerValueField(.eventSourceUserData), e.getIntegerValueField(.scrollWheelEventDeltaAxis1),
                        e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1))
            }
            if DivertedInput.mainWheelSender(userData: hiRes.userData) != nil {
                return passHiResAsTick(wheelTickLines(line: hiRes.line, fixed: hiRes.fixed), eventBits: eventBits)
            }
            return passed
        }
        var snapshot = Unmanaged<RuntimeSnapshot>.fromOpaque(raw)

        // CGEvent field reads are plain CoreGraphics accessors: no allocation, no lock.
        let f: ScrollFields = _unsafePerformance {
            let e = Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue()
            return ScrollFields(
                continuous: e.getIntegerValueField(.scrollWheelEventIsContinuous),
                scrollPhase: e.getIntegerValueField(.scrollWheelEventScrollPhase),
                momentumPhase: e.getIntegerValueField(.scrollWheelEventMomentumPhase),
                userData: e.getIntegerValueField(.eventSourceUserData),
                lineY: e.getIntegerValueField(.scrollWheelEventDeltaAxis1),
                lineX: e.getIntegerValueField(.scrollWheelEventDeltaAxis2),
                fixedY: e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1),
                fixedX: e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2),
                location: e.location,
                flags: e.flags
            )
        }
        if f.userData == ScrollGestureEvents.glyoEventSourceUserData { return passed }
        // A diverted Logitech hi-res wheel (Glyo posted it): a fraction of a notch, tagged with its mouse.
        let hiResSender = DivertedInput.mainWheelSender(userData: f.userData)
        var fromHiRes = false
        var taggedSender: UInt64 = 0
        if let hiResSender {
            fromHiRes = true
            taggedSender = hiResSender
        }
        // Trackpads and the Magic Mouse send continuous scrolling with gesture phases: already smooth, left alone.
        // Logi Options+ (when it has taken over a Logitech wheel) re-posts the wheel as continuous events with
        // no phase at all. Those are wheel ticks in disguise, so they're smoothed like any wheel (bug, Nov 9, 2026).
        var reposted = false
        if f.continuous != 0 {
            if f.scrollPhase != 0 { return passed }
            if f.momentumPhase != 0 { return passed }
            let sender: UInt64 = _unsafePerformance {
                glyo_event_sender_id(Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue())
            }
            if !isRepostedWheel(scrollPhase: f.scrollPhase, momentumPhase: f.momentumPhase, senderID: sender) { return passed }
            reposted = true
        }
        noteWheel(y: Double(f.lineY) + f.fixedY, x: Double(f.lineX) + f.fixedX)
        // For layers that step once per notch (ring, button layers, volume): worked out once per event, so a
        // hi-res step is counted once. 0 while a hi-res notch is still gathering.
        let layerStep = layerLines(wheelTickLines(line: f.lineY, fixed: f.fixedY), hiRes: fromHiRes)

        // The action ring is open (M6): the wheel turns its dial or moves its highlight, not the app underneath.
        if shared.ringCapturesWheel.load() != 0 {
            let lines = layerStep
            if lines != 0 {
                shared.actions.push(ActionMessage(generation: 0, action: 0, layer: ActionMessage.ringScrollLayer,
                                                  direction: lines > 0 ? 1 : -1).packed)
            }
            return nil
        }

        // Profiles for one mouse or one display (M6): pick that variant for this event.
        var variantSender: UInt64 = 0
        if snapshot._withUnsafeGuaranteedRef({ $0.hasVariants }) {
            if fromHiRes {
                variantSender = taggedSender
            } else if f.userData != DivertedInput.thumbWheelUserData {
                if !reposted {
                    variantSender = _unsafePerformance {
                        glyo_event_sender_id(Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue())
                    }
                }
            }
            let x = Double(f.location.x), y = Double(f.location.y), sender = variantSender
            if let child = snapshot._withUnsafeGuaranteedRef({ $0.variant(sender: sender, x: x, y: y) }) {
                snapshot = Unmanaged<RuntimeSnapshot>.fromOpaque(child)
            }
            if snapshot._withUnsafeGuaranteedRef({ $0.passThrough }) {
                if fromHiRes { return passHiResAsTick(wheelTickLines(line: f.lineY, fixed: f.fixedY), eventBits: eventBits) }
                return passed
            }
            let bits = UInt64(UInt(bitPattern: snapshot.toOpaque()))
            if bits != scrollVariantBits {
                scrollVariantBits = bits
                if let driverRef {
                    let parameters = snapshot._withUnsafeGuaranteedRef { $0.scroll }
                    driverRef._withUnsafeGuaranteedRef { $0.setParameters(parameters) }
                }
            }
        }

        // The diverted Logitech thumb wheel (M4): Glyo made this event from HID++ input and already applied
        // that mouse's reverse setting. It either scrolls horizontally or drives the thumb wheel's layer.
        let fromThumbWheel = f.userData == DivertedInput.thumbWheelUserData
        if fromThumbWheel {
            let layer = snapshot._withUnsafeGuaranteedRef { $0.thumbWheelLayer }
            let lines = wheelTickLines(line: f.lineX, fixed: f.fixedX)
            if layer != 0, lines != 0, let buttonsRef, buttonsRef._withUnsafeGuaranteedRef({ $0.isReady }) {
                buttonsRef._withUnsafeGuaranteedRef { $0.thumbWheelStep(layer: layer, lines: lines, ticks: ticks) }
                return nil
            }
        }

        // A video in front (Nov 13, Ashik's ask): the mouse's own horizontal wheel (a tilt wheel, or the MX thumb
        // wheel when Glyo hasn't diverted it) seeks the video instead of scrolling sideways.
        if !fromThumbWheel {
            let seekLayer = snapshot._withUnsafeGuaranteedRef { $0.horizontalWheelLayer }
            if seekLayer != 0, f.lineY == 0, f.fixedY == 0 {
                let lines = wheelTickLines(line: f.lineX, fixed: f.fixedX)
                if lines != 0, let buttonsRef, buttonsRef._withUnsafeGuaranteedRef({ $0.isReady }) {
                    buttonsRef._withUnsafeGuaranteedRef { $0.thumbWheelStep(layer: seekLayer, lines: lines, ticks: ticks) }
                    return nil
                }
            }
        }

        // Which mouse sent it? Only looked up when some mouse has its own settings.
        // A re-posted wheel has no device behind it (sender 0), so it always uses the default settings.
        let needsLookup = !fromThumbWheel && !reposted && snapshot._withUnsafeGuaranteedRef { $0.needsSenderLookup }
        var flags = snapshot._withUnsafeGuaranteedRef { $0.defaultFlags }
        if fromThumbWheel { flags = DeviceScrollFlags(rawValue: flags.rawValue & ~UInt8(1 << 2)) }   // reverseHorizontal
        if needsLookup {
            var sender = variantSender
            if fromHiRes {
                sender = taggedSender
            } else if sender == 0 {
                sender = _unsafePerformance {
                    glyo_event_sender_id(Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue())
                }
            }
            shared.lastScrollSender.store(sender)
            flags = snapshot._withUnsafeGuaranteedRef { $0.flags(forSender: sender) }
        }
        let reverseY = flags.reversesVertical
        let reverseX = flags.reversesHorizontal

        // A held button can turn the wheel into a layer (zoom, volume, ...) before normal scrolling.
        // A hi-res fraction goes in too (as 0 lines): it's swallowed while a layer is held, and does nothing else.
        if let buttonsRef, snapshot._withUnsafeGuaranteedRef({ $0.hasButtonBindings }) {
            let lines = layerStep
            if lines != 0 || fromHiRes, buttonsRef._withUnsafeGuaranteedRef({ $0.wheel(lines: lines, ticks: ticks) }) { return nil }
        }

        // Over a video player (Nov 17, Ashik's ask): the vertical wheel turns the volume instead of scrolling the
        // page. Only over the player itself, so the rest of the page (comments, the side list) still scrolls.
        // A page scroll under way keeps the wheel when a video slides under the pointer, until a pause.
        if !fromThumbWheel, f.lineX == 0, f.fixedX == 0 {
            let x = Double(f.location.x), y = Double(f.location.y)
            var moving = false
            if let driverRef { moving = driverRef._withUnsafeGuaranteedRef { $0.isMovingPage } }
            let waits = shared.videoWaitsForPause.load() != 0
            let region = shared.videoRegion.load()
            var overVideo = region != 0
            if overVideo { overVideo = videoRegionContains(region, x: x, y: y) }
            if overVideo, waits { overVideo = !pageScroll.continues(x: x, y: y, ticks: ticks, moving: moving) }
            if overVideo {
                let lines = layerStep
                if lines != 0 || fromHiRes, let buttonsRef, buttonsRef._withUnsafeGuaranteedRef({ $0.isReady }) {
                    // Hi-res fractions over the player are swallowed until a whole notch turns the volume.
                    if lines != 0 {
                        buttonsRef._withUnsafeGuaranteedRef { $0.thumbWheelStep(layer: WheelLayerCode.volume, lines: lines, ticks: ticks) }
                    }
                    return nil
                }
            }
            if wheelTickLines(line: f.lineY, fixed: f.fixedY) != 0 {
                pageScroll.note(x: x, y: y, ticks: ticks, moving: moving)
                // Part of a notch that scrolled the page mustn't count toward the first volume step later.
                if waits { hiResLayerNotches = 0 }
            }
        }

        guard flags.isSmooth, let driverRef, driverRef._withUnsafeGuaranteedRef({ $0.isReady }) else {
            // Smoothing off for this mouse: pass the tick through, flipped if this mouse is reversed.
            if fromHiRes {
                guard let tick = passHiResAsTick(wheelTickLines(line: f.lineY, fixed: f.fixedY), eventBits: eventBits) else { return nil }
                if reverseY {
                    _unsafePerformance { flipScrollEvent(Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue(), y: true, x: false) }
                }
                return tick
            }
            if reverseY || reverseX {
                _unsafePerformance { flipScrollEvent(Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue(), y: reverseY, x: reverseX) }
            }
            return passed
        }

        // One event is one tick per axis. Line counts above 1 are macOS's own acceleration, which Glyo
        // replaces with its own curve. A hi-res wheel that reports only fractions keeps its fraction.
        // A hi-res step is part of a notch: the engine counts speed in whole notches.
        let rawY = wheelTickLines(line: f.lineY, fixed: f.fixedY)
        var notchY = 1.0
        var notchX = 1.0
        if fromHiRes { notchY = rawY < 0 ? -rawY : rawY }
        var linesY = rawY * (reverseY ? -1 : 1)
        var linesX = wheelTickLines(line: f.lineX, fixed: f.fixedX) * (reverseX ? -1 : 1)
        if linesY == 0 && linesX == 0 { return passed }

        // Modifier layers (PRD F2): held keys change this scroll, and are removed from what apps see,
        // so for example ⌥ for precision doesn't also trigger an app's ⌥-scroll behaviour.
        var outFlags = f.flags.rawValue
        let precision = snapshot._withUnsafeGuaranteedRef { $0.precisionMask }
        let turbo = snapshot._withUnsafeGuaranteedRef { $0.turboMask }
        let horizontal = snapshot._withUnsafeGuaranteedRef { $0.horizontalMask }
        if precision != 0, outFlags & precision == precision {
            linesY *= 0.3
            linesX *= 0.3
            outFlags &= ~precision
        }
        if turbo != 0, outFlags & turbo == turbo {
            linesY *= 3
            linesX *= 3
            outFlags &= ~turbo
        }
        if horizontal != 0, outFlags & horizontal == horizontal, linesX == 0 {
            linesX = linesY
            linesY = 0
            notchX = notchY
            notchY = 1
            outFlags &= ~horizontal
        }
        let postFlags = CGEventFlags(rawValue: outFlags)
        driverRef._withUnsafeGuaranteedRef {
            $0.input(linesY: linesY, linesX: linesX, ticks: ticks, location: f.location, flags: postFlags, notchY: notchY, notchX: notchX)
        }
        return nil
    }

    /// Middle, back, forward and extra buttons (PRD F4, F5, F6). Left and right are never touched.
    /// Unbound buttons pass straight through.
    ///
    /// Virtual Logitech buttons (M4) arrive as events Glyo posted itself, tagged `DivertedInput.buttonUserData`.
    /// They go through the same recognizer, but are never passed on: apps must never see button 24+.
    @inline(__always)
    private func handleButton(type: CGEventType, event: CGEvent, ticks: UInt64) -> Unmanaged<CGEvent>? {
        let passed = Unmanaged.passUnretained(event)
        let eventBits = passed.toOpaque()
        let fields: (button: Int64, userData: Int64, dx: Int64, dy: Int64, location: CGPoint) = _unsafePerformance {
            let e = Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue()
            return (e.getIntegerValueField(.mouseEventButtonNumber), e.getIntegerValueField(.eventSourceUserData),
                    e.getIntegerValueField(.mouseEventDeltaX), e.getIntegerValueField(.mouseEventDeltaY), e.location)
        }
        if fields.userData == ScrollGestureEvents.glyoEventSourceUserData { return passed }
        // Virtual buttons carry the mouse they came from (0 if unknown); real buttons are asked at the press.
        let virtualSender = DivertedInput.virtualButtonSender(userData: fields.userData)
        let virtual = virtualSender != nil
        // What "leave it alone" means for this event: virtual buttons are dropped instead.
        let untouched: Unmanaged<CGEvent>? = virtual ? nil : passed
        if type != .otherMouseDragged { notePress(button: fields.button, down: type == .otherMouseDown) }

        guard fields.button >= 2, fields.button < 32 else { return untouched }
        return routeButton(type: type, button: UInt8(truncatingIfNeeded: fields.button), dx: fields.dx, dy: fields.dy,
                           location: fields.location, ticks: ticks, untouched: untouched, eventBits: eventBits, canReplace: !virtual,
                           knownSender: virtualSender)
    }

    /// A keystroke that a mouse button sends (M5). Everything that isn't a learned, bound mouse key-button
    /// leaves untouched right away.
    @inline(__always)
    private func handleKey(down: Bool, event: CGEvent, ticks: UInt64) -> Unmanaged<CGEvent>? {
        let passed = Unmanaged.passUnretained(event)
        guard let raw = UnsafeRawPointer(bitPattern: UInt(adoptedSnapshotBits)) else { return passed }
        let snapshot = Unmanaged<RuntimeSnapshot>.fromOpaque(raw)
        let known = snapshot._withUnsafeGuaranteedRef { $0.keyButtonCount } > 0
        // With Glyo off or no key-buttons set for this app, only one that's still held matters: the app never saw
        // its press, so it gets neither the key's repeats nor its release.
        var onlyHeld = passThrough
        if !known { onlyHeld = true }
        if onlyHeld {
            guard let buttonsRef, buttonsRef._withUnsafeGuaranteedRef({ $0.holdsKeyButton }) else { return passed }
        }
        let eventBits = passed.toOpaque()
        let fields: (keyCode: Int64, userData: Int64, repeating: Int64, location: CGPoint) = _unsafePerformance {
            let e = Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue()
            return (e.getIntegerValueField(.keyboardEventKeycode), e.getIntegerValueField(.eventSourceUserData),
                    e.getIntegerValueField(.keyboardEventAutorepeat), e.location)
        }
        if fields.userData == ScrollGestureEvents.glyoEventSourceUserData { return passed }
        let sender: UInt64 = _unsafePerformance { glyo_event_sender_id(Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue()) }
        let code = UInt16(truncatingIfNeeded: fields.keyCode)
        var held: UInt8 = 0
        if let buttonsRef { held = buttonsRef._withUnsafeGuaranteedRef { $0.ownedKeyButton(code, sender: sender) } }
        var freshPress = down
        if fields.repeating != 0 { freshPress = false }
        var button: UInt8 = freshPress ? 0 : held
        if button == 0, !passThrough { button = snapshot._withUnsafeGuaranteedRef { $0.keyButton(sender: sender, keyCode: code) } }
        guard button != 0 else {
            if freshPress, held != 0, let buttonsRef { buttonsRef._withUnsafeGuaranteedRef { $0.forget(held, ticks: ticks) } }
            return passed
        }
        shared.eventsSeen.increment()
        if fields.repeating != 0 { return nil }   // held key-button: the recognizer times holds itself
        notePress(button: Int64(button), down: down)
        if let buttonsRef, down {
            buttonsRef._withUnsafeGuaranteedRef { $0.noteKeyCode(code, sender: sender, forButton: button) }
        }
        return routeButton(type: down ? .otherMouseDown : .otherMouseUp, button: button, dx: 0, dy: 0,
                           location: fields.location, ticks: ticks, untouched: passed, eventBits: eventBits, canReplace: false)
    }

    /// The shared part of button handling: real buttons, virtual Logitech buttons and mouse key-buttons.
    @inline(__always)
    private func routeButton(type: CGEventType, button: UInt8, dx: Int64, dy: Int64, location: CGPoint, ticks: UInt64,
                             untouched: Unmanaged<CGEvent>?, eventBits: UnsafeMutableRawPointer, canReplace: Bool,
                             knownSender: UInt64? = nil) -> Unmanaged<CGEvent>? {
        guard let buttonsRef, buttonsRef._withUnsafeGuaranteedRef({ $0.isReady }),
              let raw = UnsafeRawPointer(bitPattern: UInt(adoptedSnapshotBits)) else { return untouched }
        // The rest of a press Glyo took (its drags and release) goes to the recognizer even if the app in front has
        // changed to one where Glyo is off or has no buttons. The app never saw the press.
        // A new press of a button Glyo still thinks is held means its release got lost.
        let owned = buttonsRef._withUnsafeGuaranteedRef { $0.owns(button) }
        let isDown = type == .otherMouseDown
        if passThrough {
            if isDown {
                if owned { buttonsRef._withUnsafeGuaranteedRef { $0.forget(button, ticks: ticks) } }
                return untouched
            }
            if !owned { return untouched }
        }
        var snapshot = Unmanaged<RuntimeSnapshot>.fromOpaque(raw)
        let hasVariants = snapshot._withUnsafeGuaranteedRef { $0.hasVariants }
        if !hasVariants, !snapshot._withUnsafeGuaranteedRef({ $0.hasButtonBindings }) {
            if isDown {
                if owned { buttonsRef._withUnsafeGuaranteedRef { $0.forget(button, ticks: ticks) } }
                return untouched
            }
            if !owned { return untouched }
        }
        let fields = (button: Int64(button), dx: dx, dy: dy, location: location)

        let decision: ButtonRecognizer.Decision
        switch type {
        case .otherMouseDown:
            // Profiles for one mouse or one display (M6): the press decides the variant. The recognizer keeps
            // these triggers until release, so moving to another display mid-drag can't mix two profiles.
            if hasVariants {
                // Glyo posts virtual Logitech buttons itself, so their event has no sender; the tag carries it.
                var sender: UInt64 = 0
                if let knownSender {
                    sender = knownSender
                } else {
                    sender = _unsafePerformance {
                        glyo_event_sender_id(Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue())
                    }
                }
                let x = Double(location.x), y = Double(location.y)
                if let child = snapshot._withUnsafeGuaranteedRef({ $0.variant(sender: sender, x: x, y: y) }) {
                    snapshot = Unmanaged<RuntimeSnapshot>.fromOpaque(child)
                }
                if snapshot._withUnsafeGuaranteedRef({ $0.passThrough }) {
                    if owned { buttonsRef._withUnsafeGuaranteedRef { $0.forget(button, ticks: ticks) } }
                    return untouched
                }
            }
            let ringOpen = shared.ringCapturesWheel.load() != 0
            let triggers = snapshot._withUnsafeGuaranteedRef { $0.triggers(forButton: fields.button) }
            let held = buttonsRef._withUnsafeGuaranteedRef { $0.activeButton }
            let chord = held != 0 ? snapshot._withUnsafeGuaranteedRef { $0.chordAction(held, button) } : 0
            decision = buttonsRef._withUnsafeGuaranteedRef {
                $0.down(button: button, triggers: triggers, chordAction: chord, holdIsOpen: ringOpen, ticks: ticks,
                        location: fields.location)
            }
        case .otherMouseUp:
            decision = buttonsRef._withUnsafeGuaranteedRef { $0.up(button: button, ticks: ticks, location: fields.location) }
        default:
            decision = buttonsRef._withUnsafeGuaranteedRef {
                $0.drag(deltaX: Double(fields.dx), deltaY: Double(fields.dy), ticks: ticks, location: fields.location)
            }
        }
        switch decision {
        case .pass:
            return untouched
        case .swallow:
            return nil
        case .replaceWithDown(let pressed):
            if !canReplace { return untouched }
            // This drag event becomes the button's press, so the app sees press, drags, release. With two buttons held,
            // the drag may carry the other one's number.
            _unsafePerformance {
                let e = Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue()
                e.type = .otherMouseDown
                e.setIntegerValueField(.mouseEventButtonNumber, value: Int64(pressed))
            }
            return untouched
        }
    }


    @inline(__always)
    private func handleTimeout(atTicks ticks: UInt64) {
        guard shared.desiredEnabled.load() == 1, shared.watchdogHolding.load() == 0 else { return }
        switch recovery.tapDisabledByTimeout(at: ticks) {
        case .reenable:
            // Rare path (macOS just switched the tap off). The call itself is a message to the window server.
            let portBits = self.portBits
            _unsafePerformance {
                if let portBits {
                    CGEvent.tapEnable(tap: Unmanaged<CFMachPort>.fromOpaque(portBits).takeUnretainedValue(), enable: true)
                }
            }
            shared.tapReenables.increment()
        case .giveUp:
            shared.recoveryGaveUp.store(1)
        }
    }

    /// Adopts a newly published snapshot. The main thread owns the object, so we read it through an
    /// unmanaged reference: no retain or release, so it can never be freed on this thread (upgrade 4).
    @inline(__always)
    private func adoptLatestSnapshot() {
        let bits = shared.snapshotSlot.load()
        guard bits != adoptedSnapshotBits, let raw = UnsafeRawPointer(bitPattern: UInt(bits)) else { return }
        adoptedSnapshotBits = bits
        let snapshot = Unmanaged<RuntimeSnapshot>.fromOpaque(raw)
        passThrough = snapshot._withUnsafeGuaranteedRef { $0.passThrough }
        if let driverRef {
            let parameters = snapshot._withUnsafeGuaranteedRef { $0.scroll }
            driverRef._withUnsafeGuaranteedRef { $0.setParameters(parameters) }
        }
        scrollVariantBits = bits
        if let buttonsRef {
            let generation = snapshot._withUnsafeGuaranteedRef { $0.generation }
            buttonsRef._withUnsafeGuaranteedRef { $0.setGeneration(generation) }
        }
        shared.adoptedGeneration.store(snapshot._withUnsafeGuaranteedRef { $0.generation })
    }
}

/// Main-thread side of the snapshot hand-off.
///
/// It keeps every published snapshot alive until the RT thread has moved past it, then frees it
/// here on the main thread.
@MainActor
public final class SnapshotPublisher {
    private let shared: RTShared
    private var generation: UInt64 = 0
    private var live: [RuntimeSnapshot] = []

    public init(shared: RTShared) {
        self.shared = shared
    }

    public var liveCount: Int { live.count }

    public func publish(passThrough: Bool) {
        publish(RuntimeConfig(passThrough: passThrough))
    }

    public func publish(_ config: RuntimeConfig) {
        generation += 1
        let snapshot = RuntimeSnapshot(generation: generation, config: config)
        live.append(snapshot)
        shared.snapshotSlot.store(UInt64(UInt(bitPattern: Unmanaged.passUnretained(snapshot).toOpaque())))
        collectRetired()
    }

    /// Frees snapshots older than the one the RT thread is using.
    public var currentGeneration: UInt64 { generation }

    public func collectRetired() {
        let adopted = shared.adoptedGeneration.load()
        live.removeAll { $0.generation < adopted }
    }
}

/// Adds a hi-res step (a fraction of a notch) to `gathered` and returns ±1 once a whole notch is reached, else 0.
/// A change of direction starts again. For things that move once per notch (layers, plain ticks for apps).
@inline(__always)
func wholeNotchStep(_ lines: Double, gathered: inout Double) -> Double {
    if lines == 0 { return 0 }
    if lines > 0, gathered < 0 { gathered = 0 }
    if lines < 0, gathered > 0 { gathered = 0 }
    gathered += lines
    if gathered >= 0.999 {
        gathered = max(gathered - 1, 0)
        return 1
    }
    if gathered <= -0.999 {
        gathered = min(gathered + 1, 0)
        return -1
    }
    return 0
}

/// Lines for one wheel event: one tick in the event's direction. A free function rather than a static
/// method, because touching a class's metatype is something the no-lock check rejects.
@inline(__always)
func wheelTickLines(line: Int64, fixed: Double) -> Double {
    if line != 0 { return line > 0 ? 1 : -1 }
    guard fixed != 0, fixed.isFinite else { return 0 }
    return min(max(fixed, -1), 1)
}

/// True for scroll input that software re-posted on a wheel's behalf: marked continuous, but with no gesture or
/// momentum phase and no HID device behind it. Logi Options+ does this for a Logitech wheel it has taken over
/// over HID++. Real trackpads and the Magic Mouse always carry a phase; real wheels have a sender.
/// (Written with plain `if`s: `&&` takes an autoclosure, which the no-lock check can reject.)
@inline(__always)
func isRepostedWheel(scrollPhase: Int64, momentumPhase: Int64, senderID: UInt64) -> Bool {
    if scrollPhase != 0 { return false }
    if momentumPhase != 0 { return false }
    return senderID == 0
}

/// Reverses a wheel event in place (all delta fields, so every app sees the same direction).
func flipScrollEvent(_ event: CGEvent, y: Bool, x: Bool) {
    if y {
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1))
    }
    if x {
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2))
    }
}
