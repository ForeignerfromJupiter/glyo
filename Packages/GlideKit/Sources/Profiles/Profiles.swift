// Profiles: Schema, store, resolver (global > app > device > display), import/export.
// Real implementation starts in M6. See docs/ARCHITECTURE.md.

/// Identifies this module; used by the wiring test until real code lands.
public enum ProfilesModule {
    public static let name = "Profiles"
    public static let plannedMilestone = "M6"
}
