import Foundation
import CoreGraphics
import GlideModel
import GlideRTSupport

/// Captures raw scroll events on the RT thread for the feel lab (upgrade 5).
///
/// Storage is a fixed array of plain structs, allocated once. The RT thread writes one entry
/// per scroll event and then publishes the new count. The main thread reads entries below the
/// published count. Once the buffer is full, recording simply stops and the file is marked
/// truncated. Only scroll fields are read; key events never reach this type.
public struct ScrollRecorder: @unchecked Sendable {
    struct RawSample {
        var timestampTicks: UInt64
        var lineY: Int64, lineX: Int64
        var pointY: Int64, pointX: Int64
        var fixedY: Double, fixedX: Double
        var continuous: Int64
        var phase: Int64
        var momentum: Int64
        /// 0 = input at the HID tap, 1 = Glide's own output.
        var source: Int64
        var sourcePID: Int64
        var userData: Int64
        var senderID: UInt64
    }

    public let capacity: Int
    private let buffer: UnsafeMutablePointer<RawSample>
    private let count = AtomicU64()
    private let enabled = AtomicU64()
    private let overflowed = AtomicU64()

    /// 32,768 samples is about two minutes of continuous trackpad scrolling at 240 Hz (~2.5 MB).
    public init(capacity: Int = 32_768) {
        self.capacity = capacity
        buffer = .allocate(capacity: capacity)
    }

    /// Called by the owner (`RTShared`) when it goes away.
    func deallocate() {
        buffer.deallocate()
        count.deallocate()
        enabled.deallocate()
        overflowed.deallocate()
    }

    public var isRecording: Bool { enabled.load() != 0 }
    public var recordedCount: Int { Int(count.load()) }

    /// Main thread.
    public func start() {
        count.store(0)
        overflowed.store(0)
        enabled.store(1)
    }

    /// RT thread only. Records an incoming scroll event (from the mouse or trackpad).
    @inline(__always) func capture(_ event: CGEvent, timestampTicks: UInt64) {
        capture(event, timestampTicks: timestampTicks, source: 0)
    }

    /// RT thread only. Records an event Glide is about to post, so recordings show input and output
    /// side by side for the feel lab.
    @inline(__always) func captureOutput(_ event: CGEvent, timestampTicks: UInt64) {
        capture(event, timestampTicks: timestampTicks, source: 1)
    }

    @inline(__always) private func capture(_ event: CGEvent, timestampTicks: UInt64, source: Int64) {
        guard enabled.load() != 0 else { return }
        let index = count.load()
        guard index < UInt64(capacity) else {
            overflowed.store(1)
            return
        }
        // CGEvent field getters are plain CoreGraphics reads: no allocation, no lock. The event goes
        // in as a plain pointer so the closure doesn't retain it.
        let eventBits = Unmanaged.passUnretained(event).toOpaque()
        buffer[Int(index)] = _unsafePerformance {
            let event = Unmanaged<CGEvent>.fromOpaque(eventBits).takeUnretainedValue()
            return RawSample(
            timestampTicks: timestampTicks,
            lineY: event.getIntegerValueField(.scrollWheelEventDeltaAxis1),
            lineX: event.getIntegerValueField(.scrollWheelEventDeltaAxis2),
            pointY: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1),
            pointX: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2),
            fixedY: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1),
            fixedX: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2),
            continuous: event.getIntegerValueField(.scrollWheelEventIsContinuous),
            phase: event.getIntegerValueField(.scrollWheelEventScrollPhase),
            momentum: event.getIntegerValueField(.scrollWheelEventMomentumPhase),
            source: source,
            sourcePID: event.getIntegerValueField(.eventSourceUnixProcessID),
            userData: event.getIntegerValueField(.eventSourceUserData),
            // Only while recording: one private CoreGraphics lookup, the same one the tap already uses.
            senderID: glide_event_sender_id(event)
        ) }
        count.store(index + 1)
    }

    /// Main thread. Stops recording and returns everything captured.
    public func stop(label: String, recordedAt: Date = .now) -> ScrollRecording {
        enabled.store(0)
        let n = Int(count.load())
        var samples = [ScrollSample]()
        samples.reserveCapacity(n)
        let origin = n > 0 ? buffer[0].timestampTicks : 0
        for i in 0..<n {
            let raw = buffer[i]
            samples.append(ScrollSample(
                time: Double(MachClock.nanoseconds(fromTicks: raw.timestampTicks &- origin)) / 1e9,
                lineDeltaY: raw.lineY, lineDeltaX: raw.lineX,
                pointDeltaY: raw.pointY, pointDeltaX: raw.pointX,
                fixedDeltaY: raw.fixedY, fixedDeltaX: raw.fixedX,
                isContinuous: raw.continuous != 0,
                scrollPhase: raw.phase, momentumPhase: raw.momentum,
                source: raw.source == 1 ? "glide" : "input",
                sourcePID: raw.sourcePID, userData: raw.userData, senderID: raw.senderID
            ))
        }
        let firstSampleAt = n > 0
            ? recordedAt.addingTimeInterval(-Double(MachClock.nanoseconds(fromTicks: MachClock.now() &- origin)) / 1e9) : nil
        return ScrollRecording(recordedAt: recordedAt, label: label, truncated: overflowed.load() != 0, samples: samples,
                               firstSampleAt: firstSampleAt)
    }
}
