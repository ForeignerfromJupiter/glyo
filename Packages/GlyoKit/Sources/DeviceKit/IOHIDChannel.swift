import Foundation
import HIDPP
import IOKit.hid

/// A HID++ channel over a real IOHIDDevice.
///
/// It opens its own IOHIDDevice for the service, so it's independent of the discovery manager. Input
/// reports arrive on `ioQueue` and are fed to the `HIDPPChannel`. Requests block a different queue
/// (the prober's), never this one.
final class IOHIDChannel: HIDPPDeviceIO, @unchecked Sendable {
    let device: IOHIDDevice
    let maxOutputReportSize: Int
    private(set) var channel: HIDPPChannel!
    private let ioQueue: DispatchQueue
    private let buffer: UnsafeMutablePointer<UInt8>
    private let bufferLength: Int
    private let cancelled = DispatchSemaphore(value: 0)
    private let stateLock = NSLock()
    private var active = false
    /// Developer fixture capture (`-GlyoCaptureHIDPP YES`): every report sent and received, in order.
    let capture: HIDPPCapture? = {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "GlyoCaptureHIDPP") ? HIDPPCapture() : nil
        #else
        nil
        #endif
    }()

    /// Opens a HID++ channel to the device behind `service`. Returns nil if the device can't be opened
    /// (usually Input Monitoring is off, or another app has seized it).
    static func open(service: io_service_t, label: String) -> IOHIDChannel? {
        guard let device = IOHIDDeviceCreate(kCFAllocatorDefault, service) else { return nil }
        let maxOutput = (IOHIDDeviceGetProperty(device, kIOHIDMaxOutputReportSizeKey as CFString) as? Int) ?? 0
        let maxInput = (IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int) ?? 0
        guard maxOutput >= HIDPP.shortReportLength else { return nil }
        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return nil }
        let channel = IOHIDChannel(device: device, maxOutput: maxOutput, maxInput: maxInput, label: label)
        guard let hidpp = try? HIDPPChannel(io: channel) else {
            channel.close()
            return nil
        }
        channel.channel = hidpp
        channel.activate()
        return channel
    }

    private init(device: IOHIDDevice, maxOutput: Int, maxInput: Int, label: String) {
        self.device = device
        maxOutputReportSize = maxOutput
        bufferLength = max(maxInput, 64)
        buffer = .allocate(capacity: bufferLength)
        ioQueue = DispatchQueue(label: "io.github.foreignerfromjupiter.Glyo.hidpp-io.\(label)", qos: .utility)
    }

    private func activate() {
        IOHIDDeviceSetDispatchQueue(device, ioQueue)
        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferLength, IOHIDChannelCallbacks.inputReport, Unmanaged.passUnretained(self).toOpaque())
        let device = self.device, buffer = self.buffer, cancelled = self.cancelled
        IOHIDDeviceSetCancelHandler(device) {
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
            buffer.deallocate()
            cancelled.signal()
        }
        IOHIDDeviceActivate(device)
        stateLock.withLock { active = true }
    }

    func send(_ report: [UInt8]) throws(HIDPPError) {
        capture?.add("out", report)
        let status = report.withUnsafeBufferPointer { pointer in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(report[0]), pointer.baseAddress!, pointer.count)
        }
        guard status == kIOReturnSuccess else { throw .ioFailure(status) }
    }

    fileprivate func deliver(_ pointer: UnsafeMutablePointer<UInt8>, length: Int) {
        guard length > 0 else { return }
        let bytes = Array(UnsafeBufferPointer(start: pointer, count: length))
        capture?.add("in", bytes)
        channel?.receive(bytes)
    }

    /// Closes the channel. Safe to call more than once and from any queue except `ioQueue`.
    func close() {
        channel?.close()
        let wasActive = stateLock.withLock { () -> Bool in
            defer { active = false }
            return active
        }
        if wasActive {
            IOHIDDeviceCancel(device)
            _ = cancelled.wait(timeout: .now() + 2)
        } else {
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
            buffer.deallocate()
        }
    }
}

/// C callbacks live outside any actor-isolated type. A closure that inherits main-actor isolation traps
/// when IOKit calls it on another queue (the Nov 9, 2026 crash; see TapSession.callback).
enum IOHIDChannelCallbacks {
    static let inputReport: IOHIDReportCallback = { context, _, _, _, _, report, length in
        guard let context else { return }
        Unmanaged<IOHIDChannel>.fromOpaque(context).takeUnretainedValue().deliver(report, length: length)
    }
}

/// Request/reply bytes recorded from a real mouse, saved as a test fixture. Only HID++ protocol traffic
/// is recorded (names, settings, button presses as control IDs), never keystrokes.
final class HIDPPCapture: @unchecked Sendable {
    struct Entry: Codable { var dir: String; var hex: String }
    private let lock = NSLock()
    private var entries: [Entry] = []

    func add(_ direction: String, _ bytes: [UInt8]) {
        let hex = bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
        lock.withLock { if entries.count < 2000 { entries.append(Entry(dir: direction, hex: hex)) } }
    }

    func write(name: String, to directory: URL) {
        let entries = lock.withLock { self.entries }
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: " ", with: "-").lowercased()
        let url = directory.appendingPathComponent("hidpp-captures").appendingPathComponent("\(safe).json")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        try? encoder.encode(entries).write(to: url, options: .atomic)
    }
}
