import Foundation
import Testing
@testable import HIDPP

@Suite struct HIDPPReportEncodingTests {
    @Test func featureRequestPacksFunctionAndSoftwareID() throws {
        let request = try HIDPPRequest.feature(deviceIndex: 0xFF, featureIndex: 0x05, function: 0x01, parameters: [0x10], long: true)
        #expect(request.report.bytes == [0x11, 0xFF, 0x05, 0x1A, 0x10] + [UInt8](repeating: 0, count: 15))
        #expect(request.report.function == 1)
        #expect(request.report.softwareIDNibble == HIDPP.softwareID)
    }

    @Test func shortFeatureRequestIsSevenBytes() throws {
        let request = try HIDPPRequest.feature(deviceIndex: 2, featureIndex: 0, function: 0, parameters: [0x00, 0x05], long: false)
        #expect(request.report.bytes == [0x10, 0x02, 0x00, 0x0A, 0x00, 0x05, 0x00])
    }

    @Test func registerRequestIsShort() throws {
        let request = try HIDPPRequest.register(deviceIndex: 0xFF, subID: 0x83, register: 0xB5, parameters: [0x20])
        #expect(request.report.bytes == [0x10, 0xFF, 0x83, 0xB5, 0x20, 0x00, 0x00])
    }

    @Test func rejectsOversizedParameters() {
        #expect(throws: HIDPPError.parametersTooLong) {
            _ = try HIDPPRequest.register(deviceIndex: 0xFF, subID: 0x80, register: 0, parameters: [1, 2, 3, 4])
        }
        #expect(throws: HIDPPError.parametersTooLong) {
            _ = try HIDPPRequest.feature(deviceIndex: 0xFF, featureIndex: 1, function: 16, long: true)
        }
    }

    @Test func decodingValidatesIDAndLength() {
        #expect(HIDPPReport(bytes: []) == nil)
        #expect(HIDPPReport(bytes: [0x10, 1, 2]) == nil)
        #expect(HIDPPReport(bytes: [0x02, 0, 0, 0, 0, 0, 0]) == nil, "mouse movement report, not HID++")
        #expect(HIDPPReport(bytes: [0x11] + [UInt8](repeating: 0, count: 10)) == nil)
        #expect(HIDPPReport(bytes: [0x10, 1, 2, 3, 4, 5, 6, 99])?.bytes.count == 7, "extra bytes are trimmed")
    }
}

@Suite struct HIDPPMatchingTests {
    let request = try! HIDPPRequest.feature(deviceIndex: 0xFF, featureIndex: 0x03, function: 0x02, long: true)

    private func report(_ bytes: [UInt8]) -> HIDPPReport {
        HIDPPReport(bytes: bytes + [UInt8](repeating: 0, count: 20 - bytes.count))!
    }

    @Test func matchesReplyWithSameFeatureFunctionAndSoftwareID() {
        #expect(request.classify(report([0x11, 0xFF, 0x03, 0x2A, 0x01]), acceptedIndices: [0xFF]) != .unrelated)
    }

    @Test func ignoresOtherSoftwaresReplies() {
        // Same feature and function, but software ID 0x1 (another app).
        #expect(request.classify(report([0x11, 0xFF, 0x03, 0x21, 0x01]), acceptedIndices: [0xFF]) == .unrelated)
    }

    @Test func ignoresWrongDeviceIndex() {
        #expect(request.classify(report([0x11, 0x02, 0x03, 0x2A]), acceptedIndices: [0xFF]) == .unrelated)
        #expect(request.classify(report([0x11, 0x00, 0x03, 0x2A]), acceptedIndices: [0xFF, 0x00]) != .unrelated)
    }

    @Test func decodesHIDPP20Error() {
        let match = request.classify(report([0x11, 0xFF, 0xFF, 0x03, 0x2A, 0x08]), acceptedIndices: [0xFF])
        #expect(match == .error(.hidpp20(.busy)))
    }

    @Test func decodesHIDPP10ErrorForFeatureCall() {
        let short = HIDPPReport(bytes: [0x10, 0xFF, 0x8F, 0x03, 0x2A, 0x01, 0x00])!
        #expect(request.classify(short, acceptedIndices: [0xFF]) == .error(.hidpp10(.invalidSubID)))
    }

