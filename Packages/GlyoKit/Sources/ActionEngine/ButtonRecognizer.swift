import GlyoModel

/// Turns raw button, drag and wheel events into triggers (PRD F4, F5, F6): click, double click, hold,
/// chord, click-and-drag gestures, drag to pan, and button + wheel layers.
///
/// It's a fixed-size value type with no allocation and no OS calls, so it runs on the RT thread inside
/// the event tap and is unit-tested with a fake clock. The caller looks up each button's triggers
/// (from the snapshot) and acts on the returned decision and effects.
public struct ButtonRecognizer: Sendable {
    public struct Timing: Equatable, Sendable {
        public var doubleClickWindow = 0.25
        public var holdTime = 0.45
        /// Movement (points) before a press becomes a drag.
        public var dragThreshold = 14.0
        public init() {}
    }

    /// What to do with the event that was just handled.
    public enum Decision: Equatable, Sendable {
        /// Let it through unchanged (an unbound button, or a press that turned into an ordinary drag).
        case pass
        /// Glyo handled it; drop it.
        case swallow
        /// Turn this event into the button's "down" event and let it through. Used when a bound button
        /// turns out to be an ordinary drag: the app still gets a normal press followed by drags,
        /// with no new event created on the hot path.
        case replaceWithDown(button: UInt8)
    }

    public enum Effect: Equatable, Sendable {
        /// Perform an action (by number).
        case fire(UInt16)
        /// The press was an ordinary click after all: post a normal down and up for this button.
        case replayClick(button: UInt8)
        case panBegin
        case pan(dx: Double, dy: Double)
        case panEnd
        /// The wheel turned while a button with a wheel layer was held.
        case wheel(layer: UInt8, lines: Double)
        /// The button with an active wheel layer was released (ends zoom gestures, for example).
        case wheelLayerEnd(layer: UInt8)
        /// A button whose hold action fired was released (M6: the action ring chooses on release).
        case holdEnd
    }

    public struct Output: Equatable, Sendable {
        public var decision: Decision
        public var first: Effect?
        public var second: Effect?

        @inlinable init(_ decision: Decision, _ first: Effect? = nil, _ second: Effect? = nil) {
            self.decision = decision
            self.first = first
            self.second = second
        }
    }

    @usableFromInline enum Mode: Equatable, Sendable {
        case idle
        case pressed
        /// A gesture, hold or chord fired. Everything until release is swallowed.
        case consumed
        case panning
        /// An ordinary drag: let everything through until release.
        case passthrough
        /// The wheel was used as a layer while held.
        case wheelLayer
    }

    public var timing: Timing
    @usableFromInline var mode: Mode = .idle
    /// The current press fired its hold action, so its release is reported (`holdEnd`).
    @usableFromInline var holdFired = false

    /// Mode comparison written as a switch: the synthesized `==` isn't inlinable, and the RT thread's
    /// no-lock check needs to see every call.
    @inlinable func modeIs(_ other: Mode) -> Bool {
        switch (mode, other) {
        case (.idle, .idle), (.pressed, .pressed), (.consumed, .consumed),
             (.panning, .panning), (.passthrough, .passthrough), (.wheelLayer, .wheelLayer):
            return true
        default:
            return false
        }
    }
    @usableFromInline var active: UInt8 = 0
    @usableFromInline var triggers = ButtonTriggers()
    @usableFromInline var downTime = 0.0
    @usableFromInline var dx = 0.0
    @usableFromInline var dy = 0.0
    @usableFromInline var isSecondClick = false
    /// A click waiting to see whether a second click follows.
    @usableFromInline var pendingButton: UInt8 = 0
    @usableFromInline var pendingDeadline = 0.0
    @usableFromInline var pendingClick: UInt16 = 0
    @usableFromInline var hasPending = false
    /// Buttons whose press Glyo swallowed but which aren't `active` any more (one bit each): a chord's other button,
    /// or a press another button took over from. The app never saw them go down, so their release is swallowed too.
    @usableFromInline var swallowed: UInt32 = 0

