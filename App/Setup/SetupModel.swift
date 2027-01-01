import AppKit
import DeviceDatabase
import DeviceKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// One run of the setup wizard for one mouse (PRD "Setup and learn mode flow").
@MainActor
@Observable
final class SetupModel {
    enum Step: Int { case template = 1, confirm = 2, name = 3 }

    struct Received: Equatable {
        var text: String
        var controlID: String?
        var good: Bool
        var at: Date
    }

    let device: PointingDevice
    let templates: [DeviceEntry]
    private(set) var step: Step = .template
    /// A template id, or "free" for "Mine's different".
    var chosen: String
    private(set) var guessed: String?
    private(set) var flow: SetupFlow?
    private(set) var received: Received?
    private(set) var suggestion: DeviceEntry?
    private(set) var promptStarted = Date()
    var name: String
    var brand: String
    private(set) var saveError: String?

    @ObservationIgnored private let monitor = LearnMonitor()
    @ObservationIgnored private let userDirectory: URL
    @ObservationIgnored var onFinish: ((DeviceEntry?) -> Void)?

    init(device: PointingDevice, templates: [DeviceEntry], userDirectory: URL) {
        self.device = device
        self.templates = templates
        self.userDirectory = userDirectory
        chosen = device.entry?.template ?? "everyday"
        name = device.name
        brand = device.brand ?? ""
    }

    static let freeLearn = "free"

    func start() {
        monitor.start(vendorID: device.vendorID, productID: device.productID, locationID: device.locationID,
                      onReport: { report in
                          Task { @MainActor [weak self] in self?.applyGuess(report) }
                      },
                      onInput: { input in
                          Task { @MainActor [weak self] in self?.receive(input) }
                      })
    }

    func stop() { monitor.stop() }

    private func applyGuess(_ report: LearnMonitor.Report) {
        guard device.entry?.template == nil else { return }
        let guess = device.entry?.controls?.contains { $0.id == "gesture" } == true
            ? "productivity" : TemplateGuess.guess(buttonCount: report.buttonCount, keyboardInterface: report.hasKeyboardInterface)
        guessed = guess
        if step == .template { chosen = guess }
        // Already asking for the first button: start over with the better shape.
        if beginsAtOnce, step == .confirm, chosen != guess, flow?.results.isEmpty == true {
            chosen = guess
            beginConfirming()
        }
    }

    /// In the main window there's no step for picking a shape: it begins with the guess, and another shape is one click away.
    @ObservationIgnored var beginsAtOnce = false

    /// "It Has Another Shape".
    func choose(shape: String) {
        chosen = shape
        beginConfirming()
    }

    /// "It Has More Buttons": the next bigger shape, with everything learned so far. False: there is none.
    var biggerShape: DeviceEntry? {
        guard let flow, !flow.freeLearn else { return nil }
        let count = { (t: DeviceEntry) in (t.controls ?? []).count { $0.kind == .button } }
        return templates.filter { count($0) > count(flow.template) }.min { count($0) < count($1) }
    }

    func takeBiggerShape() {
        guard let bigger = biggerShape, var flow else { return }
        flow.switchTemplate(to: bigger)
        for id in hidppHandledIDs { flow.markHandledElsewhere(id) }
        self.flow = flow
        chosen = bigger.id
        suggestion = nil
        promptStarted = Date()
    }

    #if DEBUG
    func pretend(_ input: LearnedInput) { receive(input) }
    #endif

    // MARK: Steps

    func beginConfirming() {
        if chosen == Self.freeLearn {
            flow = SetupFlow(template: DeviceEntry(id: "free", name: "Free", brand: "Template", controls: [], source: "free learn"), freeLearn: true)
        } else if let template = templates.first(where: { $0.id == chosen }) {
            var flow = SetupFlow(template: template)
            // Logitech-only buttons don't show up as ordinary input; Glyo already handles them over HID++.
            for id in hidppHandledIDs { flow.markHandledElsewhere(id) }
            self.flow = flow
        }
        received = nil
        suggestion = nil
        promptStarted = Date()
        step = .confirm
    }

    func back() {
        switch step {
        case .confirm: step = .template
        case .name: step = .confirm
        case .template: break
        }
    }

    func goToName() { step = .name }

    /// Control IDs the device's bundled file handles over HID++ (gesture, SmartShift on the MX Master).
    private var hidppHandledIDs: [String] {
        guard device.hidpp != nil else { return [] }
        return (device.entry?.controls ?? []).filter { $0.hidppControlId != nil }.map(\.id)
    }

    // MARK: Input

    private func receive(_ input: LearnedInput) {
        guard step == .confirm, var flow else { return }
        let event = flow.receive(input)
        self.flow = flow
        switch event {
        case let .confirmed(id):
            received = Received(text: "Got it: \(input.description)", controlID: id, good: true, at: Date())
            promptStarted = Date()
        case let .duplicate(id):
            received = Received(text: "That's the \(label(for: id)) again (\(input.description)).", controlID: id, good: false, at: Date())
        case .extra:
            received = Received(text: "Found an extra button: \(input.description)", controlID: nil, good: true, at: Date())
            suggestion = flow.betterTemplate(from: templates)
        case .ignored:
            break
        }
    }

