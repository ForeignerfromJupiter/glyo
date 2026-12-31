import AppKit
import DeviceKit
import GestureEmulation
import GlyoModel
import Observation
import Profiles
import SwiftUI
import WindowLogic

/// What the main window is showing, and everything you can do in it. The words, the places and what a choice changes
/// come from `WindowLogic`; this keeps track of where you are.
@MainActor
@Observable
final class WindowModel {
    /// Why Glyo does nothing right now, if it doesn't.
    enum Out: Equatable { case paused, permission, off }

    /// What the window needs from the app around it.
    struct App {
        var out: () -> GlyoStatus
        var deviceLines: () -> [DeviceLine]
        /// False in safe mode or beside another mouse app: then nothing may be written to a mouse.
        var mayWriteToMouse: () -> Bool
        var openSettings: () -> Void
    }

    @ObservationIgnored let store: SettingsStore
    @ObservationIgnored let devices: DeviceMonitor
    @ObservationIgnored let live: LiveInput
    @ObservationIgnored let runtime: RuntimeStatus
    @ObservationIgnored let app: App

    /// The mouse that was picked at the top. Nil: the first one.
    private(set) var pickedDevice: String?
    /// The part you're close to. Nil: the whole mouse.
    private(set) var open: MousePart.Kind?
    /// One page deeper: "More about the wheel".
    private(set) var isDeeper = false
    /// Where the new page comes from, in points. Set before the page changes.
    private(set) var slide = 24.0
    /// The page follows the camera from the whole mouse a little later.
    private(set) var slideDelay = 0.0
    /// The word whose list is open.
    private(set) var openWord: WheelWords.Word?
    /// The option the arrow keys are on, in the open list.
    var litOption: Int?
    /// The last word that was changed, so the bottom line keeps saying where that works.
    private(set) var changedWord: WheelWords.Word?
    private(set) var change: SettingChange?
    /// Right after Undo.
    private(set) var justPutBack = false
    /// The part Next goes to, while the pointer rests on it.
    var restingOn: MousePart.Kind? { open == nil ? restingName : restingWay.flatMap { neighbour($0)?.kind } }
    /// The name under the pointer, beside the whole mouse.
    var restingName: MousePart.Kind?
    /// The pointer is on Next (1) or previous (-1). After a click it's on the one after that, without moving.
    var restingWay: Int?
    /// Which side button was pressed last.
    private(set) var pickedButton: Int?
    private(set) var pulses = 0
    private(set) var flick = LastFlick()
    /// The slider that takes the arrow keys. ← and → belong to it then, not to Next and previous.
    var focusedSlider: String?
    var sliderHasFocus: Bool { focusedSlider != nil }
    /// The open list and its word, in the window, so a click somewhere else closes it.
    @ObservationIgnored var listFrame: CGRect?
    @ObservationIgnored var wordFrame: CGRect?
    @ObservationIgnored private var putBackTask: Task<Void, Never>?
    /// A slider that's being moved: all of it is one change.
    @ObservationIgnored private var isDragging = false
    @ObservationIgnored private var geometries: [String: (made: MadeFrom, geometry: MouseGeometry)] = [:]

    /// The window is in front with the pointer over it, so a press on the mouse is about this window.
    @ObservationIgnored var takesPresses: () -> Bool = { false }

    init(store: SettingsStore, devices: DeviceMonitor, live: LiveInput, runtime: RuntimeStatus, app: App) {
        self.store = store
        self.devices = devices
        self.live = live
        self.runtime = runtime
        self.app = app
    }

    // MARK: The mouse

    var mice: [PointingDevice] { devices.configurableDevices.filter { !$0.isEmptyReceiver } }
    var device: PointingDevice? { mice.first { $0.id == pickedDevice } ?? mice.first(where: \.isOnline) ?? mice.first }
    var mouseName: String { device.map(store.displayName) ?? "" }

    private struct MadeFrom: Equatable {
        let controls: [String], features: [UInt16]
        init(_ d: PointingDevice) {
            controls = [d.entry?.template ?? ""] + (d.entry?.controls ?? []).map { "\($0.id) \($0.cgButton ?? -1)" }
            features = d.hidpp?.features ?? []
        }
    }

    /// Worked out once per mouse, and again when Glyo learns more about it.
    var geometry: MouseGeometry? { device.map(geometry(of:)) }

