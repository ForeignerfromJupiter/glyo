import DeviceDatabase
import DeviceKit

/// When the window opens without being asked: for a permission that's missing, and for a mouse Glyo hasn't met.
///
/// Each of them gets one go. The permission once per launch, a mouse once and for all, whatever port it's in later. It waits
/// for a break in the typing, and someone who typed a moment ago keeps the keyboard.
public struct OpensByItself: Sendable {
    public enum Reason: Equatable, Sendable { case permission, newMouse(String) }
    public enum Answer: Equatable, Sendable {
        case no
        /// Ask again in a second.
        case wait
        case open(Reason, takesKeyboard: Bool)
    }
    /// What the window is doing: `free` is open on the whole mouse, with nothing started.
    public enum Window: Sendable { case closed, free, inUse }

    /// A mouse that could be set up now.
    public struct Mouse: Equatable, Sendable {
        public let id: String
        /// The same for every mouse of its kind, in every port.
        public let model: String
        public init(id: String, model: String) { (self.id, self.model) = (id, model) }

        /// Connected, and its buttons can be learned. Not a receiver without a mouse, or one Glyo can't ask right now.
        public init?(_ device: PointingDevice) {
            guard device.identification == .needsSetup, device.isOnline, !device.isUntouched, device.receiverSlot == nil,
                  !device.isEmptyReceiver, !device.isUnreadableReceiver else { return nil }
            self.init(id: device.id, model: [device.transport ?? "?", DeviceEntry.hex16(device.vendorID), DeviceEntry.hex16(device.productID)].joined(separator: "-"))
        }
    }

    public struct Now: Sendable {
        /// Seconds, on any clock that only goes forward.
        var time: Double
        var isAllowed: Bool
        /// Not paused, not in safe mode, not stepped aside.
        var isWorking: Bool
        var newMice: [Mouse]
        /// Seconds since the last key, in any app.
        var sinceKey: Double
        /// Glyo is in front already, or somebody has just opened it by hand.
        var isInFront: Bool
        var window: Window

        public init(time: Double, isAllowed: Bool, isWorking: Bool, newMice: [Mouse], sinceKey: Double, isInFront: Bool, window: Window) {
            (self.time, self.isAllowed, self.isWorking, self.newMice) = (time, isAllowed, isWorking, newMice)
            (self.sinceKey, self.isInFront, self.window) = (sinceKey, isInFront, window)
        }
    }

    /// The mice it opened for, in every launch so far. Whoever owns this saves it.
    public private(set) var met: Set<String>
    private var saidPermission = false
    /// Not again in this launch.
    private var passed: Set<String> = []
    /// When each new mouse was first seen. Logitech mice look new until they've said their name.
    private var since: [String: Double] = [:]

    static let pause = 5.0, calm = 30.0, moment = 1.5

    public init(met: Set<String> = []) { self.met = met }

    /// Its setup was on the screen, whoever opened it.
    public mutating func shown(_ mouse: Mouse) { met.insert(mouse.model) }

    public mutating func next(_ now: Now) -> Answer {
        let new = now.newMice.filter { !met.contains($0.model) && !passed.contains($0.model) }
        since = since.filter { seen in now.isWorking && new.contains { $0.model == seen.key } }
        guard now.isAllowed else {
            guard !saidPermission else { return .no }
            // The open window says it already.
            if now.window != .closed { saidPermission = true; return .no }
            guard mayOpen(now) else { return .wait }
            saidPermission = true
            return .open(.permission, takesKeyboard: takesKeyboard(now))
        }
        guard now.isWorking, let mouse = new.first else { return .no }
        for mouse in new where since[mouse.model] == nil { since[mouse.model] = now.time }
        guard now.time - since[mouse.model]! >= Self.moment else { return .wait }
        if now.window == .inUse {
            passed.formUnion(new.map(\.model))
            return .no
        }
        guard mayOpen(now) else { return .wait }
        met.insert(mouse.model)
        return .open(.newMouse(mouse.id), takesKeyboard: takesKeyboard(now))
    }

    private func mayOpen(_ now: Now) -> Bool { now.isInFront || now.sinceKey >= Self.pause }
    private func takesKeyboard(_ now: Now) -> Bool { now.isInFront || now.sinceKey >= Self.calm }
}