    @Test func decodesRegisterError() throws {
        let reg = try HIDPPRequest.register(deviceIndex: 0xFF, subID: 0x83, register: 0xB5, parameters: [0x22])
        let err = HIDPPReport(bytes: [0x10, 0xFF, 0x8F, 0x83, 0xB5, 0x02, 0x00])!
        #expect(reg.classify(err, acceptedIndices: [0xFF]) == .error(.hidpp10(.invalidAddress)))
    }
}

@Suite struct HIDPPChannelTests {
    @Test func refusesDevicesThatCannotSendHIDPP() {
        #expect(throws: HIDPPError.notHIDPPCapable) { _ = try HIDPPChannel(io: MockHIDPPDevice(maxOutputReportSize: 2)) }
    }

    @Test func usesShortReportsWhenLongAreUnsupported() throws {
        let (channel, device) = MockHIDPPDevice.makeChannel(maxOutputReportSize: 7) { [shortReply(to: $0, [4, 5, $0[6]])] }
        let version = try HIDPPEndpoint.direct(channel).protocolVersion()
        #expect(version == (4, 5))
        #expect(device.sent.first?.count == 7)
    }

    @Test func readsNameAndFeatureTable() throws {
        let mouse = SimulatedMouse(name: "MX Master 3S", features: [0x0001, 0x0005, 0x1B04, 0x2110, 0x2121, 0x2150, 0x2201, 0x1004])
        let (channel, _) = MockHIDPPDevice.makeChannel(respond: mouse.respond)
        let endpoint = HIDPPEndpoint.direct(channel)
        #expect(try endpoint.deviceName() == "MX Master 3S")
        #expect(try endpoint.deviceType() == 3)
        let features = try endpoint.features()
        #expect(features.map(\.id) == [0x0000] + mouse.features)
        #expect(features.compactMap(\.known).contains(.smartShift))
        #expect(throws: HIDPPError.featureNotSupported(0x8060)) { _ = try endpoint.featureIndex(of: 0x8060) }
    }

    @Test func longNamesAreAssembledFromChunks() throws {
        let mouse = SimulatedMouse(name: "G304 Lightspeed Wireless Gaming Mouse", features: [0x0001, 0x0005])
        let (channel, _) = MockHIDPPDevice.makeChannel(respond: mouse.respond)
        #expect(try HIDPPEndpoint.direct(channel).deviceName() == "G304 Lightspeed Wireless Gaming Mouse")
    }

    @Test func acceptsDirectRepliesFromIndexZero() throws {
        let mouse = SimulatedMouse(name: "M1", features: [0x0001, 0x0005], replyIndex: 0x00)
        let (channel, _) = MockHIDPPDevice.makeChannel(respond: mouse.respond)
        #expect(try HIDPPEndpoint.direct(channel).deviceName() == "M1")
    }

    @Test func timesOutWhenNobodyAnswers() {
        let (channel, _) = MockHIDPPDevice.makeChannel { _ in [] }
        let endpoint = HIDPPEndpoint(channel: channel, deviceIndex: 0xFF, acceptedIndices: [0xFF], timeout: 0.05)
        #expect(throws: HIDPPError.timeout) { _ = try endpoint.protocolVersion() }
    }

    @Test func retriesBusyThenSucceeds() throws {
        var calls = 0
        let (channel, _) = MockHIDPPDevice.makeChannel { request in
            calls += 1
            if calls < 3 {
                var e: [UInt8] = [0x11, 0xFF, 0xFF, request[2], request[3], 0x08]
                e += [UInt8](repeating: 0, count: 14)
                return [e]
            }
            return [longReply(to: request, [4, 2, request[6]])]
        }
        #expect(try HIDPPEndpoint.direct(channel).protocolVersion() == (4, 2))
        #expect(calls == 3)
    }

