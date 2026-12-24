import AppKit
import CoreGraphics
import GestureEmulation
import GlyoModel
import QuartzCore
import ScrollEngine

/// Runs the scroll engine on the RT thread: wheel ticks come in from the tap, and frames go out on
/// the display link of the screen under the pointer (upgrade 3) as trackpad-style events.
///
/// Everything here is touched only on the RT thread. The input path (`input`) is part of the tap's
/// `@_noLocks` hot path, so its state lives in raw memory allocated once: no reference counting,
/// no allocation. The frame path (`step`) may create the CGEvents it posts. That's the one allowed
/// exception (CLAUDE.md).
public final class ScrollDriver: NSObject, @unchecked Sendable {
    static let maxDisplays = 16

    private let engine: UnsafeMutablePointer<ScrollEngine>
    private let displayIDs: UnsafeMutablePointer<CGDirectDisplayID>
    private let links: UnsafeMutablePointer<Unmanaged<CADisplayLink>?>
    private let state: UnsafeMutablePointer<State>
    /// Owns the links (RT thread only, never read on the hot path).
    private var ownedLinks: [CADisplayLink] = []
    private var fallbackTimer: CFRunLoopTimer?
    private let shared: RTShared
    /// Where the pointer is now (frame path only, so creating the CGEvent it reads from is allowed). Glyo's output
    /// is stamped with this, never with where the wheel was turned: macOS moves the pointer to a posted scroll
    /// event's location, so a stale one held the pointer in place for a whole glide (bug, Nov 11, 2026).
    /// Replaceable in tests.
    var currentPointerLocation: () -> CGPoint = { CGEvent(source: nil)?.location ?? .zero }

    struct State {
        var linkCount = 0
        var activeIndex = -1
        var running = false
        var location = CGPoint.zero
        var flags = CGEventFlags()
        var residualX = 0.0
        var residualY = 0.0
        var secondsPerTick = 0.0
        /// The fallback timer as a plain pointer (no reference counting on the hot path).
        var fallbackTimer: UnsafeMutableRawPointer?
        var hasFallback = false
    }

    init(shared: RTShared) {
        self.shared = shared
        engine = .allocate(capacity: 1)
        engine.initialize(to: ScrollEngine(parameters: .natural))
        displayIDs = .allocate(capacity: Self.maxDisplays)
        displayIDs.initialize(repeating: 0, count: Self.maxDisplays)
        links = .allocate(capacity: Self.maxDisplays)
        links.initialize(repeating: nil, count: Self.maxDisplays)
        state = .allocate(capacity: 1)
        var initial = State()
        initial.secondsPerTick = Double(MachClock.timebase.numer) / Double(MachClock.timebase.denom) / 1e9
        state.initialize(to: initial)
        super.init()
    }

    deinit {
        engine.deinitialize(count: 1)
        engine.deallocate()
        displayIDs.deallocate()
        links.deallocate()
        state.deallocate()
    }

    // MARK: Hot path (called from the tap callback)

    /// False until a display link (or the fallback timer) exists. Until then, ticks pass through unsmoothed.
    /// (Written without `||`: its right side is an autoclosure that captures `self` and so retains it,
    /// which the no-lock check rejects.)
    @inline(__always)
    var isReady: Bool {
        if state.pointee.linkCount > 0 { return true }
        return state.pointee.hasFallback
    }

    /// True while Glyo is still moving the page: easing a step, or gliding.
    @inline(__always)
    var isMovingPage: Bool { state.pointee.running }

    /// New physics from a newly adopted snapshot. It's applied right away, because the engine reads the
    /// parameters each step.
    @inline(__always)
    func setParameters(_ parameters: ScrollParameters) {
        engine.pointee.parameters = parameters
    }

