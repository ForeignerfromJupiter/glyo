// DeviceKit: IOHIDManager discovery, identification tiers, hot-plug, event-to-device attribution.
// Real implementation starts in M1. See docs/ARCHITECTURE.md.

/// Identifies this module; used by the wiring test until real code lands.
public enum DeviceKitModule {
    public static let name = "DeviceKit"
    public static let plannedMilestone = "M1"
}
