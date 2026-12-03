import Foundation

/// One scroll event as macOS delivered it, captured by the scroll recorder (feel lab, upgrade 5).
///
/// Only scroll fields are recorded: never keys, text or pointer position, so recordings can be
/// shared and checked into test fixtures.
public struct ScrollSample: Codable, Equatable, Sendable {
    /// Seconds since the first sample of the recording.
    public var time: Double
    /// Whole-line deltas (`scrollWheelEventDeltaAxis1/2`). Axis 1 is vertical, axis 2 is horizontal.
    public var lineDeltaY: Int64
    public var lineDeltaX: Int64
    /// Pixel deltas (`scrollWheelEventPointDeltaAxis1/2`).
    public var pointDeltaY: Int64
    public var pointDeltaX: Int64
    /// Fixed-point deltas (`scrollWheelEventFixedPtDeltaAxis1/2`), the finest resolution macOS reports.
    public var fixedDeltaY: Double
    public var fixedDeltaX: Double
    /// True for trackpads and Magic Mouse, false for wheel ticks.
    public var isContinuous: Bool
    /// Raw `scrollWheelEventScrollPhase` (0 none, 1 began, 2 changed, 4 ended, 8 cancelled, 128 may begin).
    public var scrollPhase: Int64
    /// Raw `scrollWheelEventMomentumPhase` (0 none, 1 begin, 2 continue, 3 end).
    public var momentumPhase: Int64
    /// "input" = what the mouse or trackpad sent (seen at the HID tap), "glyo" = what Glyo posted ("glide" in recordings made before the rename).
    /// Missing in older recordings, where everything is input.
    public var source: String?
    /// Process ID of the app that posted the event (0 = the HID system, a real device). Lets a recording tell
    /// a mouse's own ticks apart from scroll events another app re-posts, such as Logi Options+. Missing in older recordings.
    public var sourcePID: Int64?
    /// `eventSourceUserData`, the tag a posting app may put on its events. Missing in older recordings.
    public var userData: Int64?
    /// Registry ID of the HID service that produced the event (0 = posted by software). Missing in older recordings.
    public var senderID: UInt64?

    public init(
        time: Double,
        lineDeltaY: Int64, lineDeltaX: Int64,
        pointDeltaY: Int64, pointDeltaX: Int64,
        fixedDeltaY: Double, fixedDeltaX: Double,
        isContinuous: Bool, scrollPhase: Int64, momentumPhase: Int64, source: String? = nil,
        sourcePID: Int64? = nil, userData: Int64? = nil, senderID: UInt64? = nil
    ) {
        self.source = source
        self.sourcePID = sourcePID
        self.userData = userData
        self.senderID = senderID
        self.time = time
        self.lineDeltaY = lineDeltaY
        self.lineDeltaX = lineDeltaX
        self.pointDeltaY = pointDeltaY
        self.pointDeltaX = pointDeltaX
        self.fixedDeltaY = fixedDeltaY
        self.fixedDeltaX = fixedDeltaX
        self.isContinuous = isContinuous
        self.scrollPhase = scrollPhase
        self.momentumPhase = momentumPhase
    }
}

/// A saved recording: the file format of the feel lab's fixtures.
public struct ScrollRecording: Codable, Equatable, Sendable {
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    public var recordedAt: Date
    /// Free text, e.g. "MX Master 3S, free-spin flick". Filled in by the person recording.
    public var label: String
    /// True if the recorder ran out of room before it was stopped.
    public var truncated: Bool
    public var samples: [ScrollSample]
    /// Wall-clock time of the first sample, so a recording can be lined up with logs. Missing in older recordings.
    public var firstSampleAt: Date?

    public init(recordedAt: Date, label: String, truncated: Bool, samples: [ScrollSample], firstSampleAt: Date? = nil) {
        self.formatVersion = Self.currentFormatVersion
        self.firstSampleAt = firstSampleAt
        self.recordedAt = recordedAt
        self.label = label
        self.truncated = truncated
        self.samples = samples
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decode(from data: Data) throws -> ScrollRecording {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ScrollRecording.self, from: data)
    }
}
