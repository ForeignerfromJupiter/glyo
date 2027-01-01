import Foundation
import GestureEmulation
import Observation

/// App-wide state the window and the menu show (kept current by AppDelegate).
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
    /// How many of the Mac's pointers have Glyo's picture now, and why if the picked arrow isn't on.
    var pointersWorn = 0
    var pointerTrouble: PointerSwapper.Trouble?
    /// Esc puts the spotlight out. Not when another app has the key.
    var escapeWorks = true
}
