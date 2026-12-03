// HID++ 2.0 feature APIs used in M4, written for Glyo from Logitech's public HID++ 2.0 feature
// documents. Byte layouts are summarized in docs/hidpp-feature-notes.md, with sources per fact.
// Multi-byte values are big-endian. Every parser is a pure function, so the layouts are unit-tested
// against recorded bytes.

// MARK: - Reprog Controls V4 (0x1B04)

public enum ReprogControls {
    /// getCidInfo flags (byte 4).
    public struct Flags: OptionSet, Sendable, Hashable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let mouse = Flags(rawValue: 1 << 0)
        public static let fKey = Flags(rawValue: 1 << 1)
        public static let hotKey = Flags(rawValue: 1 << 2)
        public static let fnToggle = Flags(rawValue: 1 << 3)
        public static let reprogrammable = Flags(rawValue: 1 << 4)
        public static let divertable = Flags(rawValue: 1 << 5)
        public static let persistentlyDivertable = Flags(rawValue: 1 << 6)
        public static let virtual = Flags(rawValue: 1 << 7)
    }

    /// getCidInfo additional flags (byte 8).
    public struct ExtraFlags: OptionSet, Sendable, Hashable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let rawXY = ExtraFlags(rawValue: 1 << 0)
        public static let forceRawXY = ExtraFlags(rawValue: 1 << 1)
        public static let analyticsKeyEvents = ExtraFlags(rawValue: 1 << 2)
        public static let rawWheel = ExtraFlags(rawValue: 1 << 3)
    }

    public struct ControlInfo: Equatable, Sendable {
        public var cid: UInt16
        public var taskID: UInt16
        public var flags: Flags
        public var position: UInt8
        public var group: UInt8
        public var groupMask: UInt8
        public var extraFlags: ExtraFlags

        public var divertable: Bool { flags.contains(.divertable) }
        public var supportsRawXY: Bool { extraFlags.contains(.rawXY) }

        public init(cid: UInt16, taskID: UInt16, flags: Flags, position: UInt8, group: UInt8, groupMask: UInt8, extraFlags: ExtraFlags) {
            self.cid = cid
            self.taskID = taskID
            self.flags = flags
            self.position = position
            self.group = group
            self.groupMask = groupMask
            self.extraFlags = extraFlags
        }

        public static func parse(_ p: [UInt8]) -> ControlInfo? {
            guard p.count >= 9 else { return nil }
            return ControlInfo(cid: be16(p, 0), taskID: be16(p, 2), flags: Flags(rawValue: p[4]), position: p[5],
                               group: p[6], groupMask: p[7], extraFlags: ExtraFlags(rawValue: p[8]))
        }
    }

    /// getCidReporting / setCidReporting flags (byte 2). Each "valid" bit says the bit before it is being set.
    public struct ReportingFlags: OptionSet, Sendable, Hashable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let divert = ReportingFlags(rawValue: 1 << 0)
        public static let divertValid = ReportingFlags(rawValue: 1 << 1)
        public static let persist = ReportingFlags(rawValue: 1 << 2)
        public static let persistValid = ReportingFlags(rawValue: 1 << 3)
        public static let rawXY = ReportingFlags(rawValue: 1 << 4)
        public static let rawXYValid = ReportingFlags(rawValue: 1 << 5)
        public static let forceRawXY = ReportingFlags(rawValue: 1 << 6)
        public static let forceRawXYValid = ReportingFlags(rawValue: 1 << 7)
    }

    public struct Reporting: Equatable, Sendable {
        public var cid: UInt16
        public var diverted: Bool
        public var rawXY: Bool
        public var remap: UInt16

        public static func parse(_ p: [UInt8]) -> Reporting? {
            guard p.count >= 5 else { return nil }
            let flags = ReportingFlags(rawValue: p[2])
            return Reporting(cid: be16(p, 0), diverted: flags.contains(.divert), rawXY: flags.contains(.rawXY), remap: be16(p, 3))
        }
    }

    /// Parameters for setCidReporting: divert (and optionally raw XY) on or off, never touching "persist".
    public static func setReportingParameters(cid: UInt16, divert: Bool, rawXY: Bool?) -> [UInt8] {
        var flags: ReportingFlags = [.divertValid]
        if divert { flags.insert(.divert) }
        if let rawXY {
            flags.insert(.rawXYValid)
            if rawXY { flags.insert(.rawXY) }
        }
        return [UInt8(cid >> 8), UInt8(cid & 0xFF), flags.rawValue, 0, 0]
    }

    /// Event 0: the diverted controls currently held, up to four, zero-padded.
    public static func parseDivertedButtons(_ p: some Collection<UInt8>) -> [UInt16] {
        let bytes = Array(p)
        var cids: [UInt16] = []
        var i = 0
        while i + 1 < bytes.count, i < 8 {
            let cid = be16(bytes, i)
            if cid != 0 { cids.append(cid) }
            i += 2
        }
        return cids
    }

    /// Event 1: raw movement while a control diverted with raw XY is held. Signed 16-bit.
    public static func parseRawXY(_ p: some Collection<UInt8>) -> (dx: Int, dy: Int)? {
        let bytes = Array(p)
        guard bytes.count >= 4 else { return nil }
        return (Int(Int16(bitPattern: be16(bytes, 0))), Int(Int16(bitPattern: be16(bytes, 2))))
    }
}