    /// One wheel event. `lines` are signed per axis (already reversed if the device asks for it). `notchY` and
    /// `notchX` are how much of one wheel notch each part is (1, or a fraction for a hi-res wheel; a hi-res step
    /// moved sideways by the horizontal modifier keeps its fraction).
    @inline(__always)
    func input(linesY: Double, linesX: Double, ticks: UInt64, location: CGPoint, flags: CGEventFlags,
               notchY: Double = 1, notchX: Double = 1) {
        let time = Double(ticks) * state.pointee.secondsPerTick
        if linesY != 0 { engine.pointee.tick(axis: .vertical, lines: linesY, at: time, notch: notchY) }
        if linesX != 0 { engine.pointee.tick(axis: .horizontal, lines: linesX, at: time, notch: notchX) }
        state.pointee.location = location
        state.pointee.flags = flags
        selectLink(for: location)
        resume()
    }

    /// Drag to pan: pointer movement becomes scrolling (PRD F5).
    @inline(__always)
    func pan(deltaX: Double, deltaY: Double, ticks: UInt64, location: CGPoint) {
        engine.pointee.pan(deltaX: deltaX, deltaY: deltaY, at: Double(ticks) * state.pointee.secondsPerTick)
        state.pointee.location = location
        state.pointee.flags = CGEventFlags(rawValue: 0)   // not `[]`: the array-literal init is generic
        selectLink(for: location)
        resume()
    }

    @inline(__always)
    func panRelease(ticks: UInt64) {
        engine.pointee.panRelease(at: Double(ticks) * state.pointee.secondsPerTick)
        resume()
    }

    /// Uses the display link of the screen the pointer is on, so frames match that screen's refresh rate.
    @inline(__always)
    private func selectLink(for location: CGPoint) {
        let count = state.pointee.linkCount
        guard count > 0 else { return }
        var display: CGDirectDisplayID = 0
        var found: UInt32 = 0
        _ = _unsafePerformance { CGGetDisplaysWithPoint(location, 1, &display, &found) }
        var index = state.pointee.activeIndex >= 0 ? state.pointee.activeIndex : 0
        if found > 0 {
            var i = 0
            while i < count {
                if displayIDs[i] == display { index = i; break }
                i += 1
            }
        }
        if index != state.pointee.activeIndex {
            if state.pointee.running { setLinkPaused(state.pointee.activeIndex, true) }
            state.pointee.activeIndex = index
            if state.pointee.running { setLinkPaused(index, false) }
        }
    }

    @inline(__always)
    private func resume() {
        guard !state.pointee.running else { return }
        state.pointee.running = true
        if state.pointee.activeIndex >= 0 {
            setLinkPaused(state.pointee.activeIndex, false)
        } else if state.pointee.hasFallback {
            let state = self.state
            _unsafePerformance {
                if let timer = state.pointee.fallbackTimer {
                    CFRunLoopTimerSetNextFireDate(Unmanaged<CFRunLoopTimer>.fromOpaque(timer).takeUnretainedValue(), CFAbsoluteTimeGetCurrent())
                }
            }
        }
    }

    @inline(__always)
    private func setLinkPaused(_ index: Int, _ paused: Bool) {
        guard index >= 0, index < state.pointee.linkCount else { return }
        let links = self.links
        // A property write on CADisplayLink: an Objective-C message, with no allocation.
        _unsafePerformance { links[index]?.takeUnretainedValue().isPaused = paused }
    }


    // MARK: Frames (display link callback, RT thread)

    @objc func step(_ link: CADisplayLink) {
        produceFrame(at: link.targetTimestamp)
    }

    private func produceFrame(at time: Double) {
        let output = engine.pointee.frame(at: time)
        if let frame = output.first { post(frame) }
        if let frame = output.second { post(frame) }
        if !engine.pointee.isActive { pause() }
    }

    func pause() {
        state.pointee.running = false
        setLinkPaused(state.pointee.activeIndex, true)
        if let timer = fallbackTimer { CFRunLoopTimerSetNextFireDate(timer, .greatestFiniteMagnitude) }
        state.pointee.residualX = 0
        state.pointee.residualY = 0
    }

