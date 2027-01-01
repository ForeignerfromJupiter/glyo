import GlyoModel

/// Where a change goes, and the newest one, so it can be taken back. What matters here is the order things happen in: a
/// mouse is unplugged, a slider is cut off halfway, something else is changed while a name is being typed.
public struct Edits: Equatable, Sendable {
    /// What's being dragged or typed. Two different ones are never one change.
    public enum Handle: Hashable, Sendable { case speed, glide, mouseName(String), groupName(Int) }

    /// Every app, or the place that's picked at the bottom.
    public private(set) var target = Scope.Target.every
    public private(set) var change: SettingChange?
    private var held: Handle?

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
    public mutating func drag(_ new: SettingChange, of handle: Handle, in s: inout GlyoSettings) {
        let earlier = held == handle ? change.flatMap { $0.canUndo(in: s) ? $0 : nil } : nil
        let step = Scope(s, target, after: earlier).placing(new), whole = earlier.map(step.continuing) ?? step
        whole.apply(to: &s)
        change = whole
        held = handle
    }

    /// Let go, or cut off: the page is gone, or Esc.
    public mutating func endDrag() {
        held = nil
        if change?.isNothing == true { change = nil }
    }

    /// What was taken back. Nil: the same thing was set again somewhere else, so nothing was.
    @discardableResult
    public mutating func undo(in s: inout GlyoSettings) -> SettingChange? {
        guard let old = change, old.canUndo(in: s) else { return nil }
        old.undo(in: &s)
        change = nil
        held = nil
        return old
    }
}
