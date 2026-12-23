import Foundation
import IOKit.hid

/// Learn mode's raw input (PRD setup flow): listens to every HID interface of one mouse, including a
/// keyboard interface if it has one, so keystrokes the mouse sends are attributed to the mouse and never to
/// the keyboard. Runs on its own queue and only while the setup window is open. Nothing is stored except
/// what the wizard saves (which button sends what). Never on the RT thread.
public final class LearnMonitor: @unchecked Sendable {
    public struct Report: Sendable {
        /// Number of HID buttons the mouse declares (for the template guess).
        public var buttonCount: Int
        /// The mouse also has a keyboard interface (typical for gaming mice with key buttons).
        public var hasKeyboardInterface: Bool
    }

    private let queue = DispatchQueue(label: "io.github.foreignerfromjupiter.Glyo.learn", qos: .userInitiated)
    private var manager: IOHIDManager?
    private var onInput: (@Sendable (LearnedInput) -> Void)?
    private var lastWheel: [LearnedInput: UInt64] = [:]

    public init() {}

    /// Starts listening to the device with these IDs. `locationID` narrows it to one physical device
    /// when two identical mice are connected.
    public func start(vendorID: UInt16, productID: UInt16, locationID: UInt32?,
                      onReport: @escaping @Sendable (Report) -> Void,
                      onInput: @escaping @Sendable (LearnedInput) -> Void) {
        queue.async { [self] in
            stopOnQueue()
            self.onInput = onInput
            var matching: [String: Any] = [kIOHIDVendorIDKey: Int(vendorID), kIOHIDProductIDKey: Int(productID)]
            if let locationID { matching[kIOHIDLocationIDKey] = Int(locationID) }
            let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
            IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
            IOHIDManagerRegisterInputValueCallback(manager, LearnMonitorCallbacks.value, Unmanaged.passUnretained(self).toOpaque())
            IOHIDManagerSetDispatchQueue(manager, queue)
            // macOS aborts the app if a manager on a dispatch queue is let go before it has finished cancelling.
            // This reference keeps it (and self, which its callback points to) alive until then.
            nonisolated(unsafe) let held = Unmanaged.passRetained(manager)
            IOHIDManagerSetCancelHandler(manager) { [self] in queue.async { held.release() } }
            IOHIDManagerActivate(manager)
            self.manager = manager

            var buttons = 0
            var keyboard = false
            if let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
                for device in devices {
                    let page = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? 0
                    let usage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? Int) ?? 0
                    if page == kHIDPage_GenericDesktop, usage == kHIDUsage_GD_Keyboard || usage == kHIDUsage_GD_Keypad { keyboard = true }
                    let filter = [kIOHIDElementUsagePageKey: kHIDPage_Button] as CFDictionary
                    if let elements = IOHIDDeviceCopyMatchingElements(device, filter, IOOptionBits(kIOHIDOptionsTypeNone)) as? [IOHIDElement] {
                        buttons = max(buttons, Set(elements.map { IOHIDElementGetUsage($0) }).count)
                    }
                }
            }
            onReport(Report(buttonCount: buttons, hasKeyboardInterface: keyboard))
        }
    }

    public func stop() {
        queue.async { [self] in stopOnQueue() }
    }

    private func stopOnQueue() {
        if let manager {
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            IOHIDManagerCancel(manager)
        }
        manager = nil
        onInput = nil
    }

    fileprivate func handle(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let page = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        let integer = IOHIDValueGetIntegerValue(value)
        guard let input = Self.interpret(page: page, usage: usage, value: integer) else { return }
        // Scrolls come as many small reports: report each direction once per short burst.
        if !input.isButtonLike {
            let now = DispatchTime.now().uptimeNanoseconds
            if let last = lastWheel[input], now - last < 400_000_000 { lastWheel[input] = now; return }
            lastWheel[input] = now
        }
        onInput?(input)
    }

    /// What one HID value means for learn mode, or nil for things it ignores (movement, releases, modifiers).
    public static func interpret(page: UInt32, usage: UInt32, value: Int) -> LearnedInput? {
        switch page {
        case UInt32(kHIDPage_Button):
            guard value != 0, usage >= 1, usage <= 32 else { return nil }
            return .button(Int(usage) - 1)
        case UInt32(kHIDPage_KeyboardOrKeypad):
            // 0-3 are error codes, 0xE0-0xE7 are modifier keys (sent along with the real key).
            guard value != 0, usage >= 4, usage < 0xE0 else { return nil }
            return .key(usage: UInt16(usage), keyCode: KeyNames.keyCode(forUsage: UInt16(usage)))
        case UInt32(kHIDPage_GenericDesktop):
            guard value != 0 else { return nil }
            if usage == UInt32(kHIDUsage_GD_Wheel) { return .wheelVertical }
            return nil
        case UInt32(kHIDPage_Consumer):
            guard value != 0 else { return nil }
            if usage == 0x238 { return .wheelHorizontal }   // AC Pan: tilt wheels and thumb wheels
            return .media(usage: UInt16(truncatingIfNeeded: usage))
        default:
            // Vendor pages. Logitech's HID++ channel (0xFF00) is Glyo's own business, not a button.
            guard page >= 0xFF00, page != 0xFF00, page != 0xFF43, value != 0 else { return nil }
            return .vendor(page: page, usage: usage)
        }
    }
}

/// Outside any actor on purpose (see TapSession.callback).
enum LearnMonitorCallbacks {
    static let value: IOHIDValueCallback = { context, _, _, value in
        guard let context else { return }
        Unmanaged<LearnMonitor>.fromOpaque(context).takeUnretainedValue().handle(value)
    }
}
