import Foundation
import GlyoModel
import Testing

@Suite struct PauseLengthTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }
    private func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func endsWhenItSays() {
        let now = at(12, 31, 15, 30)
        #expect(PauseLength.quarterHour.end(from: now) == at(12, 31, 15, 45))
        #expect(PauseLength.hour.end(from: now) == at(12, 31, 16, 30))
        #expect(PauseLength.morning.end(from: now, calendar: calendar) == calendar.date(byAdding: .day, value: 1, to: at(12, 31, 8)))
        #expect(PauseLength.untilResumed.end(from: now) == nil)
    }

    @Test func lateAtNightMeansTheComingMorning() {
        #expect(PauseLength.morning.end(from: at(6, 10, 2), calendar: calendar) == at(6, 10, 8))
        #expect(PauseLength.morning.title(from: at(6, 10, 2), calendar: calendar) == "This morning")
        #expect(PauseLength.morning.end(from: at(6, 10, 7), calendar: calendar) == at(6, 11, 8))
        #expect(PauseLength.morning.title(from: at(6, 10, 7), calendar: calendar) == "Tomorrow")
    }

    @Test func morningIsStillEightWhenTheClocksChange() {
        // The night of March 29, 2026 is an hour shorter in London.
        let end = PauseLength.morning.end(from: at(3, 28, 22), calendar: calendar)!
        #expect(calendar.component(.hour, from: end) == 8)
        #expect(end.timeIntervalSince(at(3, 28, 22)) == 9 * 3600)
    }

    @Test func labelsCountDown() {
        let start = at(5, 1, 15, 30)
        var pause = TimedPause(start: start, end: start + 3600)
        #expect(pause.shortLabel(at: start) == "60m")
        #expect(pause.longLabel(at: start) == "1 h left")
        #expect(pause.longLabel(at: start + 18 * 60) == "42 min left")
        #expect(abs(pause.fractionLeft(at: start + 18 * 60) - 0.7) < 1e-9)
        #expect(pause.shortLabel(at: start + 3599) == "1m")
        #expect(!pause.isOver(at: start + 3599))
        #expect(pause.isOver(at: start + 3600))
        pause.extend(by: 15 * 60)
        #expect(pause.longLabel(at: start) == "1 h 15 min left")
        #expect(TimedPause(start: start, end: start + 15.2 * 3600).shortLabel(at: start) == "15h")
    }

    @Test func updatesExactlyWhenAMinutePasses() {
        let start = at(5, 1, 15)
        let pause = TimedPause(start: start, end: start + 900)
        #expect(pause.nextChange(after: start) == start + 60)
        #expect(pause.nextChange(after: start + 60) == start + 120)
        #expect(pause.nextChange(after: start + 70) == start + 120)
        #expect(pause.nextChange(after: start + 850) == start + 900)
        // Walking from change to change always gets to the end.
        var now = start, steps = 0
        while !pause.isOver(at: now), steps < 100 { now = pause.nextChange(after: now); steps += 1 }
        #expect(steps == 15)
    }
}
