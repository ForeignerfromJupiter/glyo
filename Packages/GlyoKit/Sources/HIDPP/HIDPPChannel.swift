import Dispatch
import Foundation

/// Sends raw reports to one HID device. DeviceKit implements this over IOHIDDevice, and tests use a mock.
public protocol HIDPPDeviceIO: AnyObject, Sendable {
    /// From the device's HID descriptor. Below 7 it can't speak HID++. At 20 or more it takes long reports.
    var maxOutputReportSize: Int { get }
    func send(_ report: [UInt8]) throws(HIDPPError)
}

/// One HID++ conversation with one HID device: a direct mouse or a receiver.
///
/// Requests are synchronous and one at a time. Call them only from a dedicated HID++ work queue,
/// never from the main thread, the RT thread, or the queue that delivers input reports.
/// Input reports come in through `receive(_:)`. Replies wake the waiting request, and everything
/// else (for example receiver connection notifications) goes to `notificationHandler`.
public final class HIDPPChannel: @unchecked Sendable {
    public let io: HIDPPDeviceIO
    /// Long (20-byte) reports for HID++ 2.0 calls when the device accepts them.
    public let prefersLongReports: Bool

    private struct Pending {
        let request: HIDPPRequest
        let accepted: Set<UInt8>
        let semaphore: DispatchSemaphore
        var result: HIDPPRequest.Match?
    }

    private let stateLock = NSLock()
    private let requestLock = NSLock()
    private var pending: Pending?
    private var closed = false
    private var _notificationHandler: (@Sendable (HIDPPReport) -> Void)?

    public init(io: HIDPPDeviceIO) throws(HIDPPError) {
        guard io.maxOutputReportSize >= HIDPP.shortReportLength else { throw .notHIDPPCapable }
        self.io = io
        prefersLongReports = io.maxOutputReportSize >= HIDPP.longReportLength
    }

    /// Unsolicited reports: receiver notifications now, diverted buttons from M4 on.
    public var notificationHandler: (@Sendable (HIDPPReport) -> Void)? {
        get { stateLock.withLock { _notificationHandler } }
        set { stateLock.withLock { _notificationHandler = newValue } }
    }

    /// Feed every input report from the device here, from any thread.
    public func receive(_ bytes: [UInt8]) {
        guard let report = HIDPPReport(bytes: bytes) else { return }
        stateLock.lock()
        if let current = pending, current.result == nil {
            let match = current.request.classify(report, acceptedIndices: current.accepted)
            if match != .unrelated {
                pending?.result = match
                stateLock.unlock()
                current.semaphore.signal()
                return
            }
        }
        let handler = _notificationHandler
        stateLock.unlock()
        handler?(report)
    }

    /// Sends a request and waits for its reply. "Busy" answers are retried a few times
    /// with a short pause, and everything else surfaces as a typed `HIDPPError`.
    public func perform(
        _ request: HIDPPRequest,
        acceptedIndices: Set<UInt8>,
        timeout: TimeInterval = 1.0,
        busyRetries: Int = 3
    ) throws(HIDPPError) -> HIDPPReport {
        var attempt = 0
        while true {
            do {
                return try performOnce(request, acceptedIndices: acceptedIndices, timeout: timeout)
            } catch where error.isBusy && attempt < busyRetries {
                attempt += 1
                Thread.sleep(forTimeInterval: 0.02 * Double(attempt))
            }
        }
    }

    private func performOnce(_ request: HIDPPRequest, acceptedIndices: Set<UInt8>, timeout: TimeInterval) throws(HIDPPError) -> HIDPPReport {
        requestLock.lock()
        defer { requestLock.unlock() }

        let semaphore = DispatchSemaphore(value: 0)
        let isClosed: Bool = stateLock.withLock {
            if closed { return true }
            pending = Pending(request: request, accepted: acceptedIndices, semaphore: semaphore, result: nil)
            return false
        }
        if isClosed { throw .closed }

        do {
            try io.send(request.report.bytes)
        } catch {
            stateLock.withLock { pending = nil }
            throw error
        }

        _ = semaphore.wait(timeout: .now() + timeout)
        let result: HIDPPRequest.Match? = stateLock.withLock {
            defer { pending = nil }
            return closed ? nil : pending?.result
        }
        switch result {
        case let .reply(report): return report
        case let .error(error): throw error
        case .unrelated, nil:
            if stateLock.withLock({ closed }) { throw .closed }
            throw .timeout
        }
    }

    /// Wakes any waiting request and makes all later ones fail with `.closed`.
    public func close() {
        let waiting: DispatchSemaphore? = stateLock.withLock {
            closed = true
            return pending?.semaphore
        }
        waiting?.signal()
    }
}

/// One addressable HID++ device on a channel: a direct device (index 0xFF), a receiver (0xFF),
/// or a device in a receiver slot (1...6).
public struct HIDPPEndpoint: Sendable {
    public let channel: HIDPPChannel
    public let deviceIndex: UInt8
    /// Direct devices sometimes answer from index 0x00 instead of 0xFF.
    public let acceptedIndices: Set<UInt8>
    public let timeout: TimeInterval

    public static func direct(_ channel: HIDPPChannel, timeout: TimeInterval = 1.0) -> HIDPPEndpoint {
        HIDPPEndpoint(channel: channel, deviceIndex: HIDPP.receiverIndex, acceptedIndices: [HIDPP.receiverIndex, 0x00], timeout: timeout)
    }

    public static func receiver(_ channel: HIDPPChannel, timeout: TimeInterval = 0.5) -> HIDPPEndpoint {
        HIDPPEndpoint(channel: channel, deviceIndex: HIDPP.receiverIndex, acceptedIndices: [HIDPP.receiverIndex], timeout: timeout)
    }

    public static func slot(_ slot: UInt8, on channel: HIDPPChannel, timeout: TimeInterval = 0.5) -> HIDPPEndpoint {
        HIDPPEndpoint(channel: channel, deviceIndex: slot, acceptedIndices: [slot], timeout: timeout)
    }

    /// HID++ 2.0 feature call. Returns the reply's parameters (16 bytes for long reports, 3 for short).
    public func call(featureIndex: UInt8, function: UInt8, parameters: [UInt8] = []) throws(HIDPPError) -> [UInt8] {
        let request = try HIDPPRequest.feature(
            deviceIndex: deviceIndex, featureIndex: featureIndex, function: function,
            parameters: parameters, long: channel.prefersLongReports
        )
        return Array(try channel.perform(request, acceptedIndices: acceptedIndices, timeout: timeout).parameters)
    }

    /// HID++ 1.0 register access. Returns the reply's parameters.
    public func register(subID: UInt8, register: UInt8, parameters: [UInt8] = []) throws(HIDPPError) -> [UInt8] {
        let request = try HIDPPRequest.register(deviceIndex: deviceIndex, subID: subID, register: register, parameters: parameters)
        return Array(try channel.perform(request, acceptedIndices: acceptedIndices, timeout: timeout).parameters)
    }
}