    public init(timing: Timing = Timing()) {
        self.timing = timing
    }

    public var isIdle: Bool { modeIs(.idle) && !hasPending }

    /// The button being pressed right now, if it's still undecided (0 if none). Used for chord lookups.
    @inlinable public func heldButton() -> UInt8 {
        switch mode {
        case .pressed: return active
        default: return 0
        }
    }

    /// True while Glyo has taken this button's press, so its drags and release belong here whatever changed since.
    @inlinable public func owns(_ button: UInt8) -> Bool {
        if swallowed & bit(button) != 0 { return true }
        return !modeIs(.idle) && active == button
    }

    @inlinable func bit(_ button: UInt8) -> UInt32 { 1 << UInt32(button & 31) }

    /// What the current press still owes: the end of its pan, wheel layer or hold.
    @inlinable func owedEnd() -> Effect? {
        switch mode {
        case .panning: return .panEnd
        case .wheelLayer: return .wheelLayerEnd(layer: triggers.wheelLayer)
        case .consumed: return holdFired ? .holdEnd : nil
        case .idle, .pressed, .passthrough: return nil
        }
    }

    /// This button is pressed again, so its last release got lost, and Glyo won't handle the new press. Its real
    /// release must reach the app then. Returns the end the old press still owes.
    @inlinable
    public mutating func forget(_ button: UInt8) -> Effect? {
        swallowed &= ~bit(button)
        guard !modeIs(.idle), button == active else { return nil }
        let owed = owedEnd()
        mode = .idle
        holdFired = false
        return owed
    }

    /// When `deadline(at:)` must be called next, if at all.
    @inlinable public var nextDeadline: Double? {
        var next = Double.infinity
        if modeIs(.pressed), triggers.hold != 0 { next = downTime + timing.holdTime }
        if hasPending, pendingDeadline < next { next = pendingDeadline }
        return next == .infinity ? nil : next
    }

    // MARK: Events

    /// - Parameters:
    ///   - triggers: this button's triggers.
    ///   - chordAction: the chord action for (held button + this button), or 0.
    ///   - holdIsOpen: what the hold opened (the action ring) is still on screen, waiting for its own button.
    @inlinable
    public mutating func down(button: UInt8, triggers buttonTriggers: ButtonTriggers, chordAction: UInt16,
                              holdIsOpen: Bool = false, at time: Double) -> Output {
        // Second button while another is held: a chord.
        if modeIs(.pressed), button != active, chordAction != 0 {
            mode = .consumed
            swallowed |= bit(button)
            return Output(.swallow, .fire(chordAction))
        }
        guard buttonTriggers.isBound else { return Output(.pass, forget(button)) }
        swallowed &= ~bit(button)

        // A pan, a wheel layer or a fired hold still owes its end. A new press must not simply replace it, or the
        // pointer stays frozen (pan) or the ring never hears its release (hold).
        if holdFired, holdIsOpen, modeIs(.consumed), button != active {
            // The open ring goes on until its own button is released.
            swallowed |= bit(button)
            return Output(.swallow)
        }
        let owed = owedEnd()
        // The new button takes over; the app never saw the old press, so its release is swallowed.
        if button != active, !modeIs(.idle), !modeIs(.passthrough) { swallowed |= bit(active) }

        var flushed: Effect?
        if hasPending {
            if pendingButton == button {
                // Second press inside the double-click window.
                hasPending = false
                isSecondClick = true
            } else {
                flushed = takePendingClick()
            }
        } else {
            isSecondClick = false
        }
        mode = .pressed
        active = button
        triggers = buttonTriggers
        downTime = time
        holdFired = false
        dx = 0
        dy = 0
        if let owed { return Output(.swallow, owed, flushed) }
        return Output(.swallow, flushed)
    }

