import CoreGraphics
import Testing
@testable import GestureEmulation

@Suite struct ScrollGestureEventsTests {
    @Test func phasedScrollEventCarriesTrackpadFields() throws {
        let event = try #require(ScrollGestureEvents.scrollWheel(deltaX: 0, deltaY: -12.75, pointX: 0, pointY: -12, scrollPhase: 2, momentumPhase: 0, location: .zero, flags: []))
        #expect(event.type == .scrollWheel)
        #expect(event.getIntegerValueField(.scrollWheelEventIsContinuous) == 1)
        #expect(event.getIntegerValueField(.scrollWheelEventScrollPhase) == 2)
        #expect(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -12)
        #expect(abs(event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) + 12.75) < 0.01)
        #expect(event.getIntegerValueField(.eventSourceUserData) == ScrollGestureEvents.glideEventSourceUserData)
    }

    @Test func gestureEventsAreTaggedAsGlides() throws {
        let gesture = try #require(ScrollGestureEvents.gesture(phase: .began, deltaX: 0, deltaY: 3))
        #expect(gesture.type.rawValue == 29)
        #expect(gesture.getIntegerValueField(.eventSourceUserData) == ScrollGestureEvents.glideEventSourceUserData)
        let series = try #require(ScrollGestureEvents.series(started: true))
        #expect(series.getIntegerValueField(CGEventField(rawValue: 110)!) == 61)
    }
}
