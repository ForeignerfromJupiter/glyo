import DeviceDatabase
import DeviceKit
import Foundation
import GlyoModel
import HIDPP

/// What a mouse sends, as lines on "Check this mouse". The newest is first.
public struct CheckFeed: Equatable, Sendable {
    public struct Line: Equatable, Identifiable, Sendable {
        public let id: Int
        public var text: String
        /// Under it, for a button you taught Glyo: what the mouse really sends.
        public var detail: String?
        /// The button that was pressed, to light its part.
        public var button: Int?
        public var at: Date
        var turn: Turn?
        var steps = 0

        /// Both lines, read out and in what's copied.
        public var whole: String { [text, detail].compactMap { $0 }.joined(separator: ". ") }
    }

    public enum Turn: Equatable, Sendable { case up, down, left, right }

    public static let most = 6
    public private(set) var lines: [Line] = []
    private var nextID = 0

    /// The newest ones that fit the page. A second line takes room, so there are fewer then.
    public var shown: [Line] {
        var room = Double(Self.most)
        return Array(lines.prefix { line in
            room -= line.detail == nil ? 1 : 1.5
            return room >= 0
        })
    }

    public init() {}

    public mutating func press(_ button: Int, named own: String? = nil, does job: String?, sends: String? = nil, at now: Date) {
        let name = ButtonWords.capital(own ?? ButtonJobs.buttonName(button))
        add(Line(id: nextID, text: "\(name) pressed" + (job.map { ": \($0)" } ?? ""), detail: sends, button: button, at: now))
    }

    public mutating func turn(_ way: Turn, steps: Int, at now: Date) {
        if var last = lines.first, last.turn == way, now.timeIntervalSince(last.at) < 1.2 {
            last.steps += steps
            last.at = now
            last.text = Self.text(way, last.steps)
            lines[0] = last
        } else {
            add(Line(id: nextID, text: Self.text(way, steps), at: now, turn: way, steps: steps))
        }
    }

    /// Something else the mouse did, like switching its wheel.
    public mutating func say(_ text: String, at now: Date) { add(Line(id: nextID, text: text, at: now)) }

    private mutating func add(_ line: Line) {
        nextID += 1
        lines.insert(line, at: 0)
        if lines.count > Self.most { lines.removeLast() }
    }

    private static func text(_ way: Turn, _ steps: Int) -> String {
        switch way {
        case .up, .down: "Wheel turned \(way == .up ? "up" : "down"), \(steps) step\(steps == 1 ? "" : "s")"
        case .left, .right: "Thumb wheel turned \(way == .left ? "left" : "right")"
        }
    }

    public static func age(of then: Date, at now: Date) -> String {
        let s = Int(now.timeIntervalSince(then))
        if s < 1 { return "Now" }
        if s < 60 { return "\(s) second\(s == 1 ? "" : "s") ago" }
        return "\(s / 60) minute\(s < 120 ? "" : "s") ago"
    }
}

/// How Glyo knows a mouse, what it does with it, and the numbers behind it.
public enum MouseKnowledge {
    /// - Parameter outage: why Glyo does nothing right now: "Glyo is paused". Nil: it works.
    public static func sentences(_ mouse: PointingDevice, state: LogitechDeviceState?, isSmooth: Bool, buttonsWithJobs jobs: Int, outage: String?) -> [String] {
        var out: [String] = []
        switch mouse.identification {
        case .known: out.append(isTaught(mouse) ? "You taught Glyo this mouse yourself." : "Glyo knows this mouse from its own list.")
        case .hidppOnly: out.append("The mouse told Glyo its name. It isn’t in Glyo’s list yet.")
        case .identifying: out.append("Glyo is still asking this mouse what it is.")
        case .needsSetup: out.append("Glyo hasn’t met this mouse before. Set up its buttons and it will.")
        case .appleUntouched: out.append("It’s made by Apple, so Glyo leaves it alone.")
        }
        var taken = state?.divertedControls.map(name) ?? []
        if state?.thumbWheelDiverted == true { taken.append("the thumb wheel") }
        if !taken.isEmpty { out.append("It looks after \(list(taken)).") }
        if let problem = state?.problem { out.append(problem) }
        if outage == nil {
            let does = [isSmooth ? "makes the scrolling smooth" : nil, jobs == 0 ? nil : "does the jobs of \(jobs) button\(jobs == 1 ? "" : "s")"].compactMap { $0 }
            if !does.isEmpty { out.append("It \(does.joined(separator: " and ")).") }
        }
        let how = switch mouse.connection {
        case .bluetooth: "by Bluetooth"
        case .usb: "by cable"
        default: "by its receiver"
        }
        out.append(!mouse.isOnline ? "It is off or asleep." : "It is connected \(how), \(outage.map { "but \($0)" } ?? "and Glyo is working").")
        return out
    }

