@testable import DeviceKit
import Foundation
import Testing

@Suite struct DeviceLinesTests {
    private func device(_ id: String, _ name: String, _ identification: PointingDevice.Identification = .known(entryID: "x", reason: .productID),
                        connection: ConnectionKind = .bluetooth, battery: Int? = nil, online: Bool = true) -> PointingDevice {
        PointingDevice(id: id, name: name, brand: nil, connection: connection, identification: identification,
                       batteryPercent: battery, isOnline: online, vendorID: 1, productID: 2)
    }
    private func rows(_ devices: [PointingDevice], logitech: [String: LogitechDeviceState] = [:], off: Set<String> = [],
                      canTurnOff: Bool = true, partners: [String: Set<String>] = [:], glyoOn: Bool = true, new: Set<String> = []) -> [DeviceLine] {
        DeviceLines.make(devices, logitech: logitech, off: off, canTurnOff: { !off.contains($0) && canTurnOff },
                        partners: { partners[$0] ?? [$0] }, glyoOn: glyoOn, newlyConnected: new, name: \.name)
    }
    private func battery(_ percent: Int?, _ level: String? = nil, charging: Bool = false) -> LogitechDeviceState {
        var s = LogitechDeviceState()
        s.battery = .init(percent: percent, level: level, charging: charging)
        return s
    }

    @Test func twoMiceAndWhatAClickDoes() {
        let mice = [device("mx", "MX Master 3S"), device("g", "G304", connection: .lightspeed)]
        let both = rows(mice, logitech: ["mx": battery(50), "g": battery(75)])
        #expect(both.map(\.click) == [.turnOff, .turnOff])
        #expect(both.map(\.detail) == ["Bluetooth", "Lightspeed receiver"])
        #expect(both.map { $0.battery?.text } == ["50%", "75%"])
        let one = rows(mice, off: ["g"], canTurnOff: false)
        #expect(one.map(\.click) == [.none, .turnOn])
        #expect(one.map(\.look) == [.on, .off])
        // While Glyo is paused, a click does nothing: Pause is for all of it.
        #expect(rows(mice, off: ["g"], glyoOn: false).allSatisfy { $0.click == .none && $0.look == .off })
    }

    @Test func externalTrackpadIsListedAndTheBuiltInOneIsNot() {
        let list = [device("built", "Built-in trackpad", .appleUntouched, connection: .builtIn),
                    device("pad", "Magic Trackpad", .appleUntouched, battery: 75), device("mx", "MX Master 3S")]
        let r = rows(list, glyoOn: true)
        #expect(r.map(\.id) == ["mx", "pad"])
        #expect(r[1].look == .untouched && r[1].kind == .trackpad && r[1].click == .none)
        #expect(r[1].detail == "Glyo leaves it alone" && r[1].battery?.text == "75%")
        #expect(rows(list, new: ["pad"])[1].detail == "Connected, no setup needed")
        #expect(rows(list, glyoOn: false)[1].look == .untouched)
    }

    @Test func whatNeedsYouComesFirst() {
        let list = [device("a", "A", online: false), device("b", "B"), device("new", "USB Mouse", .needsSetup), device("low", "Low")]
        let r = rows(list, logitech: ["low": battery(12), "a": battery(5)])
        #expect(r.map(\.id) == ["low", "new", "b", "a"])
        #expect(r[0].detail == "Battery low" && r[0].isLow)
        #expect(r[1].click == .setUp)
        // Asleep: its last battery reading isn't shown and doesn't warn.
        #expect(r[3].look == .asleep && r[3].battery == nil && !r[3].isLow)
    }

    @Test func lowBattery() {
        #expect(DeviceLine.Battery(percent: 15)?.isLow == true)
        #expect(DeviceLine.Battery(percent: 16)?.isLow == false)
        #expect(DeviceLine.Battery(percent: 5, charging: true)?.isLow == false)
        #expect(DeviceLine.Battery(percent: nil, word: "Critical")?.isLow == true)
        #expect(DeviceLine.Battery(percent: nil, word: "Good")?.isLow == false)
        // A number counts more than a word.
        #expect(DeviceLine.Battery(percent: 40, word: "Low")?.isLow == false)
        #expect(DeviceLine.Battery(percent: nil) == nil)
    }

    /// Turned off, and it works because it's alone: the line says why.
    @Test func onForNow() {
        let mice = [device("mx", "MX Master 3S")]
        func detail(glyoOn: Bool = true, charge: Int = 50) -> String? {
            DeviceLines.make(mice, logitech: ["mx": battery(charge)], off: [], onForNow: ["mx"], canTurnOff: { _ in false }, partners: { [$0] }, glyoOn: glyoOn, name: \.name).first?.detail
        }
        #expect(detail() == "On for now, because no other mouse is on")
        #expect(detail(glyoOn: false) != DeviceLines.onForNowText)
        #expect(detail(charge: 5) == "Battery low")
    }

    @Test func sharedReceiverNamesTheOther() {
        let list = [device("a", "G304"), device("b", "G305"), device("mx", "MX")]
        let r = rows(list, partners: ["a": ["a", "b"], "b": ["a", "b"]])
        #expect(r.map(\.together) == [["G305"], ["G304"], []])
    }

    @Test func emptyReceiverIsNotAMouse() {
        var empty = device("r", "Lightspeed receiver (no mouse paired)", .needsSetup, connection: .lightspeed)
        empty.isEmptyReceiver = true
        #expect(rows([empty]).isEmpty)
    }

    @Test func threeFitAndMoreGoToTheSide() {
        let r = rows((0..<5).map { device("\($0)", "M\($0)") })
        #expect(DeviceLines.split(Array(r.prefix(3))).more.isEmpty)
        let five = DeviceLines.split(r)
        #expect(five.shown.count == 2 && five.more.count == 3)
    }
}
