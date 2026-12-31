/// Turning Glyo off for one mouse by clicking it in the menu (Dec 31, Ashik's ask), and the two rules around it:
/// - One mouse always stays on, so the only mouse can't be turned off by accident. Pausing is for that.
/// - A mouse that's off but is the only one awake is lent: it works for now, and is off again as soon as another
///   mouse is there. So connecting one mouse always works, and the choice isn't forgotten overnight or at login.
/// - Mice on one receiver look the same to macOS (they share a sender), so they go off and on together.
public struct MouseSwitch: Equatable, Sendable {
    public struct Mouse: Equatable, Sendable {
        public var id: String
        public var senderIDs: [UInt64]
        /// Connected and awake, so it can be used right now.
        public var isAwake: Bool

        public init(id: String, senderIDs: [UInt64], isAwake: Bool) {
            self.id = id
            self.senderIDs = senderIDs
            self.isAwake = isAwake
        }
    }

    /// The mice in the list, awake or not.
    public var mice: [Mouse]
    /// What the person turned off (saved, also for mice that aren't connected now).
    public var chosenOff: Set<String>
    /// Off by choice, but on for now. Never saved.
    public var lent: Set<String>

    public init(mice: [Mouse], chosenOff: Set<String>, lent: Set<String> = []) {
        self.mice = mice
        self.chosenOff = chosenOff
        self.lent = lent
    }

    /// This mouse and the ones that go off and on with it.
    public func group(of id: String) -> Set<String> {
        guard let mouse = mice.first(where: { $0.id == id }) else { return [id] }
        return Set(mice.filter { !Set($0.senderIDs).isDisjoint(with: mouse.senderIDs) }.map(\.id)).union([id])
    }

    /// The connected mice Glyo leaves alone. A mouse added to a receiver whose mice are off turns them on:
    /// someone who connects a mouse wants to use it.
    public var offNow: Set<String> { offByChoice.filter { group(of: $0).isDisjoint(with: lent) } }

    private var offByChoice: Set<String> { Set(mice.map(\.id).filter { group(of: $0).isSubset(of: chosenOff) }) }

    public func canTurnOff(_ id: String) -> Bool {
        let off = offNow, own = group(of: id)
        guard mice.contains(where: { $0.id == id }), !off.contains(id) else { return false }
        return mice.contains { $0.isAwake && !off.contains($0.id) && !own.contains($0.id) }
    }

    /// The new choice after a click: on again if it's off, off if another mouse stays on, otherwise unchanged.
    public func toggled(_ id: String) -> Set<String> {
        if offNow.contains(id) { return chosenOff.subtracting(group(of: id)) }
        return canTurnOff(id) ? chosenOff.union(group(of: id)) : chosenOff
    }

    /// Which mice are lent after a change. Call it with nothing connected on every change, and with the mice that have
    /// connected or woken once they've settled. A mouse already in use while off (a game, say) stays off when the other
    /// one goes to sleep.
    public func lentAfter(connecting connected: Set<String>) -> Set<String> {
        let off = offByChoice, awake = mice.filter(\.isAwake).map(\.id)
        guard awake.allSatisfy(off.contains) else { return [] }
        return Set(awake).intersection(lent.union(connected))
    }
}
