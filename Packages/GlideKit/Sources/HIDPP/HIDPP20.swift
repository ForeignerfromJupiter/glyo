/// HID++ 2.0 feature IDs Glide uses (Logitech public feature list).
public enum HIDPPFeature: UInt16, CaseIterable, Sendable {
    case root = 0x0000
    case featureSet = 0x0001
    case deviceInformation = 0x0003
    case deviceName = 0x0005
    case friendlyName = 0x0007
    case batteryStatus = 0x1000
    case unifiedBattery = 0x1004
    case changeHost = 0x1814
    case reprogControlsV4 = 0x1B04
    case wirelessStatus = 0x1D4B
    case smartShift = 0x2110
    case smartShiftEnhanced = 0x2111
    case hiResWheel = 0x2121
    case thumbWheel = 0x2150
    case adjustableDPI = 0x2201
    case reportRate = 0x8060
    case onboardProfiles = 0x8100

    /// Short human name, for the device detail view.
    public var displayName: String {
        switch self {
        case .root: "Root"
        case .featureSet: "Feature set"
        case .deviceInformation: "Device information"
        case .deviceName: "Device name"
        case .friendlyName: "Friendly name"
        case .batteryStatus: "Battery status"
        case .unifiedBattery: "Unified battery"
        case .changeHost: "Easy-Switch (change host)"
        case .reprogControlsV4: "Reprogrammable controls"
        case .wirelessStatus: "Wireless status"
        case .smartShift: "SmartShift"
        case .smartShiftEnhanced: "SmartShift with torque"
        case .hiResWheel: "Hi-res wheel"
        case .thumbWheel: "Thumb wheel"
        case .adjustableDPI: "Adjustable DPI"
        case .reportRate: "Report rate"
        case .onboardProfiles: "Onboard profiles"
        }
    }
}

/// One entry from a device's feature table.
public struct HIDPPFeatureInfo: Equatable, Sendable {
    public let id: UInt16
    public let index: UInt8
    /// Feature type flags (bit 7 obsolete, bit 6 hidden, bit 5 engineering).
    public let flags: UInt8
    public let version: UInt8

    public var known: HIDPPFeature? { HIDPPFeature(rawValue: id) }
}

/// HID++ 2.0 calls used for identification (tier 2).
public extension HIDPPEndpoint {
    /// Root function 1. Also works as a "ping": a HID++ 1.0-only device answers with
    /// error `invalidSubID`, and an offline receiver slot answers with a resource or unknown-device error.
    func protocolVersion() throws(HIDPPError) -> (major: UInt8, minor: UInt8) {
        let ping: UInt8 = 0x5A
        let p = try call(featureIndex: 0x00, function: 0x01, parameters: [0, 0, ping])
        guard p.count >= 3, p[2] == ping else { throw .malformedReply }
        return (p[0], p[1])
    }

    /// Root function 0: where a feature lives on this device. Throws `featureNotSupported` if it's absent.
    func featureIndex(of feature: UInt16) throws(HIDPPError) -> UInt8 {
        let p = try call(featureIndex: 0x00, function: 0x00, parameters: [UInt8(feature >> 8), UInt8(feature & 0xFF)])
        guard let index = p.first else { throw .malformedReply }
        guard index != 0 else { throw .featureNotSupported(feature) }
        return index
    }

    /// Reads the whole feature table through FeatureSet (0x0001). Features are discovered at runtime
    /// and never assumed by index (PRD behavior rule).
    func features() throws(HIDPPError) -> [HIDPPFeatureInfo] {
        let setIndex = try featureIndex(of: HIDPPFeature.featureSet.rawValue)
        let countReply = try call(featureIndex: setIndex, function: 0x00)
        guard let count = countReply.first else { throw .malformedReply }
        var result = [HIDPPFeatureInfo(id: 0x0000, index: 0, flags: 0, version: 0)]
        if count > 0 {
            for index in 1...count {
                let p = try call(featureIndex: setIndex, function: 0x01, parameters: [index])
                guard p.count >= 4 else { throw .malformedReply }
                result.append(HIDPPFeatureInfo(id: UInt16(p[0]) << 8 | UInt16(p[1]), index: index, flags: p[2], version: p[3]))
            }
        }
        return result
    }

    /// Marketing name through DeviceName (0x0005), assembled from chunks.
    func deviceName() throws(HIDPPError) -> String {
        let index = try featureIndex(of: HIDPPFeature.deviceName.rawValue)
        let lengthReply = try call(featureIndex: index, function: 0x00)
        guard let length = lengthReply.first, length > 0 else { throw .malformedReply }
        var bytes = [UInt8]()
        while bytes.count < Int(length) {
            let chunk = try call(featureIndex: index, function: 0x01, parameters: [UInt8(bytes.count)])
            guard !chunk.isEmpty else { throw .malformedReply }
            bytes += chunk.prefix(Int(length) - bytes.count)
        }
        return HIDPPText.decode(bytes)
    }

    /// DeviceName function 2: 0 keyboard, 1 remote control, 2 numpad, 3 mouse, 4 trackpad, 5 trackball, ...
    func deviceType() throws(HIDPPError) -> UInt8 {
        let index = try featureIndex(of: HIDPPFeature.deviceName.rawValue)
        guard let type = try call(featureIndex: index, function: 0x02).first else { throw .malformedReply }
        return type
    }
}

enum HIDPPText {
    /// Device strings are NUL-padded UTF-8. Anything invalid is dropped rather than shown as garbage.
    static func decode(_ bytes: [UInt8]) -> String {
        let trimmed = bytes.prefix { $0 != 0 }
        let text = String(decoding: trimmed, as: UTF8.self)
        return text.filter { !$0.isASCII || ($0.asciiValue! >= 0x20 && $0.asciiValue! < 0x7F) }
            .replacingOccurrences(of: "\u{FFFD}", with: "")
            .trimmingCharacters(in: .whitespaces)
    }
}