    func skipCurrent() {
        flow?.skipCurrent()
        received = nil
        promptStarted = Date()
    }

    func retry(_ id: String) {
        flow?.retry(id)
        promptStarted = Date()
    }

    func acceptSuggestion() {
        guard let suggestion, var flow else { return }
        flow.switchTemplate(to: suggestion)
        self.flow = flow
        chosen = suggestion.id
        self.suggestion = nil
    }

    func dismissSuggestion() { suggestion = nil }

    // MARK: Display

    var layout: MouseLayout {
        MouseLayout.make(template: chosen == Self.freeLearn ? "everyday" : chosen,
                         controls: flow.map { Set(["left", "right", "middle"] + $0.prompts.map(\.id)) })
    }

    var confirmedIDs: Set<String> {
        var ids: Set<String> = ["left", "right", "middle"]
        for control in flow?.prompts ?? [] {
            switch flow?.outcome(control.id) {
            case .confirmed?, .handledElsewhere?: ids.insert(control.id)
            default: break
            }
        }
        return ids
    }

    var skippedIDs: Set<String> {
        Set((flow?.prompts ?? []).filter { flow?.outcome($0.id) == .skipped }.map(\.id))
    }

    func label(for id: String) -> String {
        if let control = flow?.prompts.first(where: { $0.id == id }), let label = control.label { return label }
        switch id {
        case "back": return "Back button"
        case "forward": return "Forward button"
        case "wheel": return "Wheel"
        case "thumbwheel": return "Thumb wheel"
        case "middle": return "Middle button"
        default: return id.capitalized
        }
    }

    /// What to ask for right now.
    var promptText: String {
        guard let flow else { return "" }
        if flow.freeLearn { return "Press each extra button on your mouse once, one at a time." }
        guard let control = flow.current else { return "All set. If your mouse has more buttons, press them now." }
        switch (control.kind, control.axis) {
        case (.wheel, .vertical?): return "Scroll the wheel up a little."
        case (.wheel, .horizontal?): return "Turn the thumb wheel, or tilt the wheel sideways."
        default: return "Press the \(label(for: control.id))."
        }
    }

    var progressText: String {
        guard let flow, !flow.freeLearn else { return "\(flow?.confirmedCount ?? 0) buttons learned" }
        let done = flow.prompts.filter { flow.outcome($0.id) != nil }.count
        return "\(done) of \(flow.prompts.count)"
    }

    // MARK: Saving

    func makeEntry() -> DeviceEntry? {
        guard let flow else { return nil }
        let transport: DeviceEntry.MatchRule.Transport = device.connection == .bluetooth ? .bluetooth : .usb
        var entry = flow.makeEntry(name: name, brand: brand, transport: transport, vendorID: device.vendorID, productID: device.productID)
        if device.receiverSlot != nil, let hidppName = device.hidpp?.name {
            entry.match = [.init(transport: .hidppReceiver, vendorId: DeviceEntry.hex16(device.vendorID),
                                 wirelessPid: device.wirelessPID.map(DeviceEntry.hex16), hidppName: hidppName)]
        }
        // Keep what Glyo knows over HID++ (Logitech-only buttons, wheel features) from the bundled file.
        if let original = device.entry {
            entry.hidpp = original.hidpp
            let kept = (original.controls ?? []).filter { $0.hidppControlId != nil || $0.touch == true || $0.freeSpin == true }
            entry.controls = (entry.controls ?? []).map { control in kept.first { $0.id == control.id } ?? control }
            for control in kept where !(entry.controls ?? []).contains(where: { $0.id == control.id }) { entry.controls?.append(control) }
        }
        return entry
    }

    func save() {
        guard let entry = makeEntry() else { return }
        // Last time's trouble, if there was any.
        saveError = nil
        do {
            _ = try DeviceDatabase.saveUserFile(entry, to: userDirectory)
            stop()
            onFinish?(entry)
        } catch {
            saveError = "Couldn't save: \(error.localizedDescription)"
        }
    }

    /// Saves a copy anywhere, to share (PRD: "can be exported to share with the community database").
    func export() {
        guard let entry = makeEntry(), let data = try? DeviceDatabase.encode(entry) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(entry.id).json"
        if panel.runModal() == .OK, let url = panel.url { try? data.write(to: url, options: .atomic) }
    }

    func cancel() {
        stop()
        onFinish?(nil)
    }
}

/// Lets any settings view open setup for a device.
private struct OpenSetupKey: EnvironmentKey {
    static let defaultValue: @MainActor (String) -> Void = { _ in }
}

extension EnvironmentValues {
    var openSetup: @MainActor (String) -> Void {
        get { self[OpenSetupKey.self] }
        set { self[OpenSetupKey.self] = newValue }
    }
}