    /// Set up by pressing its buttons, so its file is on this Mac only.
    public static func isTaught(_ mouse: PointingDevice) -> Bool { mouse.entry?.source.hasPrefix("Learned with Glyo setup") == true }

    /// What a button you taught Glyo really sends. Nil: it wasn't learned by pressing it, or Glyo knows this mouse from its list.
    public static func sends(_ button: Int, _ mouse: PointingDevice) -> String? {
        // Left, right and the wheel's press are the same on every mouse, so setup never asks for them.
        guard button > 2, isTaught(mouse), let control = mouse.entry?.controls?.first(where: { $0.cgButton == button }),
              control.hidppControlId == nil else { return nil }
        guard let code = control.keyCode else { return "The mouse sends button \(button + 1)" }
        let key = KeyNames.name(keyCode: code)
        return "The mouse sends \(key.hasPrefix("key ") ? key : "the key \(key)")"
    }

    private static func name(_ control: LogitechDeviceState.Control) -> String {
        switch control.cid {
        case 0xC3: "the thumb button"
        case 0xC4: "the button behind the wheel"
        default: "the " + control.name.prefix(1).lowercased() + control.name.dropFirst()
        }
    }

    private static func list(_ names: [String]) -> String {
        names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names.last!
    }

    public struct Number: Equatable, Sendable {
        public let name: String, value: String
    }

    public static func numbers(_ mouse: PointingDevice) -> [Number] {
        func hex(_ v: UInt16) -> String { String(format: "0x%04X", v) }
        let how = switch mouse.identification {
        case .known(_, .productID): "By its model number"
        case .known(_, .wirelessPID): "By the number its receiver reported"
        case .known(_, .hidppName): "The mouse told Glyo its name"
        case .hidppOnly: "The mouse told Glyo its name, it isn’t in the list"
        case .identifying: "Still asking the mouse"
        case .needsSetup: "Not known yet"
        case .appleUntouched: "Made by Apple, left alone"
        }
        var out = [Number(name: "How Glyo knows it", value: how), Number(name: "Connection", value: mouse.connection.rawValue + (mouse.transport.map { " (\($0))" } ?? ""))]
        func add(_ name: String, _ value: String?) { if let value { out.append(Number(name: name, value: value)) } }
        add("Place on its receiver", mouse.receiverSlot.map(String.init))
        add("Maker and model number", "\(hex(mouse.vendorID)) / \(hex(mouse.productID))")
        add("Wireless model number", mouse.wirelessPID.map(hex))
        add("Name the mouse gives", mouse.hidpp?.name)
        add("HID++ version", mouse.hidpp?.protocolVersion)
        if let hidpp = mouse.hidpp {
            let known: [HIDPPFeature] = [.reprogControlsV4, .smartShift, .smartShiftEnhanced, .hiResWheel, .thumbWheel, .adjustableDPI,
                                         .reportRate, .unifiedBattery, .batteryStatus, .friendlyName, .changeHost, .onboardProfiles]
            let names = known.filter { hidpp.has($0) }.map(\.displayName)
            add("Features", (names + ["\(hidpp.features.count) in all"]).joined(separator: ", "))
        }
        add("Parts", mouse.entry?.controls.flatMap { $0.isEmpty ? nil : $0.map(\.id).joined(separator: ", ") })
        return out
    }
}

/// "Put the mouse back to how it was": its wheel and its sensor, before Glyo changed them for the first time.
public struct PutBack: Equatable, Sendable {
    /// Nil: there's nothing to put back, and `reason` says why.
    public var change: SettingChange?
    public var reason: String?

