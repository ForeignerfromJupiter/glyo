// MIT License
// Copyright (c) 2021-2026 LinearMouse
//
// Adapted from linearmouse Modules/GestureKit/Sources/GestureKit/GestureEvent+Scroll.swift
// @ 93d38f1981427fde98ceca105c794dae32c58b7e (see THIRD_PARTY_NOTICES.md).
// Glide changes: returns plain CGEvents instead of a GestureEvent wrapper class (one less
// allocation per frame), and adds Glide's own phased scroll-wheel event builder below.

import CoreGraphics

/// Builds the events a trackpad produces, so apps treat Glide's output as a real trackpad gesture:
/// phased pixel scrolling plus the companion "gesture" events (rubber-banding, momentum, natural panning).
public enum ScrollGestureEvents {
    /// Marks every event Glide posts, so its own event tap can ignore them.
    public static let glideEventSourceUserData: Int64 = 0x474C_4944_4500   // "GLIDE"

    /// A gesture event carrying a scroll phase (mayBegin, began, changed, ended, cancelled).
    public static func gesture(phase: CGSGesturePhase, deltaX: Double, deltaY: Double, flags: CGEventFlags = []) -> CGEvent? {
        guard let event = CGEvent(source: nil) else { return nil }
        event.type = gestureEventType
        event.flags = flags
        event.setIntegerValueField(.gestureHIDType, value: Int64(IOHIDEventType.scroll.rawValue))
        event.setIntegerValueField(.gesturePhase, value: Int64(phase.rawValue))
        event.setIntegerValueField(.scrollGestureFlagBits, value: 1)
        event.setDoubleValueField(.gestureScrollX, value: deltaX)
        event.setDoubleValueField(.gestureScrollY, value: deltaY)
        event.setIntegerValueField(.eventSourceUserData, value: glideEventSourceUserData)
        return event
    }

    /// Start or end of a gesture series (sent around a touch-phase scroll).
    public static func series(started: Bool, flags: CGEventFlags = []) -> CGEvent? {
        guard let event = CGEvent(source: nil) else { return nil }
        event.type = gestureEventType
        event.flags = flags
        event.setIntegerValueField(.gestureHIDType, value: Int64((started ? IOHIDEventType.gestureStarted : .gestureEnded).rawValue))
        event.setIntegerValueField(.gestureStartEndSeriesType, value: Int64(IOHIDEventType.scroll.rawValue))
        event.setIntegerValueField(.eventSourceUserData, value: glideEventSourceUserData)
        return event
    }

    /// Glide's own builder: a continuous (pixel) scroll-wheel event with trackpad phases.
    ///
    /// - Parameters:
    ///   - deltaX, deltaY: precise movement in points (sent as fixed-point deltas).
    ///   - pointX, pointY: whole-pixel movement for apps that read integer deltas. The caller carries the
    ///     fractions over between frames, so the totals match.
    ///   - scrollPhase: CGScrollPhase raw value (0 none, 1 began, 2 changed, 4 ended, 8 cancelled).
    ///   - momentumPhase: raw momentum value (0 none, 1 begin, 2 continue, 3 end).
    public static func scrollWheel(
        deltaX: Double, deltaY: Double, pointX: Int32, pointY: Int32,
        scrollPhase: Int64, momentumPhase: Int64, location: CGPoint, flags: CGEventFlags
    ) -> CGEvent? {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: pointY, wheel2: pointX, wheel3: 0) else {
            return nil
        }
        event.location = location
        event.flags = flags
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: scrollPhase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentumPhase)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: deltaY)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: deltaX)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(pointY))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(pointX))
        event.setIntegerValueField(.eventSourceUserData, value: glideEventSourceUserData)
        return event
    }
}
