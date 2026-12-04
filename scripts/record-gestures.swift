#!/usr/bin/env swift
// Records the private gesture events macOS sends for a real trackpad swipe (Spaces, Mission Control),
// so Glyo's "Spaces swipe that follows the hand" can be built from measured values (docs/spaces-swipe-notes.md).
//
// Usage: swift scripts/record-gestures.swift [seconds] > gestures.jsonl
// Listen-only: it never changes or blocks an event. The app running it (Terminal) needs Input Monitoring.
// Field numbers come from WebKit's CoreGraphicsTestSPI.h (BSD-2, Apple).

import CoreGraphics
import Foundation

let seconds = CommandLine.arguments.dropFirst().first.flatMap(Double.init) ?? 15
let start = CFAbsoluteTimeGetCurrent()

/// Integer and double fields worth seeing on gesture (29) and DockControl (30) events.
let intFields: [(String, UInt32)] = [
    ("cgsType", 55), ("hidType", 110), ("swipeMotion", 123), ("phase", 132), ("gestureMask", 133),
    ("swipeMask", 134), ("scrollFlagBits", 135), ("swipeFlagBits", 136), ("flavor", 138),
]
let doubleFields: [(String, UInt32)] = [
    ("swipeValue", 115), ("scrollX", 118), ("scrollY", 119), ("swipeProgress", 124), ("swipePositionX", 125),
    ("swipePositionY", 126), ("swipeVelocityX", 129), ("swipeVelocityY", 130), ("zoomDeltaX", 139),
    ("zoomDeltaY", 140), ("progress", 142), ("field169", 169),
]

let callback: CGEventTapCallBack = { _, type, event, _ in
    guard type.rawValue == 29 || type.rawValue == 30 else { return Unmanaged.passUnretained(event) }
    var row: [String: Any] = ["t": CFAbsoluteTimeGetCurrent() - start, "type": type.rawValue]
    for (name, raw) in intFields {
        guard let field = CGEventField(rawValue: raw) else { continue }
        let value = event.getIntegerValueField(field)
        if value != 0 { row[name] = value }
    }
    for (name, raw) in doubleFields {
        guard let field = CGEventField(rawValue: raw) else { continue }
        let value = event.getDoubleValueField(field)
        if value != 0 { row[name] = value }
    }
    // The whole serialized event for DockControl events: on macOS 27 the raw IOHID payload the Dock
    // checks travels in here (field 4205), and no getter reads it.
    if type.rawValue == 30, let raw = event.data { row["raw"] = (raw as Data).base64EncodedString() }
    if let data = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]),
       let line = String(data: data, encoding: .utf8) { print(line) }
    return Unmanaged.passUnretained(event)
}

let mask: CGEventMask = (1 << 29) | (1 << 30)
guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                  eventsOfInterest: mask, callback: callback, userInfo: nil) else {
    FileHandle.standardError.write(Data("Couldn't listen. Give Terminal Input Monitoring in System Settings → Privacy & Security, then run this again.\n".utf8))
    exit(1)
}
let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
CGEvent.tapEnable(tap: tap, enable: true)
FileHandle.standardError.write(Data("Recording for \(Int(seconds)) s. Swipe between Spaces with three fingers, slowly: a full slow swipe, then half-way and back before you lift.\n".utf8))
CFRunLoopRunInMode(.defaultMode, seconds, false)
FileHandle.standardError.write(Data("Done.\n".utf8))
