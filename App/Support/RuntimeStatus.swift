import Foundation
import Observation

/// App-wide state the settings window shows (kept current by AppDelegate).
@MainActor
@Observable
final class RuntimeStatus {
    /// Glyo is in the event path right now (not paused, permissions granted).
    var isActive = false
    /// Why it isn't, for the main window.
    var status: GlyoStatus = .active
    var logiOptionsRunning = false
    /// The frontmost app (M6 profiles), so settings and the menu can say which profile is in use.
    var frontmostApp: String?
    var frontmostAppName: String?
    /// Profiles that apply right now for the frontmost app (any mouse, any display), least specific first.
    var activeProfileIDs: [UUID] = []
}
