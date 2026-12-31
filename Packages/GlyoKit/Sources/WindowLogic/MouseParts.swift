import DeviceDatabase
import GlyoModel

/// One thing on a mouse the main window can move in on: the wheel, a button, a group of side buttons, or the pointer.
public struct MousePart: Equatable, Sendable, Identifiable {
    /// In the order Next goes through them.
    public enum Kind: String, CaseIterable, Sendable {
        case wheel, behindWheel, thumbWheel, forward, back, thumbButton, rightForward, rightBack, sideButtons, otherButtons, pointer
    }

    /// A real button that belongs to the part.
    public struct Button: Equatable, Sendable {
        /// The control's ID in the device file, and its name in the drawing if it's drawn.
        public var spot: String
        /// The number its presses arrive with. Nil: Glyo never sees it, so it can't be changed.
        public var number: Int?
        public var name: String

        public init(spot: String, number: Int?, name: String) {
            self.spot = spot
            self.number = number
            self.name = name
        }
    }

    public var kind: Kind
    /// Where it is in the drawing. Empty for the pointer of an ordinary mouse, and for buttons that aren't drawn.
    public var spots: [String]
    public var buttons: [Button]

    public var id: Kind { kind }

    public init(kind: Kind, spots: [String], buttons: [Button]) {
        self.kind = kind
        self.spots = spots
        self.buttons = buttons
    }

    /// A button that works inside the mouse, so Glyo can't give it a job.
    public var isLocked: Bool { !buttons.isEmpty && buttons.allSatisfy { $0.number == nil } }

    public var name: String {
        switch kind {
        case .wheel: "Wheel"
        case .behindWheel: "Button behind the wheel"
        case .thumbWheel: "Thumb wheel"
        case .forward: "Forward"
        case .back: "Back"
        case .thumbButton: "Thumb button"
        case .rightForward: "Forward, right side"
        case .rightBack: "Back, right side"
        case .sideButtons: "Side buttons"
        case .otherButtons: "Other buttons"
        case .pointer: "Pointer"
        }
    }
}

public enum MouseParts {
    /// The parts of one mouse, in the order Next goes through them.
    /// - Parameters:
    ///   - drawn: the names of the parts in this mouse's drawing.
    ///   - controls: what its device file says it has. Nil: not set up yet, so the usual buttons.
    ///   - speaksHIDPP: false once the mouse has said that it can't hand its own special buttons to Glyo.
    public static func make(drawn: [String], controls: [DeviceEntry.Control]?, speaksHIDPP: Bool) -> [MousePart] {
        func number(_ id: String) -> Int? {
            guard let controls else { return ["middle": 2, "back": 3, "forward": 4][id] }
            guard let c = controls.first(where: { $0.id == id && $0.kind == .button }) ?? controls.first(where: { $0.id == id }),
                  c.hardwareOnly != true else { return nil }
            if let cg = c.cgButton, cg >= 2, cg < VirtualButton.range.lowerBound || c.keyCode != nil { return cg }
            guard speaksHIDPP else { return nil }
            if c.kind == .wheel, c.touch == true { return VirtualButton.thumbTouch }
            return c.hidppControlId.flatMap { UInt16($0.dropFirst(2), radix: 16) }.flatMap(VirtualButton.number(forControlID:))
        }
        var kinds: [MousePart.Kind: [String]] = [:]
        for id in drawn {
            switch id {
            case "middle": kinds[.wheel] = [id]
            case "smartshift", "dpi": kinds[.behindWheel] = [id]
            case "thumbwheel": kinds[.thumbWheel] = [id]
            case "forward": kinds[.forward] = [id]
            case "back": kinds[.back] = [id]
            case "gesture": kinds[.thumbButton] = [id]
            case "forward2": kinds[.rightForward] = [id]
            case "back2": kinds[.rightBack] = [id]
            case "ball": kinds[.pointer] = [id]
            case _ where id.hasPrefix("side"): kinds[.sideButtons, default: []].append(id)
            default: break
            }
        }
        if kinds[.pointer] == nil { kinds[.pointer] = [] }

        var parts = kinds.map { kind, spots -> MousePart in
            var part = MousePart(kind: kind, spots: spots, buttons: [])
            guard kind != .pointer else { return part }
            part.buttons = spots.map { spot in
                let name = kind == .sideButtons ? "Side button \(spot.dropFirst(4))" : part.name
                return MousePart.Button(spot: spot, number: number(spot), name: name)
            }
            return part
        }
        // Buttons setup found that the drawing has no place for.
        let extra = (controls ?? []).filter { $0.kind == .button && !drawn.contains($0.id) && (number($0.id) ?? 0) > 2 }
        if !extra.isEmpty {
            parts.append(MousePart(kind: .otherButtons, spots: [], buttons: extra.map {
                .init(spot: $0.id, number: number($0.id), name: $0.label ?? "Button \((number($0.id) ?? 0) + 1)")
            }))
        }
        let order = MousePart.Kind.allCases
        return parts.sorted { order.firstIndex(of: $0.kind)! < order.firstIndex(of: $1.kind)! }
    }

    public static func next(after kind: MousePart.Kind, in parts: [MousePart]) -> MousePart? {
        guard let i = parts.firstIndex(where: { $0.kind == kind }) else { return parts.first }
        return parts[(i + 1) % parts.count]
    }

    public static func previous(before kind: MousePart.Kind, in parts: [MousePart]) -> MousePart? {
        guard let i = parts.firstIndex(where: { $0.kind == kind }) else { return parts.first }
        return parts[(i + parts.count - 1) % parts.count]
    }

    /// The part a real press belongs to. A thumb resting on its wheel isn't a press.
    public static func part(forButton number: Int, in parts: [MousePart]) -> MousePart? {
        guard number != VirtualButton.thumbTouch else { return nil }
        return parts.first { $0.buttons.contains { $0.number == number } }
    }
}