// MARK: - SmartShift (0x2110) and SmartShift with tunable torque (0x2111)

public struct SmartShiftStatus: Equatable, Sendable {
    /// 1 = free-spin, 2 = ratchet.
    public var wheelMode: UInt8
    /// Flick speed above which the wheel drops into free-spin. 0xFF = always ratchet.
    public var autoDisengage: UInt8
    /// Ratchet force (0x2111 only).
    public var torque: UInt8?

    public init(wheelMode: UInt8, autoDisengage: UInt8, torque: UInt8? = nil) {
        self.wheelMode = wheelMode
        self.autoDisengage = autoDisengage
        self.torque = torque
    }

    public var freeSpinning: Bool { wheelMode == SmartShift.freeSpin }

    /// 0x2110 getRatchetControlMode: [mode, autoDisengage, autoDisengageDefault].
    public static func parseV1(_ p: [UInt8]) -> (status: SmartShiftStatus, autoDisengageDefault: UInt8)? {
        guard p.count >= 3 else { return nil }
        return (SmartShiftStatus(wheelMode: p[0], autoDisengage: p[1]), p[2])
    }

    /// 0x2111 getRatchetControlMode: [mode, autoDisengage, torque].
    public static func parseEnhanced(_ p: [UInt8]) -> SmartShiftStatus? {
        guard p.count >= 3 else { return nil }
        return SmartShiftStatus(wheelMode: p[0], autoDisengage: p[1], torque: p[2])
    }
}

public enum SmartShift {
    public static let freeSpin: UInt8 = 1
    public static let ratchet: UInt8 = 2

    public struct Capabilities: Equatable, Sendable {
        public var tunableTorque: Bool
        public var autoDisengageDefault: UInt8
        public var defaultTorque: UInt8
        public var maxForce: UInt8

        /// 0x2111 getCapabilities: [flags (bit 0 tunable torque), autoDisengageDefault, defaultTorque, maxForce].
        public static func parse(_ p: [UInt8]) -> Capabilities? {
            guard p.count >= 4 else { return nil }
            return Capabilities(tunableTorque: p[0] & 0x01 != 0, autoDisengageDefault: p[1], defaultTorque: p[2], maxForce: p[3])
        }
    }

    /// set parameters: 0 in any field means "don't change".
    public static func setParameters(mode: UInt8?, autoDisengage: UInt8?, third: UInt8?) -> [UInt8] {
        [mode ?? 0, autoDisengage ?? 0, third ?? 0]
    }
}

// MARK: - Hi-res wheel (0x2121)

public enum HiResWheel {
    public struct Capability: Equatable, Sendable {
        public var multiplier: UInt8
        public var hasInvert: Bool
        public var hasRatchetSwitch: Bool

        /// getWheelCapability: [multiplier, flags (bit 3 invert, bit 2 ratchet switch), ...].
        public static func parse(_ p: [UInt8]) -> Capability? {
            guard p.count >= 2 else { return nil }
            return Capability(multiplier: max(p[0], 1), hasInvert: p[1] & 0x08 != 0, hasRatchetSwitch: p[1] & 0x04 != 0)
        }
    }

    /// Wheel mode byte: bit 0 target (1 = diverted to HID++), bit 1 high resolution, bit 2 inverted.
    public struct Mode: OptionSet, Sendable, Hashable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let divert = Mode(rawValue: 1 << 0)
        public static let highResolution = Mode(rawValue: 1 << 1)
        public static let inverted = Mode(rawValue: 1 << 2)
    }

    /// Event 0, wheelMovement (only while diverted): byte 0 bit 4 = high resolution, bits 0–3 = sampling periods;
    /// bytes 1–2 = deltaV, big-endian signed (positive = wheel turned away from the user) [L-x2121].
    public struct Movement: Equatable, Sendable {
        public var highResolution: Bool
        public var periods: Int
        public var deltaV: Int

        public static func parse(_ p: [UInt8]) -> Movement? {
            guard p.count >= 3 else { return nil }
            let raw = Int16(bitPattern: UInt16(p[1]) << 8 | UInt16(p[2]))
            return Movement(highResolution: p[0] & 0x10 != 0, periods: Int(p[0] & 0x0F), deltaV: Int(raw))
        }

        /// The movement in wheel notches.
        public func notches(multiplier: Int) -> Double {
            Double(deltaV) / Double(highResolution ? max(multiplier, 1) : 1)
        }
    }
}

