import Testing
@testable import HIDPP

/// Byte layouts for the M4 features (docs/hidpp-feature-notes.md). Values marked "live" were read
/// from the MX Master 3S over Bluetooth on Nov 9, 2026.
@Suite("HID++ feature layouts")
struct HIDPPFeatureTests {
    @Test func controlInfoFromLiveGestureButton() throws {
        // live: 0x1B04 getCidInfo(5)
        let info = try #require(ReprogControls.ControlInfo.parse([0x00, 0xC3, 0x00, 0xA9, 0x31, 0x00, 0x02, 0x03, 0x05]))
        #expect(info.cid == 0x00C3)
        #expect(info.taskID == 0x00A9)
        #expect(info.divertable && info.flags.contains(.reprogrammable) && info.flags.contains(.mouse))
        #expect(info.supportsRawXY)
        #expect(!info.flags.contains(.virtual))
        let virtualGesture = try #require(ReprogControls.ControlInfo.parse([0x00, 0xD7, 0x00, 0xB4, 0xA0, 0x00, 0x03, 0x00, 0x03]))
        #expect(virtualGesture.flags.contains(.virtual))
        #expect(ReprogControls.ControlInfo.parse([0x00, 0xC3]) == nil)
    }

    @Test func setReportingFlagsAlwaysCarryValidBits() {
        #expect(ReprogControls.setReportingParameters(cid: 0x00C3, divert: true, rawXY: true) == [0x00, 0xC3, 0x33, 0, 0])
        #expect(ReprogControls.setReportingParameters(cid: 0x00C3, divert: true, rawXY: nil) == [0x00, 0xC3, 0x03, 0, 0])
        #expect(ReprogControls.setReportingParameters(cid: 0x00C4, divert: false, rawXY: nil) == [0x00, 0xC4, 0x02, 0, 0])
        #expect(ReprogControls.setReportingParameters(cid: 0x00C3, divert: false, rawXY: false) == [0x00, 0xC3, 0x22, 0, 0])
    }

    @Test func divertedButtonsListsWhatIsHeldNow() {
        #expect(ReprogControls.parseDivertedButtons([0x00, 0xC3, 0, 0, 0, 0, 0, 0]) == [0x00C3])
        #expect(ReprogControls.parseDivertedButtons([0x00, 0xC3, 0x00, 0xC4, 0, 0, 0, 0]) == [0x00C3, 0x00C4])
        #expect(ReprogControls.parseDivertedButtons([UInt8](repeating: 0, count: 16)).isEmpty)
        #expect(ReprogControls.parseDivertedButtons([0x00]).isEmpty)
    }

    @Test func rawXYIsSigned() throws {
        let move = try #require(ReprogControls.parseRawXY([0xFF, 0xFE, 0x00, 0x05]))
        #expect(move.dx == -2 && move.dy == 5)
        #expect(ReprogControls.parseRawXY([0x00, 0x01]) == nil)
    }

    @Test func smartShiftLayouts() throws {
        // live: 0x2110 getRatchetControlMode = ratchet, threshold 12, default 10
        let v1 = try #require(SmartShiftStatus.parseV1([0x02, 0x0C, 0x0A]))
        #expect(!v1.status.freeSpinning && v1.status.autoDisengage == 12 && v1.autoDisengageDefault == 10)
        let enhanced = try #require(SmartShiftStatus.parseEnhanced([0x01, 0xFF, 0x32]))
        #expect(enhanced.freeSpinning && enhanced.torque == 50)
        let caps = try #require(SmartShift.Capabilities.parse([0x01, 0x10, 0x32, 0x64]))
        #expect(caps.tunableTorque && caps.autoDisengageDefault == 16)
        // 0 means "don't change".
        #expect(SmartShift.setParameters(mode: 1, autoDisengage: nil, third: nil) == [1, 0, 0])
    }

    @Test func hiResCapabilityFromLiveMouse() throws {
        // live: 0x2121 getWheelCapability = multiplier 15, invert + ratchet switch
        let cap = try #require(HiResWheel.Capability.parse([0x0F, 0x1C, 0x18, 0x18]))
        #expect(cap.multiplier == 15 && cap.hasInvert && cap.hasRatchetSwitch)
        #expect(HiResWheel.Mode(rawValue: 0x01).contains(.divert))
    }

    @Test func thumbWheelInfoFromLiveMouse() throws {
        // live: 0x2150 getThumbwheelInfo = native 18, diverted 120, all four capabilities
        let info = try #require(ThumbWheel.Info.parse([0x00, 0x12, 0x00, 0x78, 0x00, 0x0F, 0x03, 0xE8]))
        #expect(info.nativeResolution == 18 && info.divertedResolution == 120)
        #expect(info.hasTouch && info.hasTimestamp && info.hasProximity && info.hasSingleTap)
        #expect(!info.positiveIsForward)
        #expect(ThumbWheel.Status.parse([0x01, 0x01]) == .init(diverted: true, inverted: true))
    }

