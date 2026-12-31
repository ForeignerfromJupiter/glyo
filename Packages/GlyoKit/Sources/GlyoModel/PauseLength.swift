import Foundation

/// How long a pause from the menu lasts (Dec 31, Ashik's ask).
public enum PauseLength: String, CaseIterable, Sendable {
    case quarterHour
    case hour
    case morning
    case untilResumed


    /// When Glyo comes back by itself. Nil = only when the person resumes it.
    public func end(from now: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .quarterHour: return now.addingTimeInterval(15 * 60)
        case .hour: return now.addingTimeInterval(60 * 60)
        case .morning:
            // Before 4 AM, "tomorrow" is the coming morning. The calendar knows about clock changes.
            let day = Self.isStillNight(now, calendar: calendar) ? now : calendar.date(byAdding: .day, value: 1, to: now) ?? now
            return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day)
        case .untilResumed: return nil
        }
    }

    public func title(from now: Date, calendar: Calendar = .current) -> String {
        switch self {
        case .quarterHour: "15 minutes"
        case .hour: "1 hour"
        case .morning: Self.isStillNight(now, calendar: calendar) ? "This morning" : "Tomorrow"
        case .untilResumed: "No time limit"
        }
    }

    private static func isStillNight(_ now: Date, calendar: Calendar) -> Bool { calendar.component(.hour, from: now) < 4 }
}

/// A pause that ends by itself.
public struct TimedPause: Equatable, Sendable {
    public private(set) var start: Date
    public private(set) var end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    public func isOver(at now: Date) -> Bool { now >= end }

    /// Whole minutes left, rounded up, so it never says 0 while still paused.
    public func minutesLeft(at now: Date) -> Int { max(1, Int((end.timeIntervalSince(now) / 60).rounded(.up))) }

    /// 1 at the start, 0 at the end.
    public func fractionLeft(at now: Date) -> Double {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(max(end.timeIntervalSince(now) / total, 0), 1)
    }

    /// Beside the menu bar icon: "42m", or "15h" once minutes stop mattering.
    public func shortLabel(at now: Date) -> String {
        let minutes = minutesLeft(at: now)
        return minutes < 100 ? "\(minutes)m" : "\(Int((Double(minutes) / 60).rounded()))h"
    }

    /// In the menu: "42 min left", "1 h 12 min left".
    public func longLabel(at now: Date) -> String {
        let minutes = minutesLeft(at: now)
        if minutes < 60 { return "\(minutes) min left" }
        return minutes % 60 == 0 ? "\(minutes / 60) h left" : "\(minutes / 60) h \(minutes % 60) min left"
    }

    /// The next moment the labels change or the pause ends, whichever comes first.
    public func nextChange(after now: Date) -> Date {
        max(now.addingTimeInterval(0.05), end.addingTimeInterval(-60 * Double(minutesLeft(at: now) - 1)))
    }

    public mutating func extend(by seconds: TimeInterval) { end += seconds }
}
