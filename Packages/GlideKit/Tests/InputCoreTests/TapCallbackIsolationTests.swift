import CoreGraphics
import Foundation
import Testing
@testable import InputCore

/// Regression test for the Nov 9, 2026 crash: the tap callback trapped with a main-actor isolation
/// check the first time macOS called it on the RT thread. Here we call the real callback the way
/// macOS does, on a plain background thread.
@Suite struct TapCallbackIsolationTests {
    @Test func callbackRunsOffTheMainThread() async {
        let shared = RTShared()
        let session = TapSession(shared: shared)
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)!
        let refcon = Unmanaged.passUnretained(session).toOpaque()
        nonisolated(unsafe) let unsafeEvent = event
        nonisolated(unsafe) let unsafeRefcon = refcon

        let passedThrough: Bool = await withCheckedContinuation { continuation in
            let thread = Thread {
                #expect(!Thread.isMainThread)
                let proxy = OpaquePointer(bitPattern: 1)!
                let out = TapSession.callback(proxy, .scrollWheel, unsafeEvent, unsafeRefcon)
                continuation.resume(returning: out?.takeUnretainedValue() === unsafeEvent)
            }
            thread.start()
        }
        #expect(passedThrough)
        #expect(shared.eventsSeen.load() == 1)
        withExtendedLifetime(session) {}
    }
}
