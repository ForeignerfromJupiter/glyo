/// Every way a HID++ exchange can fail, with the reason kept. That lets the UI, retries and
/// tests tell "the mouse is asleep" apart from "the mouse said no" and "the reply was garbled".
public enum HIDPPError: Error, Equatable, Sendable, CustomStringConvertible {
    /// No matching reply before the deadline. Usually the device is asleep or out of range.
    case timeout
    /// The device answered with a HID++ 2.0 error code.
    case hidpp20(HIDPP20ErrorCode)
    /// The receiver or device answered with a HID++ 1.0 error code.
    case hidpp10(HIDPP10ErrorCode)
    /// The reply arrived but didn't have the expected shape.
    case malformedReply
    /// The device doesn't have the requested feature.
    case featureNotSupported(UInt16)
    /// The OS refused to send the report (an IOReturn code).
    case ioFailure(Int32)
    /// The device can't send HID++ reports at all.
    case notHIDPPCapable
    case parametersTooLong
    /// The channel was closed (device unplugged, app quitting).
    case closed

    public var description: String {
        switch self {
        case .timeout: "no reply (device asleep or out of range?)"
        case let .hidpp20(code): "HID++ 2.0 error \(code)"
        case let .hidpp10(code): "HID++ 1.0 error \(code)"
        case .malformedReply: "malformed reply"
        case let .featureNotSupported(id): String(format: "feature 0x%04X not supported", id)
        case let .ioFailure(code): String(format: "I/O failure 0x%08X", UInt32(bitPattern: code))
        case .notHIDPPCapable: "not a HID++ device"
        case .parametersTooLong: "request parameters too long"
        case .closed: "channel closed"
        }
    }

    /// Worth retrying after a short pause.
    public var isBusy: Bool {
        switch self {
        case .hidpp20(.busy), .hidpp10(.busy): true
        default: false
        }
    }

    /// The device behind a receiver slot isn't reachable right now (off, asleep, out of range).
    public var meansDeviceOffline: Bool {
        switch self {
        case .timeout, .hidpp10(.resourceError), .hidpp10(.unknownDevice), .hidpp10(.connectFail): true
        default: false
        }
    }
}

/// HID++ 2.0 error codes.
public enum HIDPP20ErrorCode: Equatable, Sendable, CustomStringConvertible {
    case noError, unknown, invalidArgument, outOfRange, hardwareError, logitechInternal
    case invalidFeatureIndex, invalidFunctionID, busy, unsupported
    case other(UInt8)

    public init(rawValue: UInt8) {
        switch rawValue {
        case 0x00: self = .noError
        case 0x01: self = .unknown
        case 0x02: self = .invalidArgument
        case 0x03: self = .outOfRange
        case 0x04: self = .hardwareError
        case 0x05: self = .logitechInternal
        case 0x06: self = .invalidFeatureIndex
        case 0x07: self = .invalidFunctionID
        case 0x08: self = .busy
        case 0x09: self = .unsupported
        default: self = .other(rawValue)
        }
    }

    public var description: String {
        switch self {
        case .noError: "no error"
        case .unknown: "unknown"
        case .invalidArgument: "invalid argument"
        case .outOfRange: "out of range"
        case .hardwareError: "hardware error"
        case .logitechInternal: "Logitech internal"
        case .invalidFeatureIndex: "invalid feature index"
        case .invalidFunctionID: "invalid function"
        case .busy: "busy"
        case .unsupported: "unsupported"
        case let .other(raw): String(format: "0x%02X", raw)
        }
    }
}

/// HID++ 1.0 error codes.
public enum HIDPP10ErrorCode: Equatable, Sendable, CustomStringConvertible {
    case success, invalidSubID, invalidAddress, invalidValue, connectFail, tooManyDevices
    case alreadyExists, busy, unknownDevice, resourceError, requestUnavailable
    case invalidParameterValue, wrongPINCode
    case other(UInt8)

    public init(rawValue: UInt8) {
        switch rawValue {
        case 0x00: self = .success
        case 0x01: self = .invalidSubID
        case 0x02: self = .invalidAddress
        case 0x03: self = .invalidValue
        case 0x04: self = .connectFail
        case 0x05: self = .tooManyDevices
        case 0x06: self = .alreadyExists
        case 0x07: self = .busy
        case 0x08: self = .unknownDevice
        case 0x09: self = .resourceError
        case 0x0A: self = .requestUnavailable
        case 0x0B: self = .invalidParameterValue
        case 0x0C: self = .wrongPINCode
        default: self = .other(rawValue)
        }
    }

    public var description: String {
        switch self {
        case .success: "success"
        case .invalidSubID: "invalid sub ID"
        case .invalidAddress: "invalid address"
        case .invalidValue: "invalid value"
        case .connectFail: "connect failed"
        case .tooManyDevices: "too many devices"
        case .alreadyExists: "already exists"
        case .busy: "busy"
        case .unknownDevice: "unknown device"
        case .resourceError: "resource error"
        case .requestUnavailable: "request unavailable"
        case .invalidParameterValue: "invalid parameter value"
        case .wrongPINCode: "wrong PIN code"
        case let .other(raw): String(format: "0x%02X", raw)
        }
    }
}