    @Test func busyForeverEventuallyFails() {
        let (channel, _) = MockHIDPPDevice.makeChannel { request in
            var e: [UInt8] = [0x11, 0xFF, 0xFF, request[2], request[3], 0x08]
            e += [UInt8](repeating: 0, count: 14)
            return [e]
        }
        #expect(throws: HIDPPError.hidpp20(.busy)) { _ = try HIDPPEndpoint.direct(channel).protocolVersion() }
    }

    @Test func unrelatedTrafficGoesToNotificationHandler() throws {
        let received = LockedBox<[HIDPPReport]>([])
        let (channel, _) = MockHIDPPDevice.makeChannel { request in
            // A notification arrives first, then the real reply.
            [[0x10, 0x01, 0x41, 0x04, 0x02, 0x74, 0x40], longReply(to: request, [4, 2, request[6]])]
        }
        channel.notificationHandler = { report in received.mutate { $0.append(report) } }
        _ = try HIDPPEndpoint.direct(channel).protocolVersion()
        #expect(received.value.count == 1)
        #expect(ReceiverConnectionEvent(received.value[0]) == ReceiverConnectionEvent(HIDPPReport(bytes: [0x10, 0x01, 0x41, 0x04, 0x02, 0x74, 0x40])!))
    }

    @Test func closedChannelFailsFast() {
        let (channel, _) = MockHIDPPDevice.makeChannel { _ in [] }
        channel.close()
        #expect(throws: HIDPPError.closed) { _ = try HIDPPEndpoint.direct(channel).protocolVersion() }
    }

    @Test func closeWakesAWaitingRequest() async {
        let (channel, _) = MockHIDPPDevice.makeChannel { _ in [] }
        let endpoint = HIDPPEndpoint(channel: channel, deviceIndex: 0xFF, acceptedIndices: [0xFF], timeout: 5)
        let started = Date()
        let task = Task.detached { () -> HIDPPError? in
            do { _ = try endpoint.protocolVersion(); return nil } catch { return error as? HIDPPError }
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        channel.close()
        #expect(await task.value == .closed)
        #expect(Date().timeIntervalSince(started) < 2)
    }
}

@Suite struct HIDPPReceiverTests {
    /// A Lightspeed receiver with a G304 in slot 1.
    private func lightspeedReceiver(_ request: [UInt8]) -> [[UInt8]] {
        switch (request[2], request[3], request[4]) {
        case (0x81, 0x02, _):
            return [shortReply(to: request, [0x00, 0x01, 0x00])]
        case (0x83, 0xB5, 0x20):
            // page, dest, interval, wpid hi, wpid lo, -, -, kind
            return [longReply(to: request, [0x20, 0x07, 0x08, 0x40, 0x74, 0x00, 0x00, 0x02])]
        case (0x83, 0xB5, 0x40):
            return [longReply(to: request, [0x40, 0x04] + Array("G304".utf8))]
        case (0x83, 0xB5, _):
            return [[0x10, 0xFF, 0x8F, 0x83, 0xB5, 0x03, 0x00]]
        case (0x81, 0x00, _):
            return [shortReply(to: request, [0x00, 0x00, 0x00])]
        case (0x80, _, _):
            return [shortReply(to: request, [])]
        default:
            return []
        }
    }

    @Test func readsSlotPairingAndName() throws {
        let (channel, device) = MockHIDPPDevice.makeChannel(respond: lightspeedReceiver)
        let receiver = HIDPPEndpoint.receiver(channel)
        #expect(try receiver.connectedDeviceCount() == 1)
        let pairing = try receiver.pairing(slot: 1)
        #expect(pairing == ReceiverPairing(slot: 1, wirelessPID: 0x4074, kind: .mouse))
        #expect(try receiver.pairedName(slot: 1) == "G304")
        #expect(throws: HIDPPError.hidpp10(.invalidValue)) { _ = try receiver.pairing(slot: 2) }
        try receiver.enableConnectionNotifications()
        #expect(device.sent.last == [0x10, 0xFF, 0x80, 0x00, 0x00, 0x09, 0x00])
    }