// MARK: - Thumb wheel (0x2150)

public enum ThumbWheel {
    public struct Info: Equatable, Sendable {
        public var nativeResolution: UInt16
        public var divertedResolution: UInt16
        public var hasTimestamp: Bool
        public var hasTouch: Bool
        public var hasProximity: Bool
        public var hasSingleTap: Bool
        /// Bit 0 of defaultDirection: positive rotation means turned right/forward.
        public var positiveIsForward: Bool

        /// getThumbwheelInfo: [nativeRes(2), divertedRes(2), defaultDirection, capabilities, timeUnit(2)].
        public static func parse(_ p: [UInt8]) -> Info? {
            guard p.count >= 6 else { return nil }
            let caps = p[5]
            return Info(nativeResolution: be16(p, 0), divertedResolution: be16(p, 2),
                        hasTimestamp: caps & 0x01 != 0, hasTouch: caps & 0x02 != 0,
                        hasProximity: caps & 0x04 != 0, hasSingleTap: caps & 0x08 != 0,
                        positiveIsForward: p[4] & 0x01 != 0)
        }
    }

    public struct Status: Equatable, Sendable {
        public var diverted: Bool
        public var inverted: Bool

        /// getThumbwheelStatus: [reportingMode (0 native, 1 diverted), invert].
        public static func parse(_ p: [UInt8]) -> Status? {
            guard p.count >= 2 else { return nil }
            return Status(diverted: p[0] == 1, inverted: p[1] & 0x01 != 0)
        }
    }

    public struct Event: Equatable, Sendable {
        public enum Phase: UInt8, Sendable { case inactive = 0, start = 1, active = 2, stop = 3 }
        public var rotation: Int
        public var timestamp: UInt16
        public var phase: Phase
        public var singleTap: Bool
        public var proximity: Bool
        public var touch: Bool

        /// Event 0: [rotation(2, signed), timestamp(2), rotationStatus, flags (bit 1 touch, bit 2 proximity, bit 3 single tap)].
        public static func parse(_ p: some Collection<UInt8>) -> Event? {
            let bytes = Array(p)
            guard bytes.count >= 6 else { return nil }
            return Event(rotation: Int(Int16(bitPattern: be16(bytes, 0))), timestamp: be16(bytes, 2),
                         phase: Phase(rawValue: bytes[4] & 0x03) ?? .inactive,
                         singleTap: bytes[5] & 0x08 != 0, proximity: bytes[5] & 0x04 != 0, touch: bytes[5] & 0x02 != 0)
        }
    }

    /// setThumbwheelReporting: [reportingMode, invert].
    public static func setReportingParameters(divert: Bool, invert: Bool) -> [UInt8] {
        [divert ? 1 : 0, invert ? 1 : 0]
    }
}

// MARK: - Adjustable DPI (0x2201)

public enum AdjustableDPI {
    /// getSensorDpiList: [sensor, then 2-byte entries]. An entry is either a DPI value or, when its top three
    /// bits are set (0xE000), a step size meaning "every step from the previous value up to the next value".
    /// A zero entry ends the list.
    public static func parseList(_ p: [UInt8]) -> [Int] {
        var raw: [Int] = []
        var i = 1
        while i + 1 < p.count {
            let value = Int(be16(p, i))
            if value == 0 { break }
            raw.append(value)
            i += 2
        }
        var result: [Int] = []
        var j = 0
        while j < raw.count {
            let value = raw[j]
            if value >= 0xE000 {
                let step = value & 0x1FFF
                if step > 0, let last = result.last, j + 1 < raw.count, raw[j + 1] < 0xE000 {
                    let end = raw[j + 1]
                    var v = last + step
                    while v < end, result.count < 2000 { result.append(v); v += step }
                    result.append(end)
                    j += 2
                    continue
                }
            } else {
                result.append(value)
            }
            j += 1
        }
        return Array(Set(result)).sorted()
    }

