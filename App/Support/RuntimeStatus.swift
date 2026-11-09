import Observation

/// App-wide state the settings window shows (kept current by AppDelegate).
@MainActor
@Observable
final class RuntimeStatus {
    /// Glide is in the event path right now (not paused, permissions granted).
    var isActive = false
    var logiOptionsRunning = false
}