    private func post(_ frame: ScrollEngine.Frame) {
        // Whole pixels for apps that read integer deltas. The fraction carries over, so totals stay exact.
        state.pointee.residualX += frame.deltaX
        state.pointee.residualY += frame.deltaY
        let pixelX = state.pointee.residualX.rounded(.towardZero)
        let pixelY = state.pointee.residualY.rounded(.towardZero)
        state.pointee.residualX -= pixelX
        state.pointee.residualY -= pixelY

        let flags = state.pointee.flags
        switch frame.scrollPhase {
        case 1:
            ScrollGestureEvents.series(started: true, flags: flags)?.post(tap: .cgSessionEventTap)
            ScrollGestureEvents.gesture(phase: .began, deltaX: frame.deltaX, deltaY: frame.deltaY, flags: flags)?.post(tap: .cgSessionEventTap)
        case 2:
            ScrollGestureEvents.gesture(phase: .changed, deltaX: frame.deltaX, deltaY: frame.deltaY, flags: flags)?.post(tap: .cgSessionEventTap)
        case 4, 8:
            ScrollGestureEvents.gesture(phase: frame.scrollPhase == 4 ? .ended : .cancelled, deltaX: 0, deltaY: 0, flags: flags)?.post(tap: .cgSessionEventTap)
        default:
            break
        }
        if let event = outputEvent(deltaX: frame.deltaX, deltaY: frame.deltaY, pointX: Int32(pixelX), pointY: Int32(pixelY),
                                   scrollPhase: frame.scrollPhase, momentumPhase: frame.momentumPhase, flags: flags) {
            shared.recorder.captureOutput(event, timestampTicks: MachClock.now())
            event.post(tap: .cgSessionEventTap)
        }
        if frame.scrollPhase == 4 || frame.scrollPhase == 8 {
            ScrollGestureEvents.series(started: false, flags: flags)?.post(tap: .cgSessionEventTap)
        }
    }

    /// The scroll event for one frame, stamped with the pointer's current position (see `currentPointerLocation`).
    func outputEvent(deltaX: Double, deltaY: Double, pointX: Int32, pointY: Int32,
                     scrollPhase: Int64, momentumPhase: Int64, flags: CGEventFlags) -> CGEvent? {
        ScrollGestureEvents.scrollWheel(
            deltaX: deltaX, deltaY: deltaY, pointX: pointX, pointY: pointY,
            scrollPhase: scrollPhase, momentumPhase: momentumPhase, location: currentPointerLocation(), flags: flags
        )
    }

    // MARK: Control (RT thread, rare)

    /// Replaces the display links (at start, and when screens change). Must run on the RT thread.
    func installLinks(_ entries: [(display: CGDirectDisplayID, link: CADisplayLink)]) {
        for link in ownedLinks { link.invalidate() }
        ownedLinks = []
        let count = min(entries.count, Self.maxDisplays)
        for i in 0..<Self.maxDisplays { links[i] = nil }
        for (i, entry) in entries.prefix(count).enumerated() {
            entry.link.isPaused = true
            entry.link.add(to: .current, forMode: .common)
            ownedLinks.append(entry.link)
            displayIDs[i] = entry.display
            links[i] = Unmanaged.passUnretained(entry.link)
        }
        state.pointee.linkCount = count
        state.pointee.activeIndex = count > 0 ? 0 : -1
        if state.pointee.running, count > 0 { setLinkPaused(0, false) }
        if count == 0, fallbackTimer == nil { installFallbackTimer() }
    }

    /// 120 Hz timer for the rare case with no display link (for example during a display change).
    private func installFallbackTimer() {
        let timer = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, .greatestFiniteMagnitude, 1.0 / 120, 0, 0) { [weak self] _ in
            guard let self else { return }
            self.produceFrame(at: Double(MachClock.now()) * self.state.pointee.secondsPerTick)
        }
        if let timer {
            CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .commonModes)
            fallbackTimer = timer
            state.pointee.fallbackTimer = Unmanaged.passUnretained(timer).toOpaque()
            state.pointee.hasFallback = true
        }
    }

    /// Ends any gesture in progress (pause, emergency off, quit), so no app thinks a finger is still down.
    func cancel() {
        if let frame = engine.pointee.cancel() { post(frame) }
        pause()
    }
}
