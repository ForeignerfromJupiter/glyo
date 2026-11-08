import Foundation
import Testing
@testable import GlideModel

@Suite struct ScrollRecordingTests {
    private func sample(_ t: Double, _ y: Double, phase: Int64 = 0, momentum: Int64 = 0) -> ScrollSample {
        ScrollSample(
            time: t,
            lineDeltaY: Int64(y.rounded()), lineDeltaX: 0,
            pointDeltaY: Int64((y * 10).rounded()), pointDeltaX: 0,
            fixedDeltaY: y, fixedDeltaX: 0,
            isContinuous: phase != 0 || momentum != 0,
            scrollPhase: phase, momentumPhase: momentum
        )
    }

    @Test func roundTripsLosslessly() throws {
        let original = ScrollRecording(
            recordedAt: Date(timeIntervalSince1970: 1_794_000_000),
            label: "MX Master 3S, slow ratchet",
            truncated: false,
            samples: [sample(0, 1), sample(0.0123456789, -0.333333333333), sample(0.5, 2.75, phase: 2, momentum: 0)]
        )
        let decoded = try ScrollRecording.decode(from: original.encoded())
        #expect(decoded == original)
        #expect(decoded.formatVersion == ScrollRecording.currentFormatVersion)
    }

    @Test func fileContainsOnlyScrollFields() throws {
        let data = try ScrollRecording(recordedAt: .now, label: "", truncated: true, samples: [sample(0, 1)]).encoded()
        let json = try #require(String(data: data, encoding: .utf8))
        for forbidden in ["key", "char", "text", "location"] {
            #expect(!json.lowercased().contains(forbidden), "recording must not contain \(forbidden)")
        }
    }
}
