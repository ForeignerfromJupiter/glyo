// GlideModel: shared value types every module can use.

/// The read-only settings the real-time thread works from.
///
/// The main thread builds a new snapshot whenever settings, the frontmost app or the connected
/// devices change, and publishes it to the RT thread. The RT thread only ever reads it.
/// In M0 it carries almost nothing; later milestones add resolved scroll and button settings
/// as fixed-size tables, so that reading them never allocates.
public final class RuntimeSnapshot: Sendable {
    /// Increases by one with every published snapshot. The RT thread acknowledges the
    /// generation it has adopted, which tells the main thread when older snapshots can be freed.
    public let generation: UInt64

    /// When true, the tap leaves every event untouched.
    public let passThrough: Bool

    public init(generation: UInt64, passThrough: Bool) {
        self.generation = generation
        self.passThrough = passThrough
    }
}
