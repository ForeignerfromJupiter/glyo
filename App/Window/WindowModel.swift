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
    enum Out: Equatable { case paused, permission, steppedAside, safeMode, off, offHere }

    /// The pages of a part, by what's on them. `parent(of:)` says where the way back goes.
    enum Page: Hashable {
        case part
        case wheelMore
        /// How the pointer looks.
        case looks
        /// One button of a group, or pressing the wheel.
        case button(Int)
        /// The list of jobs, or one group of it.
        case pick(JobPlace, JobGroup?)
        case moves(Int)
        /// What the wheel does while this button is held.
        case scroll(Int)
        /// Which other button to press it with.
        case partner(Int)
        /// What turning the thumb wheel does.
        case turnThumb
        /// The ring has no place on the mouse, so this page doesn't belong to a part.
        case ring
        /// The bubbles that one bubble holds.
        case ringGroup(Int)
        case ringApps(RingWords.Place)
        case ringJobs(RingWords.Place, JobGroup?)
        /// What a bubble fills itself with.
        case ringFills(Int)
        /// Something to scroll on.
        case tryPage
        /// Finding a setting by the words you have for it.
        case search
        /// About the mouse itself: what it sends and what Glyo knows.
        case check, numbers, record
        /// Press each button once, and the shapes to pick from.
        case setup, shapes

        var isRing: Bool {
            switch self {
            case .ring, .ringGroup, .ringApps, .ringJobs, .ringFills: true
            default: false
            }
        }

        /// It isn't the page of one part, so there's no Next. What's lit on the mouse follows from the page.
        var standsAlone: Bool {
            switch self {
            case .search, .check, .numbers, .record, .setup, .shapes: true
            default: isRing
            }
        }
    }

    /// What floats over the page of the ring, and under the name of a mouse.
    enum Popup: Hashable { case bubble(Int), howItWorks, reset, mouse, putBack, addPlace, morePlaces, whichMice, placeMenu, forget, glyo, licenses, awayMice, load, moreMice }

    /// A pause, as the top of the window says it.
    struct Pause: Equatable {
        /// "42 min left". Nil: until you resume it.
        var left: String?
        /// How much of it is left, 1 to 0.
        var fraction: Double?
    }

    /// How big the window is now. Smaller than `WindowSize.window` only on a screen where that doesn't fit.
    var room = WindowSize.window
    var isSmall: Bool { room != WindowSize.window }
    /// What's drawn. Wider than the window when that's very narrow, and then it scrolls sideways.
    var width: Double { max(room.width, WindowSize.leastWidth) }
    /// Down to the strip at the bottom.
    var stageHeight: Double { room.height - WindowSize.foot }

    /// What the window needs from the app around it.
    struct App {
        var deviceLines: () -> [DeviceLine]
        /// False in safe mode or beside another mouse app: then nothing may be written to a mouse.
        var mayWriteToMouse: () -> Bool
        /// Opens the ring for real, without a button.
        var tryRing: (ActionRingConfig) -> Void
        /// Nil: not paused by anyone.
        var pause: () -> Pause?
        /// 15 minutes longer.
        var extendPause: () -> Void
        var resume: () -> Void
        /// Press its buttons one after the other, so Glyo knows them. While that goes on, no button does its job.
        var beginSetup: (_ deviceID: String) -> SetupModel?
        var endSetup: (_ decline: Bool) -> Void
        var recorder: ReferenceRecorder
        var aboutThisMac: () -> String
        var giveFeedback: (Feedback.Kind) -> Void
        var isAllowed: (PermissionMonitor.Permission) -> Bool
        /// Asks macOS the first time, and opens the right list after that.
        var allow: (PermissionMonitor.Permission) -> Void
        var showInFinder: () -> Void
        /// Puts the picked arrow on again, after macOS didn't take it.
        var retryLook: () -> Void
    }

    @ObservationIgnored let store: SettingsStore
    @ObservationIgnored let devices: DeviceMonitor
    @ObservationIgnored let live: LiveInput
    @ObservationIgnored let runtime: RuntimeStatus
    @ObservationIgnored let app: App

    /// Where a change goes, and the newest one.
    private var edits = Edits()
    /// Every app, or the place that's picked at the bottom.
    var target: Scope.Target { edits.target }
    /// Something that went wrong, said once over the window.
    var problem: String?
    /// The mouse that was picked at the top. Nil: the first one.
    private(set) var pickedDevice: String?
    /// The part you went to.
    private var zoomed: MousePart.Kind?
    /// The part you're close to. Nil: the whole mouse. On the pages of the ring it's the button that opens it.
    var open: MousePart.Kind? {
        switch page {
        case .search: foundPart.flatMap { geometry?.part($0)?.kind }
        case .check, .numbers, .record: checkedPart.flatMap { geometry?.part($0)?.kind }
        case .setup: setup?.flow?.current.flatMap { SetupWords.part(for: $0.id, in: geometry?.parts ?? []) }
        case .shapes: nil
        default: page.isRing ? ringWords.openerPart?.kind : zoomed
        }
    }
    /// The whole mouse with its names.
    var isHome: Bool { zoomed == nil && !page.standsAlone }
    /// Which of its pages. Every part starts with its own first page.
    private(set) var page = Page.part
    /// The one around the pointer that was picked last: the page explains that one.
    private(set) var lastEffect: PointerEffect?
    var isDeeper: Bool { parent(of: page) != nil }
    /// Where the new page comes from, in points. Set before the page changes.
    private(set) var slide = 24.0
    /// The page follows the camera from the whole mouse a little later.
    private(set) var slideDelay = 0.0
    /// What the mouse sent, on "Check this mouse", and the part it came from.
    private(set) var checkFeed = CheckFeed()
    private var checkedPart: MousePart.Kind?
    private(set) var setup: SetupModel?
    /// What's typed into the search, and what it found. It stays while you look at an answer.
    var asked = "" { didSet { if asked != oldValue { look() } } }
    private(set) var findings: [Finding] = []
    /// The part of the best answer. It waits until you stop typing, so the mouse doesn't jump with every letter.
    var foundPart: MousePart.Kind?
    @ObservationIgnored private var foundTask: Task<Void, Never>?
    /// Mice whose setup opened by itself already.
    @ObservationIgnored var offered: Set<String> = []
    var tryKind = TryKind.page
    /// The two feels, while they're compared.
    var trial: GlideTrial?
    /// A file that waits for an answer.
    var loading: LoadedPlaces?
    /// The word whose list is open.
    private(set) var openWord: WindowWord?
    private(set) var popup: Popup?
    /// Why an app couldn't go on the ring.
    private(set) var ringNote: String?
    /// The option the arrow keys are on, in the open list.
    var litOption: Int?
    /// The last word that was changed, so the bottom line keeps saying where that works.
    private(set) var changedWord: WindowWord?
    var change: SettingChange? { edits.change }
    /// Said for a moment where a change would be: "Put back" right after Undo, "My mouse is set up".
    private(set) var note: String?
    /// The part you point at, or the one Next goes to while the pointer rests on it.
    var restingOn: MousePart.Kind? { restingWay.flatMap { neighbour($0)?.kind } ?? restingPart ?? (isHome ? restingName : nil) }
    /// The name under the pointer, beside the whole mouse.
    var restingName: MousePart.Kind?
    /// The part of the drawing under the pointer.
    var restingPart: MousePart.Kind?
    /// The pointer is on Next (1) or previous (-1). After a click it's on the one after that, without moving.
    var restingWay: Int?
    /// Which side button was pressed last.
    private(set) var pickedButton: Int?
    private(set) var pulses = 0
    /// The button that was pressed a moment ago, on its own page.
    private(set) var justPressed: Int?
    /// The job that was just picked: its line lights up once.
    private(set) var justChosen: JobPlace?
    /// The direction under the pointer, on the page for pressing and moving.
    var restingMove: MoveDirection?
    /// What's typed into the field of a list of jobs.
    var search = ""
    /// Every key belongs to the shortcut that's being recorded.
    @ObservationIgnored var isRecordingKeys = false
    private(set) var flick = LastFlick()
    /// The slider that takes the arrow keys. ← and → belong to it then, not to Next and previous.
    var focusedSlider: String?
    var sliderHasFocus: Bool { focusedSlider != nil }
    /// The open list and its word, in the window, so a click somewhere else closes it.
    @ObservationIgnored var listFrame: CGRect?
    @ObservationIgnored var wordFrame: CGRect?
    @ObservationIgnored private var noteTask: Task<Void, Never>?
    @ObservationIgnored private var pressedTask: Task<Void, Never>?
    @ObservationIgnored private var chosenTask: Task<Void, Never>?
    /// The mouse that was in the picture last.
    @ObservationIgnored private var shownDevice: String?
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
    var geometry: MouseGeometry? {
        device.map { device in
            // While a new mouse is learned, it looks like the shape that's picked.
            guard let setup, setup.device.id == device.id else { return geometry(of: device) }
            var drawn = device
            drawn.entry = setup.flow?.freeLearn == true ? nil : setup.flow?.template
            return geometry(of: drawn)
        }
    }

    func geometry(of device: PointingDevice) -> MouseGeometry {
        let made = MadeFrom(device)
        if let known = geometries[device.id], known.made == made { return known.geometry }
        let new = MouseGeometry(device: device)
        geometries[device.id] = (made, new)
        return new
    }

    var out: Out? {
        // The check is about the mouse, in every app.
        let place = page == .check ? Scope(store.settings, .every) : scope
        switch runtime.status {
        case .active: break
        case .paused(.safeMode): return .safeMode
        case .paused: return .paused
        case .needsPermission: return .permission
        case .unstable: return .steppedAside
        }
        guard let device else { return nil }
        return MouseSwitch(devices: devices, store: store).offNow.contains(device.id) ? .off : place.isOff ? .offHere : nil
    }

    var outText: String? {
        switch out {
        case nil: nil
        case .paused: "Glyo is paused, so buttons and scrolling work as they came"
        case .permission: "Glyo needs permission, so buttons and scrolling work as they came"
        case .steppedAside: "Glyo stepped aside, so buttons and scrolling work as they came"
        case .safeMode: "Glyo is in safe mode, so buttons and scrolling work as they came"
        case .off: "Glyo is off for this mouse, so it works as it came"
        case .offHere: "Glyo is off \(scope.inPlace), so buttons and scrolling work as they came"
        }
    }

    func summary(_ part: MousePart) -> PartSummary {
        PartSummary.make(part, in: scope, deviceID: device?.id ?? "", glyoOn: out == nil)
    }

    var part: MousePart? { open.flatMap { geometry?.part($0) } }

    // MARK: Going from part to part

    /// Whatever is moving, this takes over at once.
    func go(to kind: MousePart.Kind) {
        // A click beside the button that's asked for doesn't throw away what was learned.
        guard let geometry, geometry.part(kind) != nil, setup == nil else { return }
        closeList()
        if zoomed == kind, page == .part { return }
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
        withPage { zoomed = kind; set(.part); pickedButton = nil }
    }

    func next() { if let to = neighbour(1) { go(to: to.kind) } }
    func previous() { if let to = neighbour(-1) { go(to: to.kind) } }

    func neighbour(_ way: Int) -> MousePart? {
        // The ring has no place in the row of parts.
        guard let geometry, let open = zoomed, !page.standsAlone else { return nil }
        return way > 0 ? MouseParts.next(after: open, in: geometry.parts) : MouseParts.previous(before: open, in: geometry.parts)
    }

    func goHome() {
        closeList()
        guard !isHome else { return }
        slide = -24
        slideDelay = 0
        withPage { zoomed = nil; set(.part) }
    }

    /// From the menu, or opening by itself.
    func go(to place: WindowController.Place) {
        switch place {
        case .asItIs: break
        case .home: goHome()
        case let .setup(id):
            guard setup?.device.id != id else { return }
            // Picked first, so it's this mouse that stands there.
            pickedDevice = id
            showsMouse()
            startSetup()
        }
    }

    /// The window closes: next time it opens on the whole mouse, in every app.
    func leave() {
        pick(.every)
        zoomed = nil
        asked = ""
        set(.part)
    }

    func showRing() {
        guard page != .ring else { return }
        closeList()
        slide = page.isRing ? -24 : 24
        slideDelay = isHome ? 0.1 : 0
        changedWord = nil
        withPage { zoomed = nil; set(.ring) }
    }

    /// To another page of the same part. Deeper comes from the right, the way back from the left.
    func show(_ to: Page) {
        closeList()
        guard page != to else { return }
        slide = depth(to) < depth(page) ? -24 : 24
        slideDelay = 0
        changedWord = nil
        if to == .wheelMore { askTheWheel() }
        withPage {
            set(to)
            if case let .button(n) = to { pickedButton = n }
        }
    }

    private func set(_ to: Page) {
        if setup != nil, to != .setup, to != .shapes { endSetup(decline: false) }
        if to != .tryPage { endTrial() }
        page = to
        search = ""
        restingMove = nil
        ringNote = nil
    }

    // MARK: About the mouse itself

    func showCheck() {
        checkFeed = CheckFeed()
        checkedPart = nil
        standAlone(.check)
    }

    func openSetup(_ new: SetupModel) {
        setup = new
        standAlone(.setup)
    }

    /// "Do This Later", or the window closes.
    func endSetup(decline: Bool) {
        guard setup != nil else { return }
        setup = nil
        app.endSetup(decline)
        if page == .setup || page == .shapes { goHome() }
    }

    // MARK: Search

    func toggleSearch() {
        if page == .search { goHome() } else { standAlone(.search) }
    }

    private func look() {
        closeList()
        changedWord = nil
        findings = Finding.all(for: asked)
        foundTask?.cancel()
        foundTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.2))
            guard let self, !Task.isCancelled, page == .search else { return }
            let to = findings.first.flatMap(part(of:))
            if to != foundPart { withAnimation(.linear(duration: 0.4)) { self.foundPart = to } }
        }
    }

    /// Straight to a page of a part, from anywhere.
    func open(_ to: Page, of kind: MousePart.Kind) {
        closeList()
        slide = 24
        slideDelay = 0
        changedWord = nil
        if to == .wheelMore { askTheWheel() }
        withPage {
            zoomed = kind
            set(to)
            if case let .button(n) = to { pickedButton = n }
        }
    }

    func standAlone(_ to: Page) {
        closeList()
        slide = 24
        slideDelay = isHome ? 0.1 : 0
        changedWord = nil
        withPage { zoomed = nil; set(to) }
    }

    func turned(_ way: LiveInput.WheelDirection, steps: Int) {
        guard page == .check, takesPresses() else { return }
        checkFeed.turn(way == .up ? .up : way == .down ? .down : way == .left ? .left : .right, steps: steps, at: Date())
        checkedPart = way == .up || way == .down ? .wheel : .thumbWheel
    }

    func noticed(_ text: String) { checkFeed.say(text, at: Date()) }

    private func check(_ button: Int) {
        // What it does in every app, whichever one is picked.
        let words = ButtonWords(settings: everywhere, parts: geometry?.parts ?? []), row = button > 1 ? words.rows(button).first : nil
        let does = row.map { $0.what == "Nothing" ? "does nothing" : $0.byGlyo && $0.action != .actionRing ? $0.what : $0.what.prefix(1).lowercased() + $0.what.dropFirst() }
        checkFeed.press(button, named: words.name(button), does: does, sends: device.flatMap { MouseKnowledge.sends(button, $0) }, at: Date())
        if let part = MouseParts.part(forButton: button, in: geometry?.parts ?? [])?.kind { if checkedPart == part { pulses += 1 } else { checkedPart = part } }
    }

    /// Nil: there's nothing to put back, and the row says why.
    var puttingBack: PutBack? {
        device.map { PutBack.make(store.settings, deviceID: $0.id, name: mouseName, state: devices.logitech[$0.id], isOnline: $0.isOnline, mayWrite: app.mayWriteToMouse()) }
    }

    func putMouseBack() {
        closeList()
        guard let device, let change = puttingBack?.change else { return }
        make(change)
        // After the settings, so nothing of Glyo's is written again.
        let name = mouseName
        devices.restoreLogitechDefaults(deviceID: device.id) { [weak self] in
            guard let self else { return }
            // It says the mouse is back, and it isn't. What it was before is still saved.
            if self.change == change { edit { $0.undo(in: &$1) } }
            problem = "The \(name) didn’t take its old settings back, so Glyo left everything as it was. If it was asleep, move it and try again."
        }
    }

    func back() { if let to = parent(of: page) { show(to) } }

    /// Where the jobs of a button are listed: its part's first page, or a page of its own.
    func page(ofButton n: Int) -> Page {
        guard let part = geometry.flatMap({ g in g.parts.first { $0.buttons.contains { $0.number == n } } }) else { return .part }
        return part.buttons.count > 1 || part.kind == .wheel || part.kind == .otherButtons || part.kind == .sideButtons ? .button(n) : .part
    }

    func parent(of page: Page) -> Page? {
        switch page {
        case .part, .ring, .search, .check, .setup: nil
        case .numbers, .record: .check
        case .shapes: .setup
        case .ringGroup, .ringFills: .ring
        case let .ringJobs(place, .some): .ringJobs(place, nil)
        case let .ringJobs(place, nil), let .ringApps(place): place.inside == nil ? .ring : .ringGroup(place.slot)
        case .wheelMore, .looks, .button, .turnThumb, .tryPage: .part
        case let .pick(place, .some): .pick(place, nil)
        case let .pick(.move(n, _), nil): .moves(n)
        case let .pick(place, nil): self.page(ofButton: place.button)
        case let .moves(n), let .scroll(n), let .partner(n): self.page(ofButton: n)
        }
    }

    private func depth(_ page: Page) -> Int { parent(of: page).map { depth($0) + 1 } ?? 0 }

    /// Esc: a list first, then back to the whole mouse. False when there's only the window left to close.
    func escape() -> Bool {
        if hasList { closeList(); return true }
        if !search.isEmpty { search = ""; return true }
        if page == .search, !asked.isEmpty { asked = ""; return true }
        guard !isHome else { return false }
        goHome()
        return true
    }

    func pick(device id: String) {
        let isNew = id != device?.id
        // Also when it's the one you see: it stays there when it falls asleep and another one is awake.
        pickedDevice = id
        guard isNew else { return }
        showsMouse()
        offerSetup()
    }

    /// Another mouse stands there, picked by hand or because the one before was unplugged. What's only for one mouse stays
    /// with that mouse, and a list or a job that was being picked was about the one before.
    func showsMouse() {
        guard shownDevice != device?.id else { return }
        let isFirst = shownDevice == nil
        shownDevice = device?.id
        closeList()
        edits.shows(mouse: shownDevice)
        if let setup, setup.device.id != shownDevice { endSetup(decline: false) }
        // Stays on the same part if this mouse has it.
        if let zoomed, geometry?.part(zoomed) == nil { withPage { self.zoomed = nil; set(.part) } }
        guard !isFirst else { return }
        // A page for one button only makes sense on the mouse that has it. The ring is the same for all of them.
        if page == .search { foundPart = findings.first.flatMap(part(of:)) } else if page != .wheelMore || open != .wheel, !page.isRing { set(.part) }
        pickedButton = nil
    }

    func devicesChanged() {
        showsMouse()
        // Learned again: it may have other parts now.
        if let zoomed, geometry?.part(zoomed) == nil { goHome() }
        offerSetup()
    }

    /// The mouse went away between the last picture and this click, which was about that one.
    private func mouseIsGone() -> Bool {
        guard shownDevice != nil, shownDevice != device?.id else { return false }
        devicesChanged()
        return true
    }

    private func withPage(_ change: () -> Void) {
        // A slider that leaves with its page never says it was let go.
        // The pages bring their own timing (`PageMove`); this only makes them take part.
        withAnimation(.linear(duration: 0.4)) { edits.endDrag(); change() }
        // `endDrag` has to be inside. Two changes right after each other, one with an animation and one without, make SwiftUI
        // forget that a view watched the first: then the whole window stays in memory each time it closes.
    }

    // MARK: A press on the real mouse

    func pressed(_ button: Int) {
        if page == .check { check(button); return }
        if page.standsAlone, !page.isRing { return }
        guard let geometry, let part = MouseParts.part(forButton: button, in: geometry.parts) else { return }
        // While something is being picked only the part lights up, so nobody loses their place.
        guard !hasList, !isPicking else { if open == part.kind { pulses += 1 }; return }
        if open != part.kind { go(to: part.kind) } else { pulses += 1 }
        if case .button = page, self.page(ofButton: button) != page { show(self.page(ofButton: button)) }
        pickedButton = button
        justPressed = button
        pressedTask?.cancel()
        pressedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { self?.justPressed = nil }
        }
    }

    private var isPicking: Bool {
        switch page {
        case .pick, .moves, .scroll, .partner, .turnThumb, .tryPage: true
        // A press would open the ring here. That's what Try It is for.
        case .ring, .ringGroup, .ringApps, .ringJobs, .ringFills: true
        case .part, .wheelMore, .looks, .button, .search, .check, .numbers, .record, .setup, .shapes: false
        }
    }

    var pressedParts: Set<MousePart.Kind> {
        guard let geometry else { return [] }
        return Set(live.pressedButtons.compactMap { MouseParts.part(forButton: $0, in: geometry.parts)?.kind })
    }

    // MARK: Works in

    var scope: Scope { Scope(store.settings, target) }
    /// The settings as they are in the place that's picked.
    var seen: GlyoSettings { scope.seen }
    /// What the mouse in the picture does there. It can have settings of its own, and those win.
    var real: GlyoSettings { scope.real(on: device?.id ?? "") }
    var everywhere: GlyoSettings { Scope(store.settings, .every).real(on: device?.id ?? "") }

    /// Said where what you see and change isn't what this mouse does.
    func mouseNote(_ thing: Scope.Thing, button name: String? = nil) -> Scope.Note? {
        device.flatMap { scope.mouseNote(thing, by: $0.id, named: mouseName, button: name) }
    }

    /// The numbers beside the whole mouse.
    func isReallyLit(button n: Int) -> Bool {
        out == nil && (scope.isEvery ? !ButtonJobs.make(n, settings: real).isEmpty : scope.owns(button: n) && !scope.isKept(.button(n), by: device?.id ?? ""))
    }

    func pick(_ to: Scope.Target) {
        closeList()
        guard to != target else { return }
        edits.pick(to)
        changedWord = nil
    }

    /// Filled, with the sign of its place: Glyo's work, or with a place picked, this place's own.
    func isLit(_ byGlyo: Bool, button n: Int) -> Bool { out == nil && (scope.isEvery ? byGlyo : scope.owns(button: n)) }

    func isLit(_ byGlyo: Bool, word: WindowWord) -> Bool {
        scope.isEvery || word.place != .everyApp ? byGlyo : scope.owns(word, openers: ringWords.openerButtons)
    }

    // MARK: Jobs of buttons

    var buttonWords: ButtonWords { ButtonWords(settings: seen, parts: geometry?.parts ?? []) }

    /// Picked: it works right away, and you're back where the button's jobs are, on the line that changed.
    func choose(_ action: GlyoAction?, at place: JobPlace) {
        make(buttonWords.setting(action, at: place))
        leavePicker(from: .pick(place, nil), lighting: action == nil ? nil : place)
    }

    func chooseScroll(_ layer: WheelLayer?, with n: Int) {
        make(buttonWords.scrolling(layer, with: n))
        leavePicker(from: .scroll(n), lighting: nil)
    }

    private func leavePicker(from page: Page, lighting place: JobPlace?) {
        if let to = parent(of: page) { show(to) }
        justChosen = place
        chosenTask?.cancel()
        chosenTask = Task { [weak self] in
            // Lit while the page comes in, then it fades by itself.
            try? await Task.sleep(for: .seconds(0.25))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.9)) { self?.justChosen = nil }
        }
    }

    /// This mouse can switch its wheel, or its sensor speed, so a button can do that too.
    var hasWheelSwitch: Bool { device.flatMap { devices.logitech[$0.id]?.wheel } != nil || geometry?.part(.behindWheel)?.buttons.first?.number == VirtualButton.modeShift }
    var hasSensorSteps: Bool { device.flatMap { devices.logitech[$0.id]?.dpi } != nil }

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
        return WheelWords(settings: seen, deviceID: id, mouseName: mouseName, wheel: state?.wheel,
                          stepsPerClick: (state?.hiRes?.multiplier).flatMap { $0 > 1 ? $0 : nil },
                          switchButton: parts.first { $0.kind == .behindWheel }?.buttons.first?.number,
                          buttonNames: names, otherSmoothMice: others.map(store.displayName))
    }

    var thumbWords: ThumbWords { ThumbWords(settings: seen, deviceID: device?.id ?? "") }

    var pointerWords: PointerWords {
        let id = device?.id ?? "", state = devices.logitech[id]
        return PointerWords(settings: seen, deviceID: id, mouseName: mouseName,
                            system: .init(speed: PointerPlan.systemSpeed, accelerationOff: PointerPlan.systemAccelerationOff), dpi: state?.dpi, rate: state?.reportRate)
    }

    var lookWords: LookWords {
        let trouble: LookWords.Trouble? = switch runtime.pointerTrouble {
        case nil: nil
        case .refused: .refused
        case .unknownOriginals: .unknownOriginals
        case .notBack: .notBack
        }
        return LookWords(settings: store.settings, worn: runtime.pointersWorn, trouble: trouble, escapeWorks: runtime.escapeWorks,
                         isWaiting: isLookWaiting)
    }

    /// The arrow needs no permission, so without one it still changes at once (`AppDelegate.applyLooks`).
    private var isLookWaiting: Bool {
        switch runtime.status {
        case .paused, .unstable: true
        case .active, .needsPermission: false
        }
    }

    /// The mice in that list when it was opened, and whether one was forgotten since.
    private(set) var awayShown: [AwayMouse] = []
    private var hasForgotten = false

    /// Mice with settings of their own that aren't connected.
    var awayMice: [AwayMouse] {
        let here = devices.devices.map { AwayMouse.Connected(id: $0.id, model: $0.entry?.name, isReading: $0.isOnUnreadReceiver) }
        return AwayMouse.all(in: store.settings, connected: here) { id in
            let name = MouseModels.name(id) ?? PointingDevice.name(fromID: id, database: devices.database)
            return .init(name: name, isTaught: devices.database.entries.contains { $0.name == name && devices.database.userEntryIDs.contains($0.id) })
        }
    }

    func toggle(_ effect: PointerEffect) {
        lastEffect = effect
        make(lookWords.toggling(effect))
    }

    func pageWords(for word: WindowWord) -> any PageWords {
        switch word.page {
        case .wheel: words
        case .thumbWheel: thumbWords
        case .pointer: pointerWords
        case .looks: lookWords
        case .ring: ringWords
        }
    }

    // MARK: The ring

    var ringWords: RingWords {
        let group: Int? = if case let .ringGroup(i) = page { i } else { nil }
        return RingWords(in: scope, parts: geometry?.parts ?? [], group: group)
    }

    /// Picked for a bubble: it's on the ring right away, and you're back where you were.
    func choose(_ slot: RingSlot?, at place: RingWords.Place) {
        make(ringWords.setting(slot, at: place))
        if let to = parent(of: .ringJobs(place, nil)) { show(to) }
    }

    /// One of the five things a bubble can be. What needs picking has a page for it.
    func choose(_ kind: RingWords.Kind, at i: Int) {
        let place = RingWords.Place(i)
        switch kind {
        case .app: show(.ringApps(place))
        case .action: show(.ringJobs(place, nil))
        case .group:
            make(ringWords.holdingMore(at: i))
            show(.ringGroup(i))
        case .smart: show(.ringFills(i))
        case .nothing:
            closeList()
            make(ringWords.setting(nil, at: place))
        }
    }

    func addToRing(_ path: String) {
        let new = ringWords.adding(app: path)
        make(new.change)
        withAnimation(.easeOut(duration: 0.16)) { ringNote = new.note }
    }

    func resetRing() {
        closeList()
        make(ringWords.resetting(to: ActionRingConfig.default.seedingApps(RingApps.suggested())))
    }

    func toggle(_ to: Popup) {
        let was = popup
        closeList()
        if was != to {
            if to == .awayMice { (awayShown, hasForgotten) = (awayMice, false) }
            withAnimation(.easeOut(duration: 0.16)) { popup = to }
        }
    }

    /// One press, one mouse. Everything forgotten since the list was opened comes back with one Undo.
    func forget(_ mouse: AwayMouse) {
        guard var change = SettingChange.forgetting(mouse, in: store.settings) else { return }
        if hasForgotten, let others = visibleChange, others.isForgetting { change = change.together(with: others) }
        hasForgotten = true
        make(change)
    }

    /// Something floats over the page.
    var hasList: Bool { openWord != nil || popup != nil }

    /// The mouse's own button may have switched the wheel since.
    func askTheWheel() {
        if let device, app.mayWriteToMouse() { devices.refreshWheel(deviceID: device.id) }
    }

    /// The wheel the way it was chosen, after someone pressed its button.
    func putWheelBack() {
        if let device, let wheel = words.wheelAsChosen, app.mayWriteToMouse() { devices.restoreWheel(deviceID: device.id, wheel) }
    }

    /// The mouse didn't take something, in Glyo's words.
    var mouseProblem: String? { device.flatMap { devices.logitech[$0.id]?.problem } }

    func chooseThumb(_ layer: WheelLayer?) {
        make(thumbWords.turning(to: layer))
        show(.part)
    }

    func toggleList(_ word: WindowWord) {
        if openWord == word { closeList() } else {
            closeList()
            litOption = nil
            withAnimation(.easeOut(duration: 0.16)) { openWord = word }
        }
    }

    func closeList() {
        guard hasList else { return }
        withAnimation(.easeOut(duration: 0.08)) { openWord = nil; popup = nil }
        litOption = nil
        listFrame = nil
        wordFrame = nil
    }

    func choose(_ word: WindowWord, option: Int) {
        let new = pageWords(for: word).choosing(word, option: option)
        closeList()
        guard let new else { return }
        make(new, on: word)
    }

    func moveInList(_ by: Int) {
        if let popup, case let rows = rows(of: popup), !rows.isEmpty {
            litOption = min(max((litOption ?? rows.firstIndex(where: \.isOn) ?? (by > 0 ? -1 : rows.count)) + by, 0), rows.count - 1)
            return
        }
        if case let .bubble(i) = popup {
            let kinds = RingWords.Kind.allCases, from = litOption ?? kinds.firstIndex(of: .init(ringWords.slot(.init(i)))) ?? 0
            litOption = min(max(from + by, 0), kinds.count - 1)
            return
        }
        guard let openWord else { return }
        let options = pageWords(for: openWord).options(for: openWord)
        let from = litOption ?? options.firstIndex(where: \.isOn) ?? 0
        litOption = min(max(from + by, 0), options.count - 1)
    }

    func chooseLit() {
        if let popup, let litOption, case let rows = rows(of: popup), rows.indices.contains(litOption) { rows[litOption].action() } else if case let .bubble(i) = popup, let litOption { choose(RingWords.Kind.allCases[litOption], at: i) } else if let openWord, let litOption { choose(openWord, option: litOption) } else { closeList() }
    }

    /// Where the last thing you touched works, for the bottom line.
    var place: WindowPlace? {
        if page == .looks { return .everyMouse }
        if open == .pointer, !page.standsAlone { return .thisMouse }
        // What's kept there is for all of them, whichever app is picked.
        if page == .tryPage, !scope.isEvery { return .everyMouse }
        let place = (openWord ?? (visibleChange == nil ? nil : changedWord))?.place
        return place == .everyApp ? nil : place
    }

    // MARK: Changing something, and taking it back

    /// A change that isn't the newest any more can't be undone: the same thing was set again somewhere else.
    var visibleChange: SettingChange? { change.flatMap { $0.canUndo(in: store.settings) ? $0 : nil } }

    /// - Parameter word: the word it belongs to, so the bottom line says where it works.
    /// - Parameter handle: it's one step of a slider, by an arrow key or VoiceOver. Quick ones are one change.
    func make(_ new: SettingChange?, on word: WindowWord? = nil, stepOf handle: Edits.Handle? = nil) {
        guard let new, !mouseIsGone() else { return }
        noteTask?.cancel()
        withAnimation(.timingCurve(0.22, 0.8, 0.3, 1, duration: 0.2)) {
            edit {
                guard let handle else { return $0.make(new, in: &$1) }
                $0.drag(new, of: handle, at: Self.now, in: &$1)
                $0.rest(at: Self.now)
            }
            note = nil
            changedWord = word
            ringNote = nil
        }
    }

    /// A slider or a name on its way. Everything from the first step on is one change.
    func drag(_ new: SettingChange?, of handle: Edits.Handle) {
        guard let new, !mouseIsGone() else { return }
        noteTask?.cancel()
        note = nil
        edit { $0.drag(new, of: handle, at: Self.now, in: &$1) }
        changedWord = nil
    }

    /// - Parameter isStep: by an arrow key or VoiceOver, so another one may follow.
    func endDrag(isStep: Bool = false) { if isStep { edits.rest(at: Self.now) } else { edits.endDrag() } }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// Undo goes with the window. What was changed stays.
    func forgetChange() {
        edits.forget()
        noteTask?.cancel()
        note = nil
        changedWord = nil
    }

    /// On copies, because the app reads this model again the moment the settings change.
    private func edit(_ work: (inout Edits, inout GlyoSettings) -> Void) {
        var new = edits, settings = store.settings
        work(&new, &settings)
        store.settings = settings
        edits = new
    }

    func undo() {
        guard let change = visibleChange else { return }
        closeList()
        let before = MouseSwitch(devices: devices, store: store)
        var lent = store.lentMice
        withAnimation(.timingCurve(0.22, 0.8, 0.3, 1, duration: 0.2)) {
            edit {
                $0.undo(in: &$1)
                lent = MouseSwitch.afterUndo(&$1, mice: before.mice, lent: lent, offBefore: before.offNow)
            }
            note = lent == store.lentMice ? "Put back" : "Put back. One mouse always stays on."
        }
        store.lentMice = lent
        if trial?.undone(change) == true { store.tryGlide(trial?.feeling, in: .window) }
        // After the settings, so the mouse ends with its own old values.
        let besideAnotherApp = runtime.logiOptionsRunning
        if let id = change.deviceID, !app.mayWriteToMouse() {
            problem = change.leftOnMouse(devices.logitech[id], name: mice.first { $0.id == id }.map(store.displayName) ?? mouseName, besideAnotherApp: besideAnotherApp)
        }
        // Beside another mouse app they wait until that one is gone.
        if let id = change.deviceID, app.mayWriteToMouse() || besideAnotherApp {
            if let wheel = change.wheelBefore { devices.restoreWheel(deviceID: id, wheel) }
            if let sensor = change.sensorBefore { devices.restoreSensor(deviceID: id, sensor) }
        }
        endNote(after: 2)
    }

    /// A little longer than "Put back", because you didn't click anything that says the same.
    func say(_ text: String) {
        withAnimation(.timingCurve(0.22, 0.8, 0.3, 1, duration: 0.2)) { note = text }
        endNote(after: 4)
    }

    private func endNote(after seconds: Double) {
        noteTask?.cancel()
        noteTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) { self?.note = nil }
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
