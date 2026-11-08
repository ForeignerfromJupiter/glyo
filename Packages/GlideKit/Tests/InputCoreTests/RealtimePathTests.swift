import CoreGraphics
import Foundation
import GlideModel
import Testing
@testable import InputCore

@Suite struct LatencyTests {
    @Test func percentilesUseNearestRank() {
        let sorted = (1...100).map(Double.init)
        #expect(LatencySummary.percentile(50, ofSorted: sorted) == 50)
        #expect(LatencySummary.percentile(99, ofSorted: sorted) == 99)
        #expect(LatencySummary.percentile(100, ofSorted: sorted) == 100)
        #expect(LatencySummary.percentile(99, ofSorted: [7]) == 7)
        #expect(LatencySummary.percentile(99, ofSorted: []) == 0)
    }

    @Test func summaryConvertsTicksToMicroseconds() {
        // Identity clock: 1 tick = 1 ns.
        let ticks: [UInt64] = (1...1000).map { UInt64($0) * 1000 }  // 1 µs ... 1000 µs
        let summary = LatencySummary.make(fromTicks: ticks, maxEverTicks: 5_000_000, nanosPerTick: { $0 })
        #expect(summary.sampleCount == 1000)
        #expect(summary.p50Micros == 500)
        #expect(summary.p99Micros == 990)
        #expect(summary.maxRecentMicros == 1000)
        #expect(summary.maxEverMicros == 5000)
    }

    @Test func ringKeepsOnlyMostRecentSamplesInOrder() {
        let ring = LatencyRing(capacity: 4)
        for t in 1...10 { ring.record(ticks: UInt64(t)) }
        #expect(ring.totalCount == 10)
        #expect(ring.recentTicks() == [7, 8, 9, 10])
        #expect(ring.maxEverTicks == 10)
    }

    @Test func ringRoundsCapacityToPowerOfTwo() {
        #expect(LatencyRing(capacity: 1000).capacity == 1024)
    }
}

@Suite struct ScrollRecorderTests {
    private func scrollEvent(lines: Int32) -> CGEvent {
        CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: lines, wheel2: 0, wheel3: 0)!
    }

    @Test func capturesOnlyWhileRecording() {
        let recorder = ScrollRecorder(capacity: 16)
        recorder.capture(scrollEvent(lines: 1), timestampTicks: 1)
        #expect(recorder.recordedCount == 0)
        recorder.start()
        recorder.capture(scrollEvent(lines: 3), timestampTicks: MachClock.ticks(fromNanoseconds: 1_000_000_000))
        recorder.capture(scrollEvent(lines: -2), timestampTicks: MachClock.ticks(fromNanoseconds: 1_500_000_000))
        let recording = recorder.stop(label: "test")
        #expect(recording.samples.map(\.lineDeltaY) == [3, -2])
        #expect(abs(recording.samples[1].time - 0.5) < 0.001)
        #expect(recording.truncated == false)
        recorder.capture(scrollEvent(lines: 9), timestampTicks: 5)
        #expect(recorder.recordedCount == 2, "stopped recorder must ignore events")
    }

    @Test func marksTruncatedWhenFull() {
        let recorder = ScrollRecorder(capacity: 2)
        recorder.start()
        for i in 0..<5 { recorder.capture(scrollEvent(lines: 1), timestampTicks: UInt64(i)) }
        let recording = recorder.stop(label: "")
        #expect(recording.samples.count == 2)
        #expect(recording.truncated)
    }
}

@Suite struct TapSessionTests {
    @MainActor @Test func passesEventsThroughUnchangedAndAdoptsSnapshots() {
        let shared = RTShared()
        let publisher = SnapshotPublisher(shared: shared)
        let session = TapSession(shared: shared)
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 12, wheel2: 0, wheel3: 0)!

        publisher.publish(passThrough: true)
        let out = session.handle(type: .scrollWheel, event: event)
        #expect(out?.takeUnretainedValue() === event)
        #expect(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 12)
        #expect(shared.eventsSeen.load() == 1)
        #expect(shared.adoptedGeneration.load() == 1)
        #expect(shared.busySince.load() == 0)

        // Old snapshots are freed on the main thread only after the RT side moves on (upgrade 4).
        publisher.publish(passThrough: true)
        publisher.publish(passThrough: true)
        #expect(publisher.liveCount == 3)
        _ = session.handle(type: .scrollWheel, event: event)
        #expect(shared.adoptedGeneration.load() == 3)
        publisher.collectRetired()
        #expect(publisher.liveCount == 1)
    }

    /// Upgrade 1: the tap callback must stay far below the 1 ms budget at p99.
    @Test func callbackP99IsUnderOneMillisecond() {
        let shared = RTShared()
        let session = TapSession(shared: shared)
        let events: [(CGEventType, CGEvent)] = [
            (.scrollWheel, CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)!),
            (.leftMouseDown, CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left)!),
            (.otherMouseDragged, CGEvent(mouseEventSource: nil, mouseType: .otherMouseDragged, mouseCursorPosition: .zero, mouseButton: .center)!),
        ]
        shared.recorder.start()  // include the recorder's cost in the measurement
        for i in 0..<100_000 {
            let (type, event) = events[i % events.count]
            _ = session.handle(type: type, event: event)
        }
        let summary = LatencySummary.make(fromTicks: shared.latency.recentTicks(), maxEverTicks: shared.latency.maxEverTicks)
        #expect(shared.eventsSeen.load() == 100_000)
        #expect(summary.p99Micros < 1000, "p99 was \(summary.p99Micros) µs")
    }
}