    func geometry(of device: PointingDevice) -> MouseGeometry {
        let made = MadeFrom(device)
        if let known = geometries[device.id], known.made == made { return known.geometry }
        let new = MouseGeometry(device: device)
        geometries[device.id] = (made, new)
        return new
    }

    var out: Out? {
        guard let device else { return nil }
        // `isActive` changes with the status, so the window redraws when it does.
        if !runtime.isActive {
            if case .paused = app.out() { return .paused }
            return app.out() == .active ? nil : .permission
        }
        return MouseSwitch(devices: devices, store: store).offNow.contains(device.id) ? .off : nil
    }

    var outText: String? {
        switch out {
        case nil: nil
        case .paused: "Glyo is paused, so buttons and scrolling work as they came"
        case .permission: "Glyo needs permission, so buttons and scrolling work as they came"
        case .off: "Glyo is off for this mouse, so it works as it came"
        }
    }

    func summary(_ part: MousePart) -> PartSummary {
        PartSummary.make(part, settings: store.settings, deviceID: device?.id ?? "", glyoOn: out == nil)
    }

    var part: MousePart? { open.flatMap { geometry?.part($0) } }

    // MARK: Going from part to part

    /// Whatever is moving, this takes over at once.
    func go(to kind: MousePart.Kind) {
        guard let geometry, geometry.part(kind) != nil else { return }
        closeList()
        if open == kind, !isDeeper { return }
        let order = geometry.parts.map(\.kind)
        if open == nil {
            slide = 24
            slideDelay = 0.1
        } else {
            let from = order.firstIndex(of: open!) ?? 0, to = order.firstIndex(of: kind) ?? 0
            // Round the end, Next still comes from the right.
            let forward = to == (from + 1) % order.count || (to > from && !(from == 0 && to == order.count - 1 && order.count > 2))
            slide = forward ? 14 : -14
            slideDelay = 0
        }
        withPage { open = kind; isDeeper = false; pickedButton = nil }
    }

    func next() { if let to = neighbour(1) { go(to: to.kind) } }
    func previous() { if let to = neighbour(-1) { go(to: to.kind) } }

    func neighbour(_ way: Int) -> MousePart? {
        guard let geometry, let open else { return nil }
        return way > 0 ? MouseParts.next(after: open, in: geometry.parts) : MouseParts.previous(before: open, in: geometry.parts)
    }

    func goHome() {
        closeList()
        guard open != nil else { return }
        slide = -24
        slideDelay = 0
        withPage { open = nil; isDeeper = false }
    }

    func goDeeper(_ deeper: Bool) {
        closeList()
        guard isDeeper != deeper else { return }
        slide = deeper ? 24 : -24
        slideDelay = 0
        changedWord = nil
        // The mouse's own button may have switched the wheel since.
        if deeper, let device, app.mayWriteToMouse() { devices.refreshWheel(deviceID: device.id) }
        withPage { isDeeper = deeper }
    }

    /// Esc: a list first, then back to the whole mouse. False when there's nothing left to leave.
    func escape() -> Bool {
        if openWord != nil { closeList(); return true }
        guard open != nil else { return false }
        goHome()
        return true
    }

    func pick(device id: String) {
        guard id != device?.id else { return }
        closeList()
        pickedDevice = id
        // Stays on the same part if this mouse has it.
        if let open, geometry?.part(open) == nil { withPage { self.open = nil; isDeeper = false } }
        if part?.isLocked == true || open != .wheel { isDeeper = false }
    }

    /// The mouse that was shown is gone: another one stands there, and it may not have this part.
    func devicesChanged() {
        if let open, geometry?.part(open) == nil { goHome() }
    }

    private func withPage(_ change: () -> Void) {
        // The pages bring their own timing (`PageMove`); this only makes them take part.
        withAnimation(.linear(duration: 0.4), change)
    }

    // MARK: A press on the real mouse

    func pressed(_ button: Int) {
        guard let geometry, let part = MouseParts.part(forButton: button, in: geometry.parts) else { return }
        if open == part.kind { closeList(); pulses += 1 } else { go(to: part.kind) }
        pickedButton = button
    }

    var pressedParts: Set<MousePart.Kind> {
        guard let geometry else { return [] }
        return Set(live.pressedButtons.compactMap { MouseParts.part(forButton: $0, in: geometry.parts)?.kind })
    }

    // MARK: The wheel's words

