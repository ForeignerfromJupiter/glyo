/// Pointer speed and acceleration for one mouse (Dec 4, Ashik's ask; plan in docs/pointer-acceleration.md).
///
/// macOS does the moving: Glyo only sets three of the mouse's own properties that any app may set
/// (`HIDMouseAcceleration`, `HIDPointerAcceleration`, `HIDPointerAccelerationType`), from the main thread.
/// The event tap and the RT thread aren't involved. Nil fields mean "leave it to System Settings".
public struct PointerSettings: Codable, Equatable, Hashable, Sendable {
    public enum Acceleration: String, Codable, CaseIterable, Hashable, Sendable {
        /// macOS's own acceleration curve for this mouse, at Glyo's speed, whatever System Settings says.
        case on
        /// No acceleration at all: the pointer moves exactly as far as the mouse reports (1:1), so the same
        /// hand movement always lands in the same place. The speed then comes from the mouse's DPI.
        case off
    }

    /// Nil = System Settings decides (Glyo writes nothing).
    public var acceleration: Acceleration?
    /// Speed while acceleration is on, on System Settings' "Tracking speed" scale (0 = slowest, 3 = fastest).
    /// Nil = the speed System Settings has now.
    public var speed: Double?

    public init(acceleration: Acceleration? = nil, speed: Double? = nil) {
        self.acceleration = acceleration
        self.speed = speed
    }

    public static let speedRange: ClosedRange<Double> = 0...3

    public var isEmpty: Bool { acceleration == nil }
}