    @Test func thumbWheelEvent() throws {
        let e = try #require(ThumbWheel.Event.parse([0xFF, 0xF4, 0x01, 0x00, 0x02, 0x02]))
        #expect(e.rotation == -12 && e.phase == .active && e.touch && !e.proximity && !e.singleTap)
        let tap = try #require(ThumbWheel.Event.parse([0, 0, 0, 0, 0, 0x08]))
        #expect(tap.singleTap && !tap.touch)
        #expect(ThumbWheel.Event.parse([0, 0, 0]) == nil)
    }

    @Test func dpiListForms() {
        // live: range form, 200...8000 in steps of 50
        let live = AdjustableDPI.parseList([0x00, 0x00, 0xC8, 0xE0, 0x32, 0x1F, 0x40, 0x00, 0x00])
        #expect(live.first == 200 && live.last == 8000 && live.count == 157 && live.contains(2350))
        // list form (Logitech doc example): 400, 800, 1600
        #expect(AdjustableDPI.parseList([0x00, 0x01, 0x90, 0x03, 0x20, 0x06, 0x40, 0x00, 0x00]) == [400, 800, 1600])
        // range form (Logitech doc example): 400...1300 step 100
        #expect(AdjustableDPI.parseList([0x00, 0x01, 0x90, 0xE0, 0x64, 0x05, 0x14, 0x00, 0x00]) == Array(stride(from: 400, through: 1300, by: 100)))
        // live: getSensorDpi = 2350, default 1000
        #expect(AdjustableDPI.parseCurrent([0x00, 0x09, 0x2E, 0x03, 0xE8])! == (2350, 1000))
        #expect(AdjustableDPI.parseCurrent([0x00, 0x03, 0x20, 0x00, 0x00])!.defaultDPI == nil)
    }

    @Test func batteryLayouts() throws {
        // live: 0x1004 getStatus = 55 %, discharging
        let unified = try #require(BatteryReading.parseUnified([0x37, 0x08, 0x00, 0x00], hasPercent: true))
        #expect(unified.percent == 55 && !unified.charging && !unified.full)
        let charging = try #require(BatteryReading.parseUnified([0x00, 0x02, 0x01, 0x01], hasPercent: false))
        #expect(charging.percent == nil && charging.level == .low && charging.charging)
        let g304 = try #require(BatteryReading.parseBatteryStatus([90, 50, 0]))
        #expect(g304.percent == 90 && !g304.charging)
        #expect(BatteryReading.parseBatteryStatus([100, 0, 3])?.full == true)
    }

    @Test func reportRateList() {
        #expect(ReportRate.parseList([0b1000_0001]) == [1, 8])
        #expect(ReportRate.parseList([]) == [])
    }

    /// Fuzz (upgrade 7): no parser may crash on short or random input.
    @Test func parsersSurviveRandomBytes() {
        var rng = SystemRandomNumberGenerator()
        for length in 0..<20 {
            for _ in 0..<200 {
                let bytes = (0..<length).map { _ in UInt8.random(in: 0...255, using: &rng) }
                _ = ReprogControls.ControlInfo.parse(bytes)
                _ = ReprogControls.Reporting.parse(bytes)
                _ = ReprogControls.parseDivertedButtons(bytes)
                _ = ReprogControls.parseRawXY(bytes)
                _ = SmartShiftStatus.parseV1(bytes)
                _ = SmartShiftStatus.parseEnhanced(bytes)
                _ = HiResWheel.Capability.parse(bytes)
                _ = ThumbWheel.Info.parse(bytes)
                _ = ThumbWheel.Event.parse(bytes)
                _ = AdjustableDPI.parseList(bytes)
                _ = AdjustableDPI.parseCurrent(bytes)
                _ = BatteryReading.parseUnified(bytes, hasPercent: true)
                _ = BatteryReading.parseBatteryStatus(bytes)
                _ = ReportRate.parseList(bytes)
            }
        }
    }

    @Test func hiResWheelMovementIsSignedAndScaled() throws {
        // High resolution, 1 period, deltaV +15 (one notch away from the user).
        let up = try #require(HiResWheel.Movement.parse([0x11, 0x00, 0x0F]))
        #expect(up.highResolution && up.periods == 1 && up.deltaV == 15)
        #expect(up.notches(multiplier: 15) == 1)
        // deltaV -1 (0xFFFF): one fifteenth of a notch toward the user.
        let down = try #require(HiResWheel.Movement.parse([0x11, 0xFF, 0xFF]))
        #expect(down.deltaV == -1)
        #expect(abs(down.notches(multiplier: 15) + 1.0 / 15) < 1e-9)
        // Low resolution: deltaV is already in notches.
        #expect(HiResWheel.Movement.parse([0x01, 0x00, 0x02])?.notches(multiplier: 15) == 2)
        #expect(HiResWheel.Movement.parse([0x11, 0x00]) == nil)
    }
}