    @Test func parsesConnectionNotifications() {
        let online = ReceiverConnectionEvent(HIDPPReport(bytes: [0x10, 0x01, 0x41, 0x04, 0x02, 0x74, 0x40])!)
        #expect(online?.connected == true)
        #expect(online?.kind == .mouse)
        let offline = ReceiverConnectionEvent(HIDPPReport(bytes: [0x10, 0x01, 0x41, 0x04, 0x42, 0x74, 0x40])!)
        #expect(offline?.connected == false)
        #expect(ReceiverConnectionEvent(HIDPPReport(bytes: [0x10, 0xFF, 0x41, 0x04, 0x02, 0x00, 0x00])!) == nil, "receiver index is not a slot")
    }

    @Test func recognizesReceiverFamilies() {
        #expect(LogitechReceiverFamily.family(forProductID: 0xC539) == .lightspeed)
        #expect(LogitechReceiverFamily.family(forProductID: 0xC548) == .bolt)
        #expect(LogitechReceiverFamily.family(forProductID: 0xC52B) == .unifying)
        #expect(LogitechReceiverFamily.family(forProductID: 0xC077) == nil, "a wired mouse is not a receiver")
    }
}

/// Upgrade 7 (started early): the decoder and matcher must survive any bytes a glitchy device sends.
@Suite struct HIDPPErrorTests {
    @Test func everyErrorHasAReadableDescription() {
        for raw in UInt8.min...UInt8.max {
            #expect(!HIDPPError.hidpp20(HIDPP20ErrorCode(rawValue: raw)).description.isEmpty)
            #expect(!HIDPPError.hidpp10(HIDPP10ErrorCode(rawValue: raw)).description.isEmpty)
        }
        #expect(HIDPPError.hidpp20(.busy).description == "HID++ 2.0 error busy")
        #expect(HIDPPError.hidpp10(.other(0x42)).description == "HID++ 1.0 error 0x42")
    }
}

@Suite struct HIDPPFuzzTests {
    struct SplitMix64: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    @Test func randomBytesNeverCrashTheDecoderOrMatcher() throws {
        var rng = SplitMix64(state: 0xC0FFEE)
        let requests = [
            try HIDPPRequest.feature(deviceIndex: 0xFF, featureIndex: 3, function: 1, long: true),
            try HIDPPRequest.register(deviceIndex: 0xFF, subID: 0x83, register: 0xB5, parameters: [0x20]),
        ]
        for _ in 0..<50_000 {
            let length = Int.random(in: 0...32, using: &rng)
            var bytes = (0..<length).map { _ in UInt8.random(in: 0...255, using: &rng) }
            if !bytes.isEmpty, Bool.random(using: &rng) { bytes[0] = Bool.random(using: &rng) ? 0x10 : 0x11 }
            guard let report = HIDPPReport(bytes: bytes) else { continue }
            for request in requests {
                _ = request.classify(report, acceptedIndices: [0xFF, 0x00])
            }
            _ = ReceiverConnectionEvent(report)
            _ = HIDPPText.decode(Array(report.parameters))
        }
    }

    @Test func garbledRepliesBecomeCleanErrorsNotHangs() throws {
        var rng = SplitMix64(state: 42)
        for _ in 0..<300 {
            let garbage = (0..<20).map { _ in UInt8.random(in: 0...255, using: &rng) }
            let (channel, _) = MockHIDPPDevice.makeChannel { request in
                // A reply that matches the header but carries random content.
                [longReply(to: request, Array(garbage[4...]))]
            }
            let endpoint = HIDPPEndpoint(channel: channel, deviceIndex: 0xFF, acceptedIndices: [0xFF], timeout: 0.05)
            do { _ = try endpoint.deviceName() } catch { #expect(error is HIDPPError) }
            do { _ = try endpoint.features() } catch { #expect(error is HIDPPError) }
            do { _ = try endpoint.pairing(slot: 1) } catch { #expect(error is HIDPPError) }
            do { _ = try endpoint.pairedName(slot: 1) } catch { #expect(error is HIDPPError) }
        }
    }
}

final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ value: T) { _value = value }
    var value: T { lock.withLock { _value } }
    func mutate(_ body: (inout T) -> Void) { lock.withLock { body(&_value) } }
}
