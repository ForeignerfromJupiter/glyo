import Foundation
import Testing
@testable import DeviceKit

/// Setup starts and stops learn mode each time its window opens and closes. macOS aborts the whole app if a
/// HID manager on a dispatch queue is let go before it has been cancelled (found Dec 24).
@Suite struct LearnMonitorLifecycleTests {
    @Test func startingAndStoppingRepeatedlyIsSafe() async {
        for _ in 0..<5 {
            let monitor = LearnMonitor()
            // IDs no real device has, so nothing is opened or listened to.
            await withCheckedContinuation { done in
                monitor.start(vendorID: 0xFFFE, productID: 0xFFFE, locationID: nil, onReport: { _ in done.resume() }, onInput: { _ in })
            }
            // Starting again replaces the first listener, like going back a step in setup.
            await withCheckedContinuation { done in
                monitor.start(vendorID: 0xFFFE, productID: 0xFFFE, locationID: nil, onReport: { _ in done.resume() }, onInput: { _ in })
            }
            monitor.stop()
            monitor.stop()
        }
        try? await Task.sleep(for: .milliseconds(300))
    }
}