    /// getSensorDpi: [sensor, dpi(2), defaultDpi(2)]. Default may be 0 on older firmware.
    public static func parseCurrent(_ p: [UInt8]) -> (dpi: Int, defaultDPI: Int?)? {
        guard p.count >= 3 else { return nil }
        let dpi = Int(be16(p, 1))
        let def = p.count >= 5 ? Int(be16(p, 3)) : 0
        return (dpi, def == 0 ? nil : def)
    }
}

// MARK: - Battery (0x1000 and 0x1004)

public struct BatteryReading: Equatable, Sendable {
    public enum Level: String, Sendable { case critical = "Critical", low = "Low", good = "Good", full = "Full" }
    public var percent: Int?
    public var level: Level?
    public var charging: Bool
    public var full: Bool

    public init(percent: Int?, level: Level?, charging: Bool, full: Bool) {
        self.percent = percent
        self.level = level
        self.charging = charging
        self.full = full
    }

    /// 0x1000 function 0 and event 0: [level %, next level %, status].
    /// Status: 0 discharging, 1 recharging, 2 almost full, 3 full, 4 slow recharge, 5+ errors.
    public static func parseBatteryStatus(_ p: some Collection<UInt8>) -> BatteryReading? {
        let b = Array(p)
        guard b.count >= 3 else { return nil }
        let status = b[2]
        return BatteryReading(percent: b[0] > 0 && b[0] <= 100 ? Int(b[0]) : nil, level: nil,
                              charging: status == 1 || status == 2 || status == 4, full: status == 3)
    }

    /// 0x1004 getStatus and event 0: [state of charge %, level bits, charging status, external power].
    /// Level bits: 0 critical, 1 low, 2 good, 3 full. Charging: 0 discharging, 1 charging, 2 slow, 3 complete, 4 error.
    public static func parseUnified(_ p: some Collection<UInt8>, hasPercent: Bool) -> BatteryReading? {
        let b = Array(p)
        guard b.count >= 3 else { return nil }
        let level: Level? = b[1] & 0x08 != 0 ? .full : b[1] & 0x04 != 0 ? .good : b[1] & 0x02 != 0 ? .low : b[1] & 0x01 != 0 ? .critical : nil
        return BatteryReading(percent: hasPercent && b[0] <= 100 ? Int(b[0]) : nil, level: level,
                              charging: b[2] == 1 || b[2] == 2, full: b[2] == 3)
    }
}

// MARK: - Report rate (0x8060)

public enum ReportRate {
    /// getReportRateList: one byte, bit n set means a (n + 1) ms interval is supported.
    public static func parseList(_ p: [UInt8]) -> [Int] {
        guard let mask = p.first else { return [] }
        return (0..<8).filter { mask & (1 << $0) != 0 }.map { $0 + 1 }
    }
}

// MARK: - Calls

/// Thin wrappers over `HIDPPEndpoint.call`. Each takes the feature's index on this device, which the
/// caller discovers at runtime and caches (PRD: never assume an index).
public extension HIDPPEndpoint {
    // 0x1B04
    func controlCount(index: UInt8) throws(HIDPPError) -> Int {
        guard let count = try call(featureIndex: index, function: 0).first else { throw .malformedReply }
        return Int(count)
    }

    func controlInfo(index: UInt8, at position: Int) throws(HIDPPError) -> ReprogControls.ControlInfo {
        guard let info = ReprogControls.ControlInfo.parse(try call(featureIndex: index, function: 1, parameters: [UInt8(position)])) else {
            throw .malformedReply
        }
        return info
    }

    func controlReporting(index: UInt8, cid: UInt16) throws(HIDPPError) -> ReprogControls.Reporting {
        guard let r = ReprogControls.Reporting.parse(try call(featureIndex: index, function: 2, parameters: [UInt8(cid >> 8), UInt8(cid & 0xFF)])) else {
            throw .malformedReply
        }
        return r
    }

    func setControlReporting(index: UInt8, cid: UInt16, divert: Bool, rawXY: Bool?) throws(HIDPPError) {
        _ = try call(featureIndex: index, function: 3, parameters: ReprogControls.setReportingParameters(cid: cid, divert: divert, rawXY: rawXY))
    }

    // 0x2110 / 0x2111
    func smartShift(index: UInt8, enhanced: Bool) throws(HIDPPError) -> (status: SmartShiftStatus, autoDisengageDefault: UInt8?) {
        if enhanced {
            guard let s = SmartShiftStatus.parseEnhanced(try call(featureIndex: index, function: 1)) else { throw .malformedReply }
            return (s, nil)
        }
        guard let s = SmartShiftStatus.parseV1(try call(featureIndex: index, function: 0)) else { throw .malformedReply }
        return (s.status, s.autoDisengageDefault)
    }