    public static func make(_ s: GlyoSettings, deviceID: String, name: String, state: LogitechDeviceState?, isOnline: Bool, mayWrite: Bool) -> PutBack {
        func no(_ why: String) -> PutBack { PutBack(change: nil, reason: why) }
        if !isOnline { return no("Turn the mouse on first") }
        guard let state else { return no("Glyo never changes anything inside this mouse") }
        let own = s.devices[deviceID]?.logitech
        guard state.hasBackup || own?.isEmpty == false else { return no("Glyo hasn’t changed its wheel or sensor") }
        guard mayWrite else { return no("Not while Glyo leaves the mouse alone") }
        var change = SettingChange(text: "The \(name) is back to how it was", before: .logitech(deviceID, own), after: .logitech(deviceID, nil))
        // A wheel that was switched by its own button has no setting, so Undo needs how it is right now.
        change.wheelBefore = state.wheel
        change.sensorBefore = state.sensor
        return PutBack(change: change, reason: nil)
    }
}

/// "Press each button once": the steps for a mouse Glyo hasn't met.
public enum SetupWords {
    public enum State: Equatable, Sendable { case done, skipped, now, later }

    public struct Row: Equatable, Identifiable, Sendable {
        public let id: String
        public let title: String, note: String
        public let state: State
    }

    public static func rows(_ flow: SetupFlow) -> [Row] {
        var rows = [Row(id: "known", title: "Left, right and wheel", note: "Known", state: .done)]
        let now = flow.current?.id, waiting = flow.prompts.filter { flow.outcome($0.id) == nil && $0.id != now }.map(\.id)
        for control in flow.prompts {
            let title = title(control)
            switch flow.outcome(control.id) {
            case .confirmed?: rows.append(Row(id: control.id, title: title, note: "Got it", state: .done))
            case .handledElsewhere?: rows.append(Row(id: control.id, title: title, note: "Known", state: .done))
            case .skipped?: rows.append(Row(id: control.id, title: title, note: "Skipped", state: .skipped))
            case nil where control.id == now: rows.append(Row(id: control.id, title: title, note: control.kind == .wheel ? "Do it now" : "Press it now", state: .now))
            case nil:
                let note = control.id == waiting.last ? "Last" : control.id == waiting.first ? "Next" : ""
                rows.append(Row(id: control.id, title: title, note: note, state: .later))
            }
        }
        for i in flow.extras.indices { rows.append(Row(id: "extra\(i + 1)", title: "Extra button \(i + 1)", note: "Got it", state: .done)) }
        return rows
    }

    /// The way a hand goes over the mouse: the buttons from front to back, then the wheels.
    public static func inOrder(_ shape: DeviceEntry) -> DeviceEntry {
        func place(_ c: DeviceEntry.Control) -> Int { c.kind == .wheel ? (c.axis == .vertical ? 3 : 2) : c.id == "forward" ? 0 : 1 }
        var out = shape
        // Sorting keeps what's equal in its order only when the place in the file counts too.
        out.controls = shape.controls?.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
        return out
    }

    static func title(_ control: DeviceEntry.Control) -> String {
        switch (control.kind, control.axis) {
        case (.wheel, .horizontal?): return "Turn the thumb wheel, or tilt the wheel"
        case (.wheel, _): return "Scroll up, then down"
        default: break
        }
        switch control.id {
        case "forward": return "Forward"
        case "back": return "Back"
        case "gesture": return "Thumb button"
        case "smartshift": return "Button behind the wheel"
        default:
            if let label = control.label { return label }
            return control.id.hasPrefix("side") ? "Side button \(control.id.dropFirst(4))" : control.id.prefix(1).uppercased() + control.id.dropFirst()
        }
    }

    public static func part(for control: String, in parts: [MousePart]) -> MousePart.Kind? {
        // The drawing calls the wheel by its button.
        control == "wheel" ? parts.first { $0.kind == .wheel }?.kind : parts.first { $0.spots.contains(control) || $0.buttons.contains { $0.spot == control } }?.kind
    }
}
