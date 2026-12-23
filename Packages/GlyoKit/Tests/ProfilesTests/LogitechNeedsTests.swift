import Foundation
import GlyoModel
@testable import Profiles
import Testing

/// Logitech buttons set only in a profile were never taken over, so they did nothing (found Dec 24).
@Suite struct LogitechNeedsTests {
    private let figma = "com.figma.Desktop"

    private func settings(_ match: ProfileMatch, _ change: (inout Profile) -> Void) -> GlyoSettings {
        var s = GlyoSettings()
        s.buttons = []
        s.thumbWheel = nil
        var profile = Profile(name: "Test", match: match)
        change(&profile)
        s.profiles = [profile]
        return s
    }

    @Test func aButtonSetForOneAppIsNeededOnlyThere() {
        let s = settings(ProfileMatch(kind: .app, ids: [figma])) {
            $0.overrides.buttons = [ButtonBinding(button: VirtualButton.gesture, click: .system(.missionControl))]
        }
        #expect(LogitechNeeds.resolve(s, app: figma, device: "m").buttons == [VirtualButton.gesture: false])
        #expect(LogitechNeeds.resolve(s, app: "com.apple.finder", device: "m") == LogitechNeeds())
    }

    @Test func aButtonSetForOneMouseIsNeededOnlyOnThatMouse() {
        let s = settings(ProfileMatch(kind: .device, ids: ["m"])) {
            var binding = ButtonBinding(button: VirtualButton.gesture)
            binding.dragToPan = true
            $0.overrides.buttons = [binding]
        }
        #expect(LogitechNeeds.resolve(s, app: nil, device: "m").buttons == [VirtualButton.gesture: true])
        #expect(LogitechNeeds.resolve(s, app: nil, device: "other") == LogitechNeeds())
    }

    @Test func anAppWithGlyoOffGetsTheButtonsBack() {
        var s = settings(ProfileMatch(kind: .app, ids: [figma])) { $0.glyoOff = true }
        s.buttons = [ButtonBinding(button: VirtualButton.gesture, click: .system(.missionControl))]
        s.thumbWheel = WheelLayer.volume
        #expect(LogitechNeeds.resolve(s, app: figma, device: "m") == LogitechNeeds())
        #expect(LogitechNeeds.resolve(s, app: nil, device: "m") == LogitechNeeds(buttons: [VirtualButton.gesture: false], thumbWheel: true))
    }

    @Test func aButtonSetForOneDisplayCounts() {
        let s = settings(ProfileMatch(kind: .display, ids: ["D"])) {
            $0.overrides.buttons = [ButtonBinding(button: VirtualButton.modeShift, click: .media(.mute))]
        }
        #expect(LogitechNeeds.resolve(s, app: nil, device: "m", displays: ["D"]).buttons == [VirtualButton.modeShift: false])
    }
}