    /// Mouse movement while the active button is held (the `*MouseDragged` events).
    @inlinable
    public mutating func drag(deltaX: Double, deltaY: Double, at time: Double) -> Output {
        switch mode {
        case .idle, .passthrough:
            return Output(.pass)
        case .consumed, .wheelLayer:
            return Output(.swallow)
        case .panning:
            return Output(.swallow, .pan(dx: deltaX, dy: deltaY))
        case .pressed:
            dx += deltaX
            dy += deltaY
            guard dx * dx + dy * dy >= timing.dragThreshold * timing.dragThreshold else { return Output(.swallow) }
            if triggers.hasGestures {
                mode = .consumed
                let horizontal = abs(dx) > abs(dy)
                // Screen coordinates: y grows downward.
                let action = horizontal ? (dx > 0 ? triggers.dragRight : triggers.dragLeft) : (dy > 0 ? triggers.dragDown : triggers.dragUp)
                return Output(.swallow, action != 0 ? .fire(action) : nil)
            }
            if triggers.dragToPan {
                mode = .panning
                return Output(.swallow, .panBegin, .pan(dx: dx, dy: dy))
            }
            // A side button (or the ring's button) still clicks on release, however far the hand moved.
            if triggers.keepsClickWhenMoved { return Output(.swallow) }
            mode = .passthrough
            return Output(.replaceWithDown(button: active))
        }
    }

    /// A wheel tick. Returns nil when the wheel isn't a layer right now (scroll normally).
    @inlinable
    public mutating func wheel(lines: Double, at time: Double) -> Output? {
        guard modeIs(.pressed) || modeIs(.wheelLayer), triggers.wheelLayer != 0 else { return nil }
        mode = .wheelLayer
        return Output(.swallow, .wheel(layer: triggers.wheelLayer, lines: lines))
    }

    @inlinable
    public mutating func up(button: UInt8, at time: Double) -> Output {
        if swallowed & bit(button) != 0 {
            swallowed &= ~bit(button)
            return Output(.swallow)
        }
        guard !modeIs(.idle), button == active else { return Output(.pass) }
        let previous = mode
        mode = .idle
        switch previous {
        case .idle:
            return Output(.pass)
        case .consumed:
            if holdFired {
                holdFired = false
                return Output(.swallow, .holdEnd)
            }
            return Output(.swallow)
        case .panning:
            return Output(.swallow, .panEnd)
        case .passthrough:
            return Output(.pass)
        case .wheelLayer:
            return Output(.swallow, .wheelLayerEnd(layer: triggers.wheelLayer))
        case .pressed:
            if isSecondClick {
                isSecondClick = false
                return Output(.swallow, .fire(triggers.doubleClick))
            }
            if triggers.doubleClick != 0 {
                hasPending = true
                pendingButton = button
                pendingClick = triggers.click
                pendingDeadline = time + timing.doubleClickWindow
                return Output(.swallow)
            }
            return Output(.swallow, triggers.click != 0 ? .fire(triggers.click) : .replayClick(button: button))
        }
    }

    /// Call at (or after) `nextDeadline`: fires holds and resolves waiting single clicks.
    @inlinable
    public mutating func deadline(at time: Double) -> Output {
        if modeIs(.pressed), triggers.hold != 0, time - downTime >= timing.holdTime {
            mode = .consumed
            holdFired = true
            return Output(.swallow, .fire(triggers.hold))
        }
        if hasPending, time >= pendingDeadline {
            return Output(.swallow, takePendingClick())
        }
        return Output(.swallow)
    }

    @inlinable
    mutating func takePendingClick() -> Effect {
        hasPending = false
        return pendingClick != 0 ? .fire(pendingClick) : .replayClick(button: pendingButton)
    }

    /// Forgets everything (pause, emergency off). Returns `panEnd` if a pan was in progress.
    public mutating func cancel() -> Effect? {
        defer {
            mode = .idle
            hasPending = false
            isSecondClick = false
            swallowed = 0
        }
        switch mode {
        case .panning: return .panEnd
        case .wheelLayer: return .wheelLayerEnd(layer: triggers.wheelLayer)
        default: return nil
        }
    }
}

