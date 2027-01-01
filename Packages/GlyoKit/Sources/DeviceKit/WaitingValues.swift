import GlyoModel

/// Undo for a mouse that couldn't take its old values right then: it was away, asleep, or another mouse app had it.
/// They wait until the mouse really took them, or until it's set to something else.
struct WaitingValues {
    private(set) var wheels: [String: LogitechDeviceState.Wheel] = [:]
    private(set) var sensors: [String: LogitechDeviceState.Sensor] = [:]

    mutating func put(wheel: LogitechDeviceState.Wheel? = nil, sensor: LogitechDeviceState.Sensor? = nil, for id: String) {
        if let wheel { wheels[id] = wheel }
        if let sensor { sensors[id] = sensor }
    }

    /// Set again since: that wins over old values. A mouse that only came or went wasn't set to anything.
    mutating func settingsChanged(from old: LogitechDesired?, to new: LogitechDesired?, for id: String) {
        guard let a = old?.settings, let b = new?.settings else { return }
        if a.wheelMode != b.wheelMode || a.smartShiftThreshold != b.smartShiftThreshold || a.smartShiftTorque != b.smartShiftTorque { wheels[id] = nil }
        if a.dpi != b.dpi || a.reportRateMs != b.reportRateMs { sensors[id] = nil }
    }

    mutating func give(to session: LogitechSession) {
        if let old = wheels[session.id], session.writeWheel(old) { wheels[session.id] = nil }
        if let old = sensors[session.id], session.writeSensor(old) { sensors[session.id] = nil }
    }
}
