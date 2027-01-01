import GlyoModel

/// Where a change goes, and the newest one, so it can be taken back. What matters here is the order things happen in: a
/// mouse is unplugged, a slider is cut off halfway, something else is changed while a name is being typed.
public struct Edits: Equatable, Sendable {
    /// What's being dragged or typed. Two different ones are never one change.
    public enum Handle: Hashable, Sendable { case speed, glide, pointer, sensor, flick, clicks, mouseName(String), mouseMaker(String), groupName(Int) }

    /// Every app, or the place that's picked at the bottom.
    public private(set) var target = Scope.Target.every
    public private(set) var change: SettingChange?
    private var held: Handle?
    /// A step by an arrow key or VoiceOver ends at once. The next one goes on with it when it comes quickly.
    private var stepped: Step?
    private struct Step: Equatable { var handle: Handle, at: Double }
    public static let quickly = 1.0

    public init() {}

    public mutating func pick(_ to: Scope.Target) {
        endDrag()
        target = to
    }

    /// The mouse in the picture. What's only for one mouse stays with that one: with another there, or none, a change
    /// works everywhere again, as the bottom of the window says.
    public mutating func shows(mouse id: String?) {
        if case let .mouse(mine, _) = target, mine != id { pick(.every) }
    }

    public mutating func make(_ new: SettingChange, in s: inout GlyoSettings) {
        endDrag()
        let new = Scope(s, target).placing(new)
        new.apply(to: &s)
        change = new
    }

    /// A slider or a name on its way. Everything from the first step on is one change, unless it ended, something else
    /// is held now, or the same setting was changed in another place meanwhile.
    /// - Parameter now: seconds, for what goes in steps.
    public mutating func drag(_ new: SettingChange, of handle: Handle, at now: Double = .infinity, in s: inout GlyoSettings) {
        let goesOn = held == handle || stepped.map { $0.handle == handle && now - $0.at < Self.quickly } ?? false
        let earlier = goesOn ? change.flatMap { $0.canUndo(in: s) ? $0 : nil } : nil
        let step = Scope(s, target, after: earlier).placing(new), whole = earlier.map(step.continuing) ?? step
        whole.apply(to: &s)
        change = whole
        held = handle
        stepped = nil
    }

    /// The end of one step.
    public mutating func rest(at now: Double) {
        let handle = held
        endDrag()
        stepped = handle.map { Step(handle: $0, at: now) }
    }

    /// Let go, or cut off: the page is gone, or Esc.
    public mutating func endDrag() {
        held = nil
        stepped = nil
        if change?.isNothing == true { change = nil }
    }

    /// What was taken back. Nil: the same thing was set again somewhere else, so nothing was.
    @discardableResult
    public mutating func undo(in s: inout GlyoSettings) -> SettingChange? {
        guard let old = change, old.canUndo(in: s) else { return nil }
        old.undo(in: &s)
        forget()
        return old
    }

    /// The window is closed, and what was changed in it stays.
    public mutating func forget() {
        change = nil
        endDrag()
    }
}
