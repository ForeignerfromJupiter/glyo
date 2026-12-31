import AppKit
import DeviceKit
import GlyoModel
import InputCore
import Profiles
import SwiftUI

/// The menu bar icon and its menu. The menu is rebuilt each time it opens, so it's always current.
/// Hold ⌥ while clicking the icon to see the debug section.
///
/// The top is drawn (`MenuViews.swift`): the mice, then Pause and "only in this app". A click there acts and leaves
/// the menu open. Native rows follow. Arrow keys and VoiceOver can't reach a drawing, so behind each drawn button is a
/// native row one point high (`addKeyRows`): it takes the highlight and Return, and the drawing lights up to match.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private unowned let app: AppDelegate
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let model = MenuModel()
    private let devicesItem = NSMenuItem()
    private let controlsItem = NSMenuItem()
    private lazy var devicesHost = MenuHostingView(rootView: MenuDevicesView(model: model))
    private lazy var controlsHost = MenuHostingView(rootView: MenuControlsView(model: model))
    private var keyRows: [NSMenuItem] = []
    private var isOpen = false
    /// "Pause for how long?" is showing.
    private var isChoosing = false
    private var openTimer: Timer?

    init(app: AppDelegate) {
        self.app = app
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        devicesItem.view = devicesHost
        devicesHost.menuItem = devicesItem
        controlsItem.view = controlsHost
        controlsHost.menuItem = controlsItem
        // The drawings aren't rows: only the buttons inside them react.
        devicesItem.isEnabled = false
        controlsItem.isEnabled = false
        devicesItem.title = ""
        controlsItem.title = ""
        connectModel()
        item.menu = menu
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        refresh()
        #if DEBUG
        DevMenu.runIfAsked(app, item: item)
        #endif
    }

    // MARK: Icon

    /// Updates the icon, and the menu if it's open.
    func refresh() {
        // Glyo's own mark while it runs (dimmed while paused); a warning sign when it needs you.
        var (warning, dimmed, description): (Bool, Bool, String) = switch app.status {
        case .active: (false, false, "Glyo: active")
        case .paused: (false, true, "Glyo: paused")
        case .needsPermission: (true, false, "Glyo: needs permission")
        case .unstable: (true, false, "Glyo: stepped aside")
        }
        // Mice only: Glyo leaves Apple's devices alone, and macOS doesn't say whether they're charging.
        let low = app.deviceLines().filter { $0.isLow && $0.look != .untouched }
        for line in low { description += "\n\(line.name) battery low" + (line.battery?.percent.map { ", \($0)%" } ?? "") }
        if warning {
            let image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: description)
            image?.isTemplate = true
            item.button?.image = image
        } else {
            item.button?.image = MenuBarMark.image(dimmed: dimmed, lowBattery: !low.isEmpty, description: description)
        }
        let left = app.timedPause.map { $0.shortLabel(at: Date()) } ?? ""
        if item.button?.title != left { item.button?.title = left }
        item.button?.toolTip = description
        if isOpen { updateDrawing() }
    }

    // MARK: Building the menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        let showDebug = NSEvent.modifierFlags.contains(.option)
        isChoosing = false
        menu.removeAllItems()
        keyRows = []
        menu.addItem(devicesItem)
        menu.addItem(controlsItem)
        updateDrawing()

        menu.addItem(.separator())
        menu.addItem(action("Settings…", #selector(showSettings), key: ",", symbol: "gearshape"))
        if let version = Updater.waitingVersion {
            let update = action("Update to Glyo \(version)…", #selector(checkForUpdates), symbol: "arrow.down.circle.fill")
            update.attributedTitle = NSAttributedString(string: update.title, attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)])
            menu.addItem(update)
        } else if Updater.isRunning {
            menu.addItem(action("Check for Updates…", #selector(checkForUpdates), symbol: "arrow.triangle.2.circlepath"))
        }
        let help = action("Help and Feedback", nil, symbol: "bubble.left")
        let helpMenu = NSMenu()
        helpMenu.addItem(action("Request a Feature…", #selector(requestFeature)))
        helpMenu.addItem(action("Report a Problem…", #selector(reportProblem)))
        help.submenu = helpMenu
        menu.addItem(help)

        if showDebug { addDebugSection(to: menu) }

        menu.addItem(.separator())
        menu.addItem(action("Quit Glyo", #selector(quit), key: "q", symbol: "power"))
    }

    func menuWillOpen(_ menu: NSMenu) {
        isOpen = true
        app.devices.refreshBatteries()
        // The countdown keeps going while the menu is open. Menus only run timers in the common modes.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.app.timedPause != nil { self?.updateDrawing() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        openTimer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        isChoosing = false
        model.focus = nil
        openTimer?.invalidate()
        openTimer = nil
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        model.focus = (item?.representedObject as? KeyRow)?.focus
        for row in keyRows { (row.view as? KeyRowView)?.isLit = row === item }
    }

    // MARK: The drawn part

    private func updateDrawing() {
        let lines = app.deviceLines()
        let (shown, more) = DeviceLines.split(lines)
        let hasMouse = lines.contains { $0.look != .untouched }
        let controls = currentControls(hasMouse: hasMouse)
        // Only what changed: @Observable redraws on every set.
        if model.devices != shown { model.devices = shown }
        if model.hasMouse != hasMouse { model.hasMouse = hasMouse }
        if model.controls != controls { model.controls = controls }
        if model.otherMouseApp != app.optionsDetector.isRunning { model.otherMouseApp = app.optionsDetector.isRunning }
        addKeyRows(shown: shown, more: more, controls: controls)
        devicesHost.fit()
        controlsHost.fit()
    }

    private func currentControls(hasMouse: Bool) -> MenuModel.Controls {
        let now = Date()
        switch app.status {
        case .needsPermission: return .trouble(.permission)
        case .unstable: return .trouble(.steppedAside)
        case .paused(.safeMode): return .trouble(.safeMode)
        case .paused(let reason):
            if let pause = app.timedPause {
                return .paused(.init(title: "Paused, " + pause.longLabel(at: now), detail: "Back on at " + Self.time(pause.end),
                                     fraction: pause.fractionLeft(at: now)))
            }
            return .paused(.init(title: "Glyo is paused", detail: reason == .emergency ? "\(EmergencyHotKey.displayString) turns it back on" : "Until you resume it",
                                 fraction: nil))
        case .active:
            guard hasMouse else { return .none }
            if isChoosing { return .choosing(choices(at: now), last: app.lastPauseLength) }
            return .tiles(frontmostAppTile)
        }
    }

    private func choices(at now: Date) -> [MenuModel.Choice] {
        PauseLength.allCases.map { length in
            .init(length: length, title: length.title(from: now), detail: length.end(from: now).map { "until " + Self.time($0) } ?? "until I resume")
        }
    }

    private static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// Handy for games and virtual machines. Settings → Profiles has the same switch.
    private var frontmostAppTile: MenuModel.AppTile? {
        guard let bundle = app.runtime.frontmostApp, bundle != Bundle.main.bundleIdentifier, let name = app.runtime.frontmostAppName else { return nil }
        return .init(name: name, bundle: bundle, isOff: app.isOffInFrontmostApp)
    }

    private func connectModel() {
        model.clickDevice = { [weak self] in self?.click($0) }
        model.choosePause = { [weak self] in self?.setChoosing(true) }
        model.cancelChoosing = { [weak self] in self?.setChoosing(false) }
        model.pause = { [weak self] length in
            self?.isChoosing = false
            self?.app.pause(for: length)
        }
        model.resume = { [weak self] in self?.app.resume() }
        model.extend = { [weak self] in self?.app.extendPause(minutes: 15) }
        model.toggleApp = { [weak self] in self?.toggleApp($0) }
        model.fix = { [weak self] trouble in
            if trouble == .permission { self?.closeThen { $0.showPermissionGuide() } } else { self?.app.resume() }
        }
    }

    private func setChoosing(_ on: Bool) {
        isChoosing = on
        updateDrawing()
    }

    private func click(_ line: DeviceLine) {
        switch line.click {
        case .turnOff, .turnOn: app.toggleMouse(line.id)
        // Setup needs the permissions, so without them it's the permission guide first.
        case .setUp: closeThen { $0.permissions.allGranted ? $0.openSetup(deviceID: line.id) : $0.showPermissionGuide() }
        case .none: break
        }
    }

    private func toggleApp(_ tile: MenuModel.AppTile) {
        let store = app.settings
        if let profile = store.settings.profiles.first(where: { $0.match.kind == .app && $0.match.matches(tile.bundle) }) {
            store.updateProfile(profile.id) { $0.glyoOff.toggle() }
        } else {
            store.settings.profiles.append(Profile(name: tile.name, match: .app(tile.bundle), glyoOff: true))
        }
    }

    /// For what opens a window: macOS ignores that while a menu is open.
    private func closeThen(_ work: @escaping @MainActor (AppDelegate) -> Void) {
        menu.cancelTracking()
        DispatchQueue.main.async { [app] in work(app) }
    }

    // MARK: Rows for the keyboard and VoiceOver

    private final class KeyRow {
        let focus: MenuModel.Focus?
        let run: @MainActor () -> Void
        init(focus: MenuModel.Focus?, run: @escaping @MainActor () -> Void) {
            self.focus = focus
            self.run = run
        }
    }

    private func addKeyRows(shown: [DeviceLine], more: [DeviceLine], controls: MenuModel.Controls) {
        var top: [NSMenuItem] = shown.compactMap(keyRow(for:))
        if !more.isEmpty { top.append(moreRow(more)) }
        var bottom: [NSMenuItem] = []
        switch controls {
        case .tiles(let tile):
            let pause = keyRow("Pause Glyo", .pause) {}
            let lengths = NSMenu()
            for choice in choices(at: Date()) {
                let row = action(choice.title + ", " + choice.detail, #selector(runKeyRow))
                row.representedObject = KeyRow(focus: nil) { [weak self] in self?.app.pause(for: choice.length) }
                lengths.addItem(row)
            }
            pause.submenu = lengths
            bottom.append(pause)
            if let tile {
                bottom.append(keyRow(tile.isOff ? "Turn Glyo On in \(Self.short(tile.name))" : "Turn Glyo Off in \(Self.short(tile.name))", .app) { [weak self] in self?.toggleApp(tile) })
            }
        case .paused(let paused):
            bottom.append(keyRow("Resume Glyo", .resume) { [weak self] in self?.app.resume() })
            if paused.fraction != nil { bottom.append(keyRow("Pause 15 Minutes Longer", .extend) { [weak self] in self?.app.extendPause(minutes: 15) }) }
        case .trouble(let trouble):
            bottom.append(keyRow(trouble == .permission ? "Allow in System Settings…" : "Turn Glyo Back On", .fix) { [weak self] in self?.model.fix(trouble) })
        case .choosing(let choices, _):
            for choice in choices {
                bottom.append(keyRow("\(choice.title), \(choice.detail)", .choice(choice.length)) { [weak self] in self?.app.pause(for: choice.length) })
            }
        case .none: break
        }
        // While the menu is open, replacing rows would drop the highlight, so only when they really differ.
        let rows = top + bottom
        guard rows.map(\.title) != keyRows.map(\.title) || keyRows.first?.menu == nil else { return }
        keyRows.forEach { if $0.menu === menu { menu.removeItem($0) } }
        keyRows = rows
        for row in top { menu.insertItem(row, at: menu.index(of: controlsItem)) }
        for row in bottom.reversed() { menu.insertItem(row, at: menu.index(of: controlsItem) + 1) }
    }

    private func keyRow(_ title: String, _ focus: MenuModel.Focus, run: @escaping @MainActor () -> Void) -> NSMenuItem {
        let row = action(title, #selector(runKeyRow))
        row.representedObject = KeyRow(focus: focus, run: run)
        // One point, not zero: macOS gives a zero-height row a point anyway but leaves it out of the menu's height.
        row.view = KeyRowView(frame: NSRect(x: 0, y: 0, width: 10, height: 1))
        return row
    }

    private func keyRow(for line: DeviceLine) -> NSMenuItem? {
        clickTitle(line).map { title in keyRow(title, .device(line.id)) { [weak self] in self?.click(line) } }
    }

    private static func short(_ name: String) -> String { name.count > 18 ? name.prefix(16).trimmingCharacters(in: .whitespaces) + "…" : name }

    private func clickTitle(_ line: DeviceLine) -> String? {
        // A row's title sets the menu's width even when its view covers it, so long names are cut.
        let names = ([line.name] + line.together).map(Self.short).joined(separator: " and ")
        return switch line.click {
        case .turnOff: "Turn Glyo Off for \(names)"
        case .turnOn: "Turn Glyo On for \(names)"
        case .setUp: "Set Up \(Self.short(line.name))…"
        case .none: nil
        }
    }

    /// With more than three devices, the rest go into a side menu, as plain rows.
    private func moreRow(_ lines: [DeviceLine]) -> NSMenuItem {
        let row = action("\(lines.count) More Devices", nil, symbol: "ellipsis.circle")
        let side = NSMenu()
        side.autoenablesItems = false
        for line in lines {
            let info = disabled([line.name, line.detail, line.battery?.text].compactMap { $0 }.joined(separator: " · "))
            setSymbol(line.look == .asleep ? "moon" : line.kind == .trackpad ? "rectangle.and.hand.point.up.left" : "computermouse", on: info)
            side.addItem(info)
            if let title = clickTitle(line) {
                let click = action(title, #selector(runKeyRow))
                click.indentationLevel = 1
                click.representedObject = KeyRow(focus: nil) { [weak self] in self?.click(line) }
                side.addItem(click)
            }
        }
        row.submenu = side
        return row
    }

    @objc private func runKeyRow(_ sender: NSMenuItem) { (sender.representedObject as? KeyRow)?.run() }

    // MARK: Debug section (⌥)

    private func addDebugSection(to menu: NSMenu) {
        let stats = app.input.stats()
        menu.addItem(.separator())
        menu.addItem(disabled("Debug"))
        menu.addItem(disabled("Events seen: \(stats.eventsSeen)"))
        menu.addItem(disabled("Tap re-enables: \(stats.tapReenables)  ·  Secure-input pauses: \(stats.userInputDisables)"))
        menu.addItem(disabled("Watchdog pass-throughs: \(stats.watchdogTrips)"))
        let l = stats.latency
        menu.addItem(disabled(String(format: "Callback p50 %.1f µs · p99 %.1f µs · max %.1f µs", l.p50Micros, l.p99Micros, l.maxEverMicros)))
        menu.addItem(disabled("(last \(l.sampleCount) events; budget 1000 µs)"))
        // PRD targets: idle CPU < 0.5%, scrolling < 3%, memory < 60 MB, cold launch < 1 s.
        let cpu = PerformanceSampler.cpuPercentSinceLastSample()
        let launch = PerformanceSampler.launchSeconds.map { String(format: "%.2f s", $0) } ?? "?"
        menu.addItem(disabled(String(format: "CPU %.2f%% since last look · memory %.0f MB · launch %@", cpu, PerformanceSampler.memoryMB(), launch)))
        if stats.lastScrollSender != 0 {
            let name = app.devices.devices.first { $0.senderIDs.contains(stats.lastScrollSender) }?.name ?? "unknown device"
            menu.addItem(disabled("Last scroll from: \(name)"))
        } else {
            menu.addItem(disabled("Last scroll from: (only checked when one mouse has its own settings)"))
        }

        if stats.isRecording {
            menu.addItem(action("Stop Scroll Recording and Save (\(stats.recordedSamples) samples)", #selector(stopRecording), key: ""))
        } else {
            menu.addItem(action("Start Scroll Recording", #selector(startRecording), key: ""))
        }
        menu.addItem(action("Show Recordings Folder", #selector(showRecordings), key: ""))
        menu.addItem(action("Simulate 1 s Stall (tests the watchdog)", #selector(simulateStall), key: ""))
    }

    // MARK: Actions

    @objc private func showSettings() { app.showSettings() }
    @objc private func checkForUpdates() { Updater.checkForUpdates() }
    @objc private func requestFeature() { app.showFeedback(.feature) }
    @objc private func reportProblem() { app.showFeedback(.problem) }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func startRecording() {
        app.input.startRecording()
        HUD.show("Recording scroll input\nKeystrokes are never recorded", symbol: "record.circle")
    }

    @objc private func stopRecording() {
        let recording = app.input.stopRecording(label: "unlabeled")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        let url = AppPaths.recordings.appendingPathComponent("scroll-\(formatter.string(from: recording.recordedAt)).json")
        do {
            try FileManager.default.createDirectory(at: AppPaths.recordings, withIntermediateDirectories: true)
            try recording.encoded().write(to: url, options: .atomic)
            let note = recording.truncated ? " (buffer full, truncated)" : ""
            HUD.show("Saved \(recording.samples.count) scroll samples\(note)", symbol: "checkmark.circle")
        } catch {
            HUD.show("Couldn't save the recording", symbol: "exclamationmark.triangle")
        }
    }

    @objc private func showRecordings() {
        try? FileManager.default.createDirectory(at: AppPaths.recordings, withIntermediateDirectories: true)
        NSWorkspace.shared.open(AppPaths.recordings)
    }

    @objc private func simulateStall() {
        app.input.simulateStall(milliseconds: 1000)
        HUD.show("Stalling the input thread for 1 s\nYour mouse should keep working", symbol: "tortoise")
    }

    // MARK: Helpers

    private func action(_ title: String, _ selector: Selector?, key: String = "", symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        if let symbol { setSymbol(symbol, on: item) }
        return item
    }

    /// macOS 27 hides menu icons unless a row asks for them.
    private func setSymbol(_ name: String, on item: NSMenuItem) {
        item.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        if #available(macOS 27.0, *) { item.preferredImageVisibility = .visible }
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}

/// The invisible view of a keyboard row. macOS doesn't run a row that has a view when you press Return: it hands the
/// key to the view.
private final class KeyRowView: NSView {
    /// Takes the keys only while its row is lit. Otherwise a view gets them as the menu opens, and the first ↓ skips a row.
    var isLit = false {
        didSet {
            guard isLit != oldValue else { return }
            if isLit { window?.makeFirstResponder(self) } else if window?.firstResponder === self { window?.makeFirstResponder(nil) }
        }
    }
    override var acceptsFirstResponder: Bool { isLit }

    override func keyDown(with event: NSEvent) {
        guard [36, 76, 49].contains(event.keyCode), !event.isARepeat else { return super.keyDown(with: event) }
        // The key can land in a neighbouring row's view, so what counts is the row that's lit.
        run(enclosingMenuItem?.menu?.highlightedItem)
    }

    override func accessibilityPerformPress() -> Bool {
        run(enclosingMenuItem)
        return true
    }

    private func run(_ item: NSMenuItem?) {
        guard let item, item.submenu == nil, let action = item.action else { return }
        let target = item.target
        item.menu?.cancelTracking()
        // Once the menu is gone, as with an ordinary row.
        DispatchQueue.main.async { NSApp.sendAction(action, to: target, from: item) }
    }
}

/// A SwiftUI view inside a menu, exactly as tall as its content, also when that changes while the menu is open.
private final class MenuHostingView<Content: View>: NSHostingView<Content> {
    required init(rootView: Content) {
        super.init(rootView: rootView)
        autoresizingMask = .width
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    func fit() {
        layoutSubtreeIfNeeded()
        let height = ceil(fittingSize.height)
        guard let item = enclosingMenuItem ?? menuItem else { return }
        // A row can't be zero-height and still count as nothing, so an empty drawing hides.
        if item.isHidden != (height < 1) { item.isHidden = height < 1 }
        guard height >= 1, abs(height - frame.height) > 0.25 || frame.width < 1 else { return }
        setFrameSize(NSSize(width: max(frame.width, MenuStyle.width), height: height))
        // Handing the view back is what makes an open menu lay the row out again. `itemChanged` only resizes the window.
        item.view = nil
        item.view = self
    }

    /// `enclosingMenuItem` is nil until the menu has shown the view once.
    weak var menuItem: NSMenuItem?
}
