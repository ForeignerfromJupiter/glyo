// DeviceDatabase: Bundled device and template JSON, matching, vendor names.
// Real implementation starts in M1. See docs/ARCHITECTURE.md.

/// Identifies this module; used by the wiring test until real code lands.
public enum DeviceDatabaseModule {
    public static let name = "DeviceDatabase"
    public static let plannedMilestone = "M1"
}
