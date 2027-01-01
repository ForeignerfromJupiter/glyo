import AppKit
import GlyoModel
import PointerEffects
import os

/// Draws the light around the pointer. It listens for moves and clicks the way any app may (never on the event
/// tap's thread), draws while something moves, at the display's own rate, and then stops. With nothing on there's
/// no window, no listener and no clock.
@MainActor
final class EffectsController {
    /// Wheel steps so far, counted by the input path: up, down, left, right. Nil while that isn't running.
    var wheelSteps: (() -> [UInt64]?)?

    private var motion = PointerMotion(effects: [])
    private(set) var canvases: [EffectsCanvas] = []
    private var listeners: [Any] = [], moves: [Any] = []
    private var listensToWheel = false
    private(set) var link: CADisplayLink?
    /// The display that sets the pace: the one the pointer is on.
    private weak var paceMaker: EffectsCanvas?
    private var lastSteps: [UInt64]?
    private var hide: DispatchWorkItem?
    private var screens: [NSScreen] = []
    private static let patience = 0.1
    private var lastTip = CGPoint.zero, lastMove = 0.0
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "pointer")
    /// A test's own pointer. The real one is never moved.
    var pretend: CGPoint?
    #if DEBUG
    /// Draws without opening a window, for pictures.
    static var staysOffScreen = false
    #endif
    private(set) var framesDrawn = 0
    #if DEBUG
    /// Seconds of processor time in all frames so far.
    private(set) var drawingTime = 0.0
    #endif

    /// What should be on now. An empty set puts everything out, the spotlight with its own end.
    func apply(_ effects: Set<PointerEffect>, spotlight: SpotlightSize) {
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard effects != motion.effects || spotlight.radius != motion.spotlightRadius || calm != motion.isCalm else { return }
        if motion.effects.isEmpty, !effects.isEmpty { motion = PointerMotion(effects: effects) }
        (motion.effects, motion.spotlightRadius, motion.isCalm) = (effects, spotlight.radius, calm)
        listen()
        if !effects.isEmpty || !canvases.isEmpty { wake() }
    }

    /// Everything at once, without an end: quitting.
    func stop() {
        motion.effects = []
        listen()
        finish()
    }

    /// Glyo put the pointer somewhere else (the ring does).
    func pointerJumped() {
        guard !motion.effects.isEmpty else { return }
        motion.jumped()
        wake()
    }

    /// Displays were added, removed or changed.
    func screensChanged() {
        guard !canvases.isEmpty else { return }
        finish()
        if !motion.effects.isEmpty { wake() }
    }

    // MARK: Listening

    /// Presses and the wheel are always heard. Moves only while nothing is drawn: a frame asks where the pointer is,
    /// and a fast mouse would wake Glyo hundreds of times a second for nothing.
    private func listen() {
        let wantsWheel = motion.effects.contains(.scroll)
        if !motion.effects.isEmpty, !listeners.isEmpty, wantsWheel == listensToWheel { return }
        listeners.forEach(NSEvent.removeMonitor)
        listeners = []
        listenToMoves(false)
        lastSteps = nil
        listensToWheel = wantsWheel
        guard !motion.effects.isEmpty else { return }
        var events: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp]
        if wantsWheel {
            events.insert(.scrollWheel)
            lastSteps = wheelSteps?()
        }
        listeners = monitors(events)
        listenToMoves(true)
    }

    var hearsMoves: Bool { !moves.isEmpty }

    private func listenToMoves(_ on: Bool) {
        guard on != !moves.isEmpty else { return }
        moves.forEach(NSEvent.removeMonitor)
        moves = on ? monitors([.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]) : []
    }

    /// Other apps' events, then Glyo's own windows'. Both only read.
    private func monitors(_ events: NSEvent.EventTypeMask) -> [Any] {
        [NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] e in MainActor.assumeIsolated { self?.saw(e) } },
         NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] e in
             MainActor.assumeIsolated { self?.saw(e) }
             return e
         }].compactMap { $0 }
    }

    private func saw(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown: press(at: tip, time: event.timestamp)
        case .leftMouseUp, .rightMouseUp: letGo(at: tip, time: event.timestamp, isSecondary: event.type == .rightMouseUp)
        case .scrollWheel: turned(event)
        default: moved()
        }
    }

    func moved() { if !motion.effects.isEmpty, motion.moved(to: tip) { wake() } }

    func press(at point: CGPoint, time: Double) {
        motion.pressed(at: point, time: time)
        wake()
    }

    func letGo(at point: CGPoint, time: Double, isSecondary: Bool) {
        for wave in motion.released(at: point, time: time, isSecondary: isSecondary) {
            makeCanvases()
            for canvas in canvases where canvas.frame.insetBy(dx: -50, dy: -50).contains(wave.middle) {
                canvas.open()
                canvas.send(wave, isCalm: motion.isCalm)
            }
        }
        wake()
    }

    /// The wheel's own steps are already counted by the input path. A smoothed scroll is many events for one step.
    private func turned(_ event: NSEvent) {
        if let now = wheelSteps?() {
            let was = lastSteps ?? now
            lastSteps = now
            let steps = zip(now, was).map { Double($0 &- $1) }
            turn(up: steps[0] - steps[1], right: steps[3] - steps[2], time: event.timestamp)
        } else if !event.hasPreciseScrollingDeltas, event.momentumPhase == [] {
            turn(up: event.scrollingDeltaY.sign == .minus ? -abs(event.scrollingDeltaY) : event.scrollingDeltaY, right: -event.scrollingDeltaX, time: event.timestamp)
        }
    }

    func turn(up: Double, right: Double, time: Double) {
        guard up != 0 || right != 0 else { return }
        motion.wheel(steps: abs(right) > abs(up) ? right : up, sideways: abs(right) > abs(up), time: time)
        wake()
    }

    // MARK: Drawing

    /// The main display's top on AppKit's plane, where y goes up.
    private static var top: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }

    private var tip: CGPoint {
        if let pretend { return pretend }
        let p = NSEvent.mouseLocation
        return CGPoint(x: p.x, y: Self.top - p.y)
    }

    private func makeCanvases() {
        guard canvases.isEmpty else { return }
        screens = NSScreen.screens
        canvases = screens.map { EffectsCanvas(screen: $0, top: Self.top) }
    }

    func wake() {
        hide?.cancel()
        hide = nil
        makeCanvases()
        let at = tip, home = canvases.firstIndex { $0.frame.contains(at) } ?? 0
        if canvases.indices.contains(home), link == nil || paceMaker !== canvases[home] {
            link?.invalidate()
            link = screens[home].displayLink(target: self, selector: #selector(tick(_:)))
            link?.add(to: .main, forMode: .common)
            paceMaker = canvases[home]
        }
        link?.isPaused = false
        listenToMoves(false)
    }

    @objc private func tick(_ link: CADisplayLink) { draw() }

    func draw() {
        framesDrawn += 1
        #if DEBUG
        let began = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        defer { drawingTime += Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - began) / 1e9 }
        #endif
        let at = tip, home = canvases.first { $0.frame.contains(at) }
        let scene = motion.frame(tip: at, time: ProcessInfo.processInfo.systemUptime, screen: home?.frame ?? canvases.first?.frame ?? .zero)
        for canvas in canvases {
            // The dark covers every display. Everything else is only where the pointer is, or reaches over an edge.
            guard canvas === home || scene.spotlight != nil || canvas.isInUse || scene.thread?.points.contains(where: canvas.frame.contains) == true else { continue }
            canvas.show(scene)
            if !scene.isEmpty { canvas.open() }
        }
        if let home, paceMaker !== home { wake() }
        // The hand may only have slowed down. Starting and stopping the clock for every move costs more than a few frames.
        let now = ProcessInfo.processInfo.systemUptime
        if scene.isMoving || at != lastTip { (lastTip, lastMove) = (at, now) }
        guard now - lastMove > Self.patience else { return }
        self.link?.isPaused = true
        if !motion.effects.isEmpty {
            listenToMoves(true)
            // It went on while nobody listened.
            if tip != at { moved() }
        }
        rest(scene.isEmpty)
    }

    /// Nothing moves. Windows with nothing in them go after a moment, so they're in nobody's way.
    private func rest(_ isEmpty: Bool) {
        guard isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.canvases.contains(where: \.isInUse) { return self.rest(true) }
            if self.motion.effects.isEmpty { self.finish() } else { self.canvases.forEach { $0.close() } }
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    /// Nothing is on any more: no windows, no clock.
    private func finish() {
        hide?.cancel()
        hide = nil
        link?.invalidate()
        link = nil
        canvases.forEach { $0.close() }
        canvases = []
        screens = []
    }
}
