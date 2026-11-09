import Foundation
@testable import HIDPP

/// A scriptable fake HID++ device. For each sent report, `respond` returns the reports the
/// "device" sends back, delivered synchronously the way IOKit would deliver them on another queue.
final class MockHIDPPDevice: HIDPPDeviceIO, @unchecked Sendable {
    let maxOutputReportSize: Int
    private let lock = NSLock()
    private var _sent: [[UInt8]] = []
    var respond: ([UInt8]) -> [[UInt8]]
    weak var channel: HIDPPChannel?

    init(maxOutputReportSize: Int = 20, respond: @escaping ([UInt8]) -> [[UInt8]] = { _ in [] }) {
        self.maxOutputReportSize = maxOutputReportSize
        self.respond = respond
    }

    var sent: [[UInt8]] { lock.withLock { _sent } }

    func send(_ report: [UInt8]) throws(HIDPPError) {
        lock.withLock { _sent.append(report) }
        for reply in respond(report) {
            channel?.receive(reply)
        }
    }

    static func makeChannel(maxOutputReportSize: Int = 20, respond: @escaping ([UInt8]) -> [[UInt8]]) -> (HIDPPChannel, MockHIDPPDevice) {
        let device = MockHIDPPDevice(maxOutputReportSize: maxOutputReportSize, respond: respond)
        let channel = try! HIDPPChannel(io: device)
        device.channel = channel
        return (channel, device)
    }
}

/// Builds a long reply echoing a request's header, with the given parameters.
func longReply(to request: [UInt8], index: UInt8? = nil, _ params: [UInt8]) -> [UInt8] {
    var r = [HIDPP.longReportID, index ?? request[1], request[2], request[3]] + params
    r += [UInt8](repeating: 0, count: max(0, 20 - r.count))
    return Array(r.prefix(20))
}

func shortReply(to request: [UInt8], _ params: [UInt8]) -> [UInt8] {
    var r = [HIDPP.shortReportID, request[1], request[2], request[3]] + params
    r += [UInt8](repeating: 0, count: max(0, 7 - r.count))
    return Array(r.prefix(7))
}

/// A tiny simulated HID++ 2.0 mouse with a feature table and a name.
struct SimulatedMouse {
    var name: String
    var features: [UInt16]   // index 0 is root, then these in order from index 1
    var replyIndex: UInt8 = 0xFF

    func respond(_ request: [UInt8]) -> [[UInt8]] {
        let featureIndex = request[2]
        let function = request[3] >> 4
        let params = Array(request[4...])
        func index(of id: UInt16) -> UInt8 { features.firstIndex(of: id).map { UInt8($0 + 1) } ?? 0 }
        switch (featureIndex, function) {
        case (0x00, 0x00):
            let id = UInt16(params[0]) << 8 | UInt16(params[1])
            return [longReply(to: request, index: replyIndex, id == 0 ? [0, 0, 0] : [index(of: id), 0, 0])]
        case (0x00, 0x01):
            return [longReply(to: request, index: replyIndex, [4, 5, params[2]])]
        default:
            break
        }
        let feature = featureIndex == 0 ? 0 : features[Int(featureIndex) - 1]
        let nameBytes = Array(name.utf8)
        switch (feature, function) {
        case (0x0001, 0x00):
            return [longReply(to: request, index: replyIndex, [UInt8(features.count)])]
        case (0x0001, 0x01):
            let id = features[Int(params[0]) - 1]
            return [longReply(to: request, index: replyIndex, [UInt8(id >> 8), UInt8(id & 0xFF), 0, 1])]
        case (0x0005, 0x00):
            return [longReply(to: request, index: replyIndex, [UInt8(nameBytes.count)])]
        case (0x0005, 0x01):
            let offset = Int(params[0])
            return [longReply(to: request, index: replyIndex, Array(nameBytes[offset...].prefix(16)))]
        case (0x0005, 0x02):
            return [longReply(to: request, index: replyIndex, [3])]
        default:
            // HID++ 2.0 error: invalid function
            var e: [UInt8] = [HIDPP.longReportID, replyIndex, 0xFF, featureIndex, request[3], 0x07]
            e += [UInt8](repeating: 0, count: 20 - e.count)
            return [e]
        }
    }
}
