// MIT License
// Copyright (c) 2021-2026 LinearMouse
//
// Adapted from linearmouse Modules/GestureKit/Sources/GestureKit/GestureEvent+Zoom.swift
// @ 93d38f1981427fde98ceca105c794dae32c58b7e (see THIRD_PARTY_NOTICES.md).
// Glide changes: returns plain CGEvents instead of a GestureEvent wrapper, and tags them as Glide's.

import CoreGraphics

/// Real pinch-to-zoom gesture events (PRD F6: "zoom (real pinch events)").
public enum ZoomGestureEvents {
    /// One step of a pinch. `magnification` is the change for this step (for example 0.05 = 5% larger).
    public static func zoom(phase: CGSGesturePhase, magnification: Double) -> CGEvent? {
        guard let event = CGEvent(source: nil) else { return nil }
        event.type = gestureEventType
        event.flags = []
        event.setIntegerValueField(.gestureHIDType, value: Int64(IOHIDEventType.zoom.rawValue))
        event.setIntegerValueField(.gesturePhase, value: Int64(phase.rawValue))
        event.setDoubleValueField(.gestureZoomValue, value: magnification)
        event.setIntegerValueField(.eventSourceUserData, value: ScrollGestureEvents.glideEventSourceUserData)
        return event
    }
}
