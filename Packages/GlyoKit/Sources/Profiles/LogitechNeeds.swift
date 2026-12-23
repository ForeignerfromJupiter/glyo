import GlyoModel

/// Which diverted Logitech controls one mouse needs right now (PRD F8): those with a job in the settings that
/// apply to the app in front, that mouse, and any display. A control without a job keeps its own function.
public struct LogitechNeeds: Equatable, Sendable {
    /// Virtual button number → also wants movement while held (gestures, panning).
    public var buttons: [Int: Bool] = [:]
    public var thumbWheel = false

    public init(buttons: [Int: Bool] = [:], thumbWheel: Bool = false) {
        self.buttons = buttons
        self.thumbWheel = thumbWheel
    }

    public static func resolve(_ settings: GlyoSettings, app: String?, device: String, displays: [String] = []) -> LogitechNeeds {
        var needs = LogitechNeeds()
        for display in [String?.none] + displays.map(Optional.some) {
            let resolved = ProfileResolver.resolve(settings, ProfileContext(app: app, device: device, display: display))
            if resolved.glyoOff { continue }
            let s = resolved.settings
            for number in [VirtualButton.gesture, VirtualButton.modeShift] {
                let binding = s.binding(for: number)
                guard !binding.isEmpty || s.chords.contains(where: { $0.buttons.contains(number) }) else { continue }
                needs.buttons[number] = needs.buttons[number] == true || binding.hasGestures || binding.dragToPan
            }
            if s.thumbWheel != nil || !s.binding(for: VirtualButton.thumbTouch).isEmpty { needs.thumbWheel = true }
        }
        return needs
    }
}
