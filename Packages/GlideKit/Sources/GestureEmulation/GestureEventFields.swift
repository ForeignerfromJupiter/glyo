// MIT License
// Copyright (c) 2021-2026 LinearMouse
//
// Adapted from linearmouse Modules/GestureKit/Sources/GestureKit/CGEventField+Extensions.swift
// @ 93d38f1981427fde98ceca105c794dae32c58b7e (see THIRD_PARTY_NOTICES.md).
// Glide changes: made the fields public to this package, and added the Sendable conformances
// Glide needs.

import CoreGraphics

/// Undocumented CGEvent fields used by trackpad gesture events.
/// Glide keeps every private-API detail inside GestureEmulation (PRD risk table).
///
/// - SeeAlso:
/// https://github.com/WebKit/WebKit/blob/ab59722dc517c798f7d88bfe4dcb7b33b8473e7e/Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h#L39
extension CGEventField {
    static let gestureHIDType = Self(rawValue: 110)!
    static let gestureZoomValue = Self(rawValue: 113)!
    static let gestureSwipeValue = Self(rawValue: 115)!
    static let gestureStartEndSeriesType = Self(rawValue: 117)!
    static let gestureScrollX = Self(rawValue: 118)!
    static let gestureScrollY = Self(rawValue: 119)!
    static let gesturePhase = Self(rawValue: 132)!
    static let scrollGestureFlagBits = Self(rawValue: 135)!
}

/// - SeeAlso:
/// https://github.com/WebKit/WebKit/blob/ab59722dc517c798f7d88bfe4dcb7b33b8473e7e/Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h#L87
public enum CGSGesturePhase: UInt8, Sendable {
    case none = 0
    case began = 1
    case changed = 2
    case ended = 4
    case cancelled = 8
    case mayBegin = 128
}

/// - SeeAlso:
/// https://github.com/WebKit/WebKit/blob/52d85940c6acce0f6b25fe1f8155c25283058e27/Source/WebCore/PAL/pal/spi/mac/IOKitSPIMac.h#L74
enum IOHIDEventType: UInt32 {
    case none
    case vendorDefined
    case keyboard = 3
    case rotation = 5
    case scroll = 6
    case zoom = 8
    case digitizer = 11
    case navigationSwipe = 16
    case zoomToggle = 22
    case force = 32
    case gestureStarted = 61
    case gestureEnded = 62
}

/// - SeeAlso:
/// https://opensource.apple.com/source/IOHIDFamily/IOHIDFamily-368.13/IOHIDFamily/IOHIDEventTypes.h.auto.html
public enum IOHIDSwipeMask: UInt32, Sendable {
    case swipeUp = 0x01
    case swipeDown = 0x02
    case swipeLeft = 0x04
    case swipeRight = 0x08
    case scaleExpand = 0x10
    case scaleContract = 0x20
    case rotateCW = 0x40
    case rotateCCW = 0x80
}

/// NSEventTypeGesture (29): the event type trackpad gestures arrive as.
let gestureEventType = CGEventType(rawValue: 29)!
