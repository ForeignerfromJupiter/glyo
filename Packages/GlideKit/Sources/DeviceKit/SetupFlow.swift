import DeviceDatabase
import Foundation

/// One distinct thing a mouse sent during learn mode, read from its raw HID reports (PRD setup flow, step 3).
public enum LearnedInput: Hashable, Sendable {
    /// HID button N (1-based in HID), stored as the CGMouseButton number (0 = left).
    case button(Int)
    /// A keyboard key from the mouse's own keyboard interface: HID usage, and the macOS key code if known.
    case key(usage: UInt16, keyCode: Int?)
    /// A media / consumer key (volume, play...). Seen, but Glide can't remap it.
    case media(usage: UInt16)
    /// A vendor-specific report. Seen, but Glide can't remap it.
    case vendor(page: UInt32, usage: UInt32)
    case wheelVertical
    case wheelHorizontal

    public var isButtonLike: Bool {
        switch self {
        case .wheelVertical, .wheelHorizontal: false
        default: true
        }
    }

    /// What the user sees: "Button 4", "Keystroke F13", "Media key", ...
    public var description: String {
        switch self {
        case let .button(n): "Mouse button \(n + 1)"
        case let .key(usage, keyCode): "Keystroke \(KeyNames.name(usage: usage, keyCode: keyCode))"
        case .media: "Media key"
        case .vendor: "Special report (vendor)"
        case .wheelVertical: "Wheel scroll"
        case .wheelHorizontal: "Sideways scroll"
        }
    }
}

