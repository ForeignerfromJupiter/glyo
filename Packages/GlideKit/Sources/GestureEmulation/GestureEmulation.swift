// GestureEmulation: Builds phased scroll, zoom and swipe CGEvents, with public-API fallbacks.
// Real implementation starts in M2. See docs/ARCHITECTURE.md.

/// Identifies this module; used by the wiring test until real code lands.
public enum GestureEmulationModule {
    public static let name = "GestureEmulation"
    public static let plannedMilestone = "M2"
}