    var words: WheelWords {
        let id = device?.id ?? "", state = devices.logitech[id]
        let parts = geometry?.parts ?? []
        var names: [Int: String] = [:]
        for button in parts.flatMap(\.buttons) {
            guard let number = button.number else { continue }
            names[number] = number == VirtualButton.modeShift ? "the button behind it" : ButtonJobs.buttonName(number)
        }
        let others = mice.filter { $0.id != id && $0.isOnline && store.settings.deviceSettings(for: $0.id).smoothScrolling }
        return WheelWords(settings: store.settings, deviceID: id, mouseName: mouseName, wheel: state?.wheel,
                          stepsPerClick: (state?.hiRes?.multiplier).flatMap { $0 > 1 ? $0 : nil },
                          switchButton: parts.first { $0.kind == .behindWheel }?.buttons.first?.number,
                          buttonNames: names, otherSmoothMice: others.map(store.displayName))
    }

    func toggleList(_ word: WheelWords.Word) {
        if openWord == word { closeList() } else {
            litOption = nil
            withAnimation(.easeOut(duration: 0.16)) { openWord = word }
        }
    }

    func closeList() {
        guard openWord != nil else { return }
        withAnimation(.easeOut(duration: 0.08)) { openWord = nil }
        litOption = nil
        listFrame = nil
        wordFrame = nil
    }

    func choose(_ word: WheelWords.Word, option: Int) {
        let new = words.choosing(word, option: option)
        closeList()
        guard let new else { return }
        make(new)
        changedWord = word
    }

    func moveInList(_ by: Int) {
        guard let openWord else { return }
        let options = words.options(for: openWord)
        let from = litOption ?? options.firstIndex(where: \.isOn) ?? 0
        litOption = min(max(from + by, 0), options.count - 1)
    }

    func chooseLit() {
        if let openWord, let litOption { choose(openWord, option: litOption) } else { closeList() }
    }

    /// Where the last thing you touched works, for the bottom line.
    var place: WheelWords.Place? {
        switch open {
        case .pointer: .thisMouse
        case .wheel where isDeeper: (openWord ?? (visibleChange == nil ? nil : changedWord)).map(WheelWords.place(of:)).flatMap { $0 == .everyApp ? nil : $0 }
        default: nil
        }
    }

    // MARK: Changing something, and taking it back

    /// A change that isn't the newest any more can't be undone: the same thing was set again somewhere else.
    var visibleChange: SettingChange? { change.flatMap { $0.canUndo(in: store.settings) ? $0 : nil } }

    func make(_ new: SettingChange?) {
        guard let new else { return }
        putBackTask?.cancel()
        withAnimation(.timingCurve(0.22, 0.8, 0.3, 1, duration: 0.2)) {
            new.apply(to: &store.settings)
            justPutBack = false
            changedWord = nil
            change = new
        }
    }

    /// A slider on its way. Everything from the first step on is one change.
    func drag(_ new: SettingChange?) {
        guard let new else { return }
        putBackTask?.cancel()
        justPutBack = false
        new.apply(to: &store.settings)
        change = isDragging ? change.map(new.continuing) ?? new : new
        changedWord = nil
        isDragging = true
    }

    func endDrag(on word: WheelWords.Word? = nil) {
        isDragging = false
        if change?.isNothing == true { change = nil } else { changedWord = word }
    }

    func undo() {
        guard let change = visibleChange else { return }
        closeList()
        withAnimation(.timingCurve(0.22, 0.8, 0.3, 1, duration: 0.2)) {
            change.undo(in: &store.settings)
            self.change = nil
            justPutBack = true
        }
        // After the settings, so the mouse ends with its own old values.
        if let id = change.deviceID, let wheel = change.wheelBefore, app.mayWriteToMouse() { devices.restoreWheel(deviceID: id, wheel) }
        putBackTask?.cancel()
        putBackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) { self?.justPutBack = false }
        }
    }

    // MARK: The last flick

    func scrolled(_ event: NSEvent) {
        // The trackpad glides by itself. This is about the mouse: what Glyo made of its wheel, or its plain clicks.
        let byGlyo = event.cgEvent?.getIntegerValueField(.eventSourceUserData) == ScrollGestureEvents.glyoEventSourceUserData
        guard byGlyo || !event.hasPreciseScrollingDeltas else { return }
        let points = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10
        flick.add(at: event.timestamp, points: points, gliding: event.momentumPhase != [])
    }

    #if DEBUG
    func addForTesting(_ flick: LastFlick) { self.flick = flick }
    #endif
}