/// The learn flow for one mouse: confirm each control of a template with one press (PRD "Setup and learn mode").
///
/// A pure value type: the wizard feeds it inputs, and it decides what they mean. Rules:
/// - Left, right and wheel click are pre-checked.
/// - A press goes to the control being prompted. A press of a kind the prompt doesn't take (a scroll during a
///   button prompt) goes to the first unconfirmed control that does: "a press before its prompt is still caught".
/// - The same input twice is a duplicate, never a second control.
/// - When everything is answered, more distinct presses are extra buttons, and a bigger template may fit better.
public struct SetupFlow: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        case confirmed(String, LearnedInput)
        case skipped
        /// Glide already handles this control another way (a Logitech button over HID++).
        case handledElsewhere
    }

    public enum Event: Equatable, Sendable {
        case confirmed(controlID: String)
        case duplicate(controlID: String)
        case extra(LearnedInput)
        case ignored
    }

    public private(set) var template: DeviceEntry
    /// Controls to prompt for, in order (pre-checked ones excluded).
    public private(set) var prompts: [DeviceEntry.Control]
    public private(set) var results: [String: Outcome] = [:]
    public private(set) var extras: [LearnedInput] = []
    /// Free learn ("Mine's different"): no outline, every new press becomes a control.
    public let freeLearn: Bool

    public static let preChecked: Set<String> = ["left", "right", "middle"]

    public init(template: DeviceEntry, freeLearn: Bool = false) {
        self.template = template
        self.freeLearn = freeLearn
        prompts = (template.controls ?? []).filter { !Self.preChecked.contains($0.id) }
    }

    /// The control being asked for now, or nil when all are answered.
    public var current: DeviceEntry.Control? { prompts.first { results[$0.id] == nil } }
    public var isComplete: Bool { current == nil }
    public var confirmedCount: Int { results.values.filter { if case .confirmed = $0 { true } else { false } }.count }

    public func outcome(_ id: String) -> Outcome? { results[id] }

    private func accepts(_ control: DeviceEntry.Control, _ input: LearnedInput) -> Bool {
        switch (control.kind, control.axis, input) {
        case (.wheel, .vertical?, .wheelVertical), (.wheel, .horizontal?, .wheelHorizontal): true
        case (.button, _, let i): i.isButtonLike && !Self.isPreCheckedInput(i)
        default: false
        }
    }

    /// Left (0), right (1) and middle (2) clicks are already known. Pressing them never confirms another control.
    static func isPreCheckedInput(_ input: LearnedInput) -> Bool {
        if case let .button(n) = input { return n <= 2 }
        return false
    }

    private func owner(of input: LearnedInput) -> String? {
        for (id, outcome) in results { if case let .confirmed(_, i) = outcome, i == input { return id } }
        return nil
    }

    public mutating func receive(_ input: LearnedInput) -> Event {
        if Self.isPreCheckedInput(input) { return .ignored }
        if let id = owner(of: input) { return .duplicate(controlID: id) }
        if extras.contains(input) { return .ignored }
        if freeLearn {
            guard input.isButtonLike else { return .ignored }
            let id = "button\(prompts.count + 1)"
            prompts.append(DeviceEntry.Control(id: id, kind: .button, label: "Button \(prompts.count + 4)"))
            results[id] = .confirmed(id, input)
            return .confirmed(controlID: id)
        }
        if let control = current, accepts(control, input) {
            results[control.id] = .confirmed(control.id, input)
            return .confirmed(controlID: control.id)
        }
        if let early = prompts.first(where: { results[$0.id] == nil && accepts($0, input) }) {
            results[early.id] = .confirmed(early.id, input)
            return .confirmed(controlID: early.id)
        }
        // Vendor reports can repeat on their own, so they only ever answer a prompt, never count as extra buttons.
        guard input.isButtonLike else { return .ignored }
        if case .vendor = input { return .ignored }
        extras.append(input)
        return .extra(input)
    }

    /// "We can't see this button": marked hardware-only, never offered actions.
    public mutating func skipCurrent() {
        guard let control = current else { return }
        results[control.id] = .skipped
    }

    public mutating func markHandledElsewhere(_ id: String) {
        guard prompts.contains(where: { $0.id == id }) else { return }
        results[id] = .handledElsewhere
    }

    /// "Try again": forget the answer for a control and prompt for it again.
    public mutating func retry(_ id: String) {
        results[id] = nil
    }

    /// The next bigger template with room for the extra buttons, if any (PRD step 5).
    public func betterTemplate(from templates: [DeviceEntry]) -> DeviceEntry? {
        guard !extras.isEmpty, !freeLearn else { return nil }
        let needed = prompts.filter { $0.kind == .button }.count + extras.count
        let ordered = DeviceDatabase.templateOrder
        let mine = ordered.firstIndex(of: template.id) ?? 0
        return templates
            .filter { (ordered.firstIndex(of: $0.id) ?? 0) > mine }
            .first { t in (t.controls ?? []).filter { $0.kind == .button && !Self.preChecked.contains($0.id) }.count >= needed }
    }

    /// Switches templates, keeping every confirmed answer whose control also exists there, then extras.
    public mutating func switchTemplate(to newTemplate: DeviceEntry) {
        let old = results
        let oldExtras = extras
        self = SetupFlow(template: newTemplate)
        for (id, outcome) in old where prompts.contains(where: { $0.id == id }) { results[id] = outcome }
        for case let .confirmed(_, input) in old.values where owner(of: input) == nil { _ = receive(input) }
        for input in oldExtras { _ = receive(input) }
    }

    // MARK: Result

    /// The device file for the learned mouse, in the bundled-file format (PRD step 6).
    public func makeEntry(name: String, brand: String, transport: DeviceEntry.MatchRule.Transport,
                          vendorID: UInt16, productID: UInt16, date: Date = Date()) -> DeviceEntry {
        var controls: [DeviceEntry.Control] = [
            .init(id: "left", kind: .button, cgButton: 0),
            .init(id: "right", kind: .button, cgButton: 1),
            .init(id: "middle", kind: .button, cgButton: 2),
        ]
        var nextVirtual = 27
        func add(_ control: DeviceEntry.Control, _ input: LearnedInput?) {
            var c = control
            c.cgButton = nil
            c.hardwareOnly = nil
            switch input {
            case let .button(n)?:
                c.cgButton = n
            case let .key(_, keyCode?)? where nextVirtual <= 31:
                c.keyCode = keyCode
                c.cgButton = nextVirtual
                nextVirtual += 1
            case .wheelVertical?, .wheelHorizontal?:
                break
            default:
                // Skipped, a media key, a vendor report, or more keystroke buttons than Glide can remap.
                if c.kind == .button { c.hardwareOnly = true }
            }
            controls.append(c)
        }
        for control in prompts {
            switch results[control.id] {
            case let .confirmed(_, input)?: add(control, input)
            case .skipped?, .handledElsewhere?, nil: add(control, nil)
            }
        }
        for (i, input) in extras.enumerated() {
            add(.init(id: "extra\(i + 1)", kind: .button, label: "Extra button \(i + 1)"), input)
        }
        if !controls.contains(where: { $0.kind == .wheel && $0.axis == .vertical }) {
            controls.append(.init(id: "wheel", kind: .wheel, axis: .vertical))
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return DeviceEntry(
            id: Self.fileID(brand: brand, name: name, vendorID: vendorID, productID: productID),
            name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "My mouse" : name.trimmingCharacters(in: .whitespaces),
            brand: brand.trimmingCharacters(in: .whitespaces).isEmpty ? "Unknown" : brand.trimmingCharacters(in: .whitespaces),
            match: [.init(transport: transport, vendorId: DeviceEntry.hex16(vendorID), productId: DeviceEntry.hex16(productID))],
            template: freeLearn ? nil : template.id,
            controls: controls,
            source: "Learned with Glide setup on \(formatter.string(from: date))"
        )
    }

    /// "user-acme-swift-mouse-1234-abcd": kebab-case, unique per product.
    static func fileID(brand: String, name: String, vendorID: UInt16, productID: UInt16) -> String {
        let words = "\(brand) \(name)".lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined()
            .split(separator: " ").filter { !$0.isEmpty && $0.allSatisfy(\.isASCII) }.prefix(6).joined(separator: "-")
        let base = words.isEmpty ? "mouse" : words
        return "user-\(base)-" + String(format: "%04x-%04x", vendorID, productID)
    }
}

/// Picks the template to pre-select from what the mouse reports (PRD step 2: "best guess").
public enum TemplateGuess {
    public static func guess(buttonCount: Int, keyboardInterface: Bool) -> String {
        if buttonCount >= 9 || (keyboardInterface && buttonCount >= 7) { return "mmo" }
        if buttonCount >= 7 { return "ambidextrous" }
        if buttonCount >= 5 { return "everyday" }
        return buttonCount >= 1 && buttonCount <= 3 ? "basic" : "everyday"
    }
}