    func smartShiftCapabilities(index: UInt8) throws(HIDPPError) -> SmartShift.Capabilities {
        guard let c = SmartShift.Capabilities.parse(try call(featureIndex: index, function: 0)) else { throw .malformedReply }
        return c
    }

    func setSmartShift(index: UInt8, enhanced: Bool, mode: UInt8?, autoDisengage: UInt8?, torque: UInt8?) throws(HIDPPError) {
        _ = try call(featureIndex: index, function: enhanced ? 2 : 1,
                     parameters: SmartShift.setParameters(mode: mode, autoDisengage: autoDisengage, third: enhanced ? torque : nil))
    }

    // 0x2121
    func hiResCapability(index: UInt8) throws(HIDPPError) -> HiResWheel.Capability {
        guard let c = HiResWheel.Capability.parse(try call(featureIndex: index, function: 0)) else { throw .malformedReply }
        return c
    }

    func hiResMode(index: UInt8) throws(HIDPPError) -> HiResWheel.Mode {
        guard let b = try call(featureIndex: index, function: 1).first else { throw .malformedReply }
        return HiResWheel.Mode(rawValue: b)
    }

    func setHiResMode(index: UInt8, _ mode: HiResWheel.Mode) throws(HIDPPError) {
        _ = try call(featureIndex: index, function: 2, parameters: [mode.rawValue])
    }

    // 0x2150
    func thumbWheelInfo(index: UInt8) throws(HIDPPError) -> ThumbWheel.Info {
        guard let i = ThumbWheel.Info.parse(try call(featureIndex: index, function: 0)) else { throw .malformedReply }
        return i
    }

    func thumbWheelStatus(index: UInt8) throws(HIDPPError) -> ThumbWheel.Status {
        guard let s = ThumbWheel.Status.parse(try call(featureIndex: index, function: 1)) else { throw .malformedReply }
        return s
    }

    func setThumbWheelReporting(index: UInt8, divert: Bool, invert: Bool) throws(HIDPPError) {
        _ = try call(featureIndex: index, function: 2, parameters: ThumbWheel.setReportingParameters(divert: divert, invert: invert))
    }

    // 0x2201
    func dpiChoices(index: UInt8, sensor: UInt8 = 0) throws(HIDPPError) -> [Int] {
        AdjustableDPI.parseList(try call(featureIndex: index, function: 1, parameters: [sensor]))
    }

    func dpi(index: UInt8, sensor: UInt8 = 0) throws(HIDPPError) -> (dpi: Int, defaultDPI: Int?) {
        guard let d = AdjustableDPI.parseCurrent(try call(featureIndex: index, function: 2, parameters: [sensor])) else { throw .malformedReply }
        return d
    }

    func setDPI(index: UInt8, sensor: UInt8 = 0, _ dpi: Int) throws(HIDPPError) {
        let v = UInt16(clamping: dpi)
        _ = try call(featureIndex: index, function: 3, parameters: [sensor, UInt8(v >> 8), UInt8(v & 0xFF)])
    }

    // 0x1000 / 0x1004
    func batteryStatus(index: UInt8) throws(HIDPPError) -> BatteryReading {
        guard let b = BatteryReading.parseBatteryStatus(try call(featureIndex: index, function: 0)) else { throw .malformedReply }
        return b
    }

    /// 0x1004 getCapabilities: [supported levels, flags]. Flag bit 1 = reports a percentage.
    func unifiedBatteryHasPercent(index: UInt8) throws(HIDPPError) -> Bool {
        let p = try call(featureIndex: index, function: 0)
        guard p.count >= 2 else { throw .malformedReply }
        return p[1] & 0x02 != 0
    }

    func unifiedBattery(index: UInt8, hasPercent: Bool) throws(HIDPPError) -> BatteryReading {
        guard let b = BatteryReading.parseUnified(try call(featureIndex: index, function: 1), hasPercent: hasPercent) else { throw .malformedReply }
        return b
    }

    // 0x8060
    func reportRateChoices(index: UInt8) throws(HIDPPError) -> [Int] {
        ReportRate.parseList(try call(featureIndex: index, function: 0))
    }

    func reportRate(index: UInt8) throws(HIDPPError) -> Int {
        guard let ms = try call(featureIndex: index, function: 1).first else { throw .malformedReply }
        return Int(ms)
    }

    func setReportRate(index: UInt8, ms: Int) throws(HIDPPError) {
        _ = try call(featureIndex: index, function: 2, parameters: [UInt8(clamping: ms)])
    }
}

@inline(__always)
func be16(_ p: [UInt8], _ offset: Int) -> UInt16 {
    UInt16(p[offset]) << 8 | UInt16(p[offset + 1])
}
