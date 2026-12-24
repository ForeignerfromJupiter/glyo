/// Remembers that the wheel is scrolling the page, so a video that slides under the pointer doesn't take it over
/// (Dec 24, Ashik's ask). The run ends after a short pause with the page at rest, or once the pointer moves: pointing at the video is
/// how you say you want its volume.
///
/// Used on the RT thread: plain numbers only.
struct PageScrollRun {
    /// How long the wheel must rest before a video under the pointer gets it, in mach ticks.
    var pauseTicks: UInt64

    private var lastTicks: UInt64 = 0
    private var x = 0.0
    private var y = 0.0

    init(pauseTicks: UInt64) { self.pauseTicks = pauseTicks }

    /// True if a wheel step now, here, belongs to the page scroll already under way. `moving` = the page still glides.
    @inline(__always)
    func continues(x: Double, y: Double, ticks: UInt64, moving: Bool) -> Bool {
        if lastTicks == 0 { return false }
        if !moving, ticks &- lastTicks >= pauseTicks { return false }
        // The pointer may drift 24 points: a hand on the wheel is never perfectly still.
        let dx = x - self.x, dy = y - self.y
        return dx * dx + dy * dy <= 24.0 * 24.0
    }

    /// The page scrolled. A new run starts from where the pointer is now.
    @inline(__always)
    mutating func note(x: Double, y: Double, ticks: UInt64, moving: Bool) {
        if !continues(x: x, y: y, ticks: ticks, moving: moving) {
            self.x = x
            self.y = y
        }
        lastTicks = ticks
    }
}
