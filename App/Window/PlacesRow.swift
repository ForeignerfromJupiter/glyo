import AppKit
import DeviceKit
import GlyoModel
import Profiles
import SwiftUI
import WindowLogic

/// The places a change can work in, at the bottom: every app, then the apps and displays with changes of their own.
struct PlacesRow: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    /// Says one thing beside a name instead of two.
    let isTight: Bool

    var body: some View {
        let places = model.places, picked = places.firstIndex { .profile($0.id) == model.target }
        let row = PlaceRow(count: places.count, picked: picked)
        HStack(spacing: 8) {
            chip(isPicked: picked == nil, label: "Every app") { model.pick(.every) } content: { isPicked in
                HStack(spacing: 7) { if isPicked { Tick() }; Text("Every app").font(.window13Bold).foregroundStyle(isPicked ? theme.onAction : theme.text) }.padding(.horizontal, 12)
            }
            ForEach(row.shown, id: \.self) { i in place(places[i], isPicked: i == picked, isNamed: row.namesAll || i == picked) }
            if !row.hidden.isEmpty {
                opens(.morePlaces, label: "\(row.hidden.count) more places") {
                    Text("\(row.hidden.count) more").font(.window13Bold).foregroundStyle(theme.text)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.softText)
                }
            }
            let isShort = places.count > 2 || model.canPickMouse
            opens(.addPlace, label: "Add an app or display") {
                Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.text)
                if !isShort { Text("App or display").font(.window13Bold).foregroundStyle(theme.text) }
            }
            .help("Something different in one app, or on one display")
            if model.canPickMouse { mice }
        }
    }

    @ViewBuilder
    private var mice: some View {
        Text("on").font(.window13).foregroundStyle(theme.softText).padding(.leading, 4)
        if model.scope.isEvery || model.scope.kind == .device {
            opens(.whichMice, label: model.whichMice) {
                Image(systemName: "computermouse").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.text)
                // A name can have 60 letters.
                Text(model.whichMice).font(.window13Bold).foregroundStyle(theme.text).lineLimit(1).truncationMode(.middle).frame(maxWidth: 230).fixedSize()
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.softText)
            }
            .help(model.scope.kind == .device ? model.whichMice : "")
        } else {
            // One app and one mouse at once isn't possible, so with an app picked this is only said.
            Text(model.allMice).font(.window13).foregroundStyle(theme.softText)
        }
    }

    private func place(_ profile: Profile, isPicked: Bool, isNamed: Bool) -> some View {
        let scope = Scope(model.store.settings, .profile(profile.id)), use = model.use(of: scope), detail = isTight ? use.tightChip : use.chip
        return chip(isPicked: isPicked, label: use.spoken(profile.name)) { model.pick(.profile(profile.id)) } content: { isPicked in
            HStack(spacing: 8) {
                if isPicked { Tick() }
                PlaceIcon(scope: scope, size: 18, ink: isPicked ? theme.onAction : nil).opacity(scope.isOff && !isPicked ? 0.55 : 1)
                    // Without a name there's only room for a dot. Its words come when you rest on it.
                    .overlay(alignment: .bottomTrailing) { if use.isNow, !isNamed { NowDot().offset(x: 3, y: 2) } }
                if isNamed {
                    Text(profile.name).font(.window13Bold).foregroundStyle(isPicked ? theme.onAction : theme.text).lineLimit(1).frame(maxWidth: 170).fixedSize()
                    if let detail { Text(detail).font(.window12).monospacedDigit().foregroundStyle(isPicked ? theme.onActionSoft : theme.softText).fixedSize() }
                }
            }
            .padding(.horizontal, isNamed ? 11 : 8)
        }
        .help(isNamed ? "" : use.spoken(profile.name))
    }

    private func chip(isPicked: Bool, label: String, action: @escaping () -> Void, @ViewBuilder content: (Bool) -> some View) -> some View {
        Button(action: action) { content(isPicked).frame(height: 34) }
            .buttonStyle(Pressable(isPicked ? .picked : .quiet, radius: 17))
            .accessibilityLabel(label)
            .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private func opens(_ popup: WindowModel.Popup, label: String, @ViewBuilder content: () -> some View) -> some View {
        Button { model.toggle(popup) } label: { HStack(spacing: 7) { content() }.padding(.horizontal, 11).frame(height: 34) }
            .buttonStyle(Pressable(.quiet, radius: 17))
            .accessibilityLabel(label)
            .anchorPreference(key: PopupFrameKey.self, value: .bounds) { model.popup == popup ? $0 : nil }
    }
}

/// On the icon of the app in front.
private struct NowDot: View {
    @Environment(\.windowTheme) private var theme
    var body: some View { Circle().fill(theme.action).frame(width: 7, height: 7).overlay(Circle().strokeBorder(theme.dotSmallEdge ?? .clear, lineWidth: 1)) }
}

/// What you can do with the place that's picked: turn Glyo off there, forget it, or keep it in a file.
struct PlaceActions: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        let scope = model.scope
        HStack(spacing: 8) {
            // One mouse is turned off and on as a whole (`MouseSwitch`), so there's only one way to do that.
            if scope.kind != .device {
                PushButton(title: scope.isOff ? "Turn Glyo On Here" : "Turn Glyo Off Here", isMain: scope.isOff, height: 32) { model.make(scope.turningOff(!scope.isOff)) }
            }
            if scope.profile != nil {
                Button { model.toggle(.placeMenu) } label: {
                    Image(systemName: "ellipsis").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.text).frame(width: 34, height: 34)
                }
                .buttonStyle(Pressable(.quiet, radius: 17))
                .accessibilityLabel("More about \(scope.name)")
                .anchorPreference(key: PopupFrameKey.self, value: .bounds) { [.placeMenu, .forget].contains(model.popup) ? $0 : nil }
            }
        }
    }
}

/// One line of a list that floats over the window.
struct PopupRow: Identifiable {
    enum Icon { case app(String), symbol(String) }
    let id: Int
    var title: String
    var detail = ""
    var icon: Icon?
    var isOn = false
    /// The first line of a group says what the group is.
    var heading: String?
    let action: () -> Void

    var height: Double { detail.isEmpty ? 34 : 48 }
}

/// A list of things to pick, like the list of a word.
struct PopupList: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let rows: [PopupRow]

    static let most = 440.0
    static func height(_ rows: [PopupRow]) -> Double {
        min(20 + rows.map { $0.height + 2 + ($0.heading == nil ? 0 : 28) }.reduce(0, +), most)
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) { ForEach(rows) { line($0) } }.padding(10)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: model.litOption) { _, lit in if let lit { reader.scrollTo(lit) } }
        }
        .frame(height: Self.height(rows))
    }

    @ViewBuilder
    private func line(_ row: PopupRow) -> some View {
        if let heading = row.heading {
            Text(heading).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.softText).padding(.leading, 10).frame(height: 26, alignment: .bottomLeading).accessibilityAddTraits(.isHeader)
        }
        Button(action: row.action) {
            HStack(spacing: 10) {
                switch row.icon {
                case let .app(path): AppIcon(path: path, size: 20)
                case let .symbol(name): Image(systemName: name).font(.system(size: 13)).foregroundStyle(row.isOn ? theme.onAction : theme.softText).frame(width: 20).accessibilityHidden(true)
                case nil: EmptyView()
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.title).font(.system(size: 13, weight: row.isOn ? .semibold : .medium)).foregroundStyle(row.isOn ? theme.onAction : theme.text)
                    if !row.detail.isEmpty { Text(row.detail).font(.window12).foregroundStyle(row.isOn ? theme.onActionSoft : theme.softText) }
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                if row.isOn { Tick() }
            }
            .padding(.horizontal, 10)
            .frame(height: row.height)
            .overlay { if model.litOption == row.id { windowShape(11).strokeBorder(theme.focus, lineWidth: 2).padding(-3) } }
        }
        .buttonStyle(Pressable(row.isOn ? .picked : .row))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(row.isOn ? .isSelected : [])
        .id(row.id)
    }
}

/// A question with what it does, a yes and a way out.
struct PopupQuestion: View {
    @Environment(\.windowTheme) private var theme
    let title: String, text: String, yes: String, no: String
    let action: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.text).fixedSize(horizontal: false, vertical: true)
                Text(text).font(.window13).lineSpacing(2).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                PushButton(title: yes, isMain: true, action: action)
                PushButton(title: no, action: cancel)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension WindowModel {
    /// Apps first, then displays, in the order they were added.
    var places: [Profile] { [.app, .display].flatMap { kind in store.settings.profiles.filter { $0.match.kind == kind } } }

    /// In use now: the app in front, as long as Glyo works. While this window has the keyboard that's Glyo, so none is.
    func use(of place: Scope) -> PlaceUse {
        PlaceUse(isOff: place.isOff, changes: place.changes, isNow: runtime.status == .active && place.profile.map { runtime.activeProfileIDs.contains($0.id) } == true)
    }

    /// With one mouse there's nothing to choose, unless it has something of its own from another time.
    var canPickMouse: Bool { mice.count > 1 || (device != nil && store.settings.profiles.contains { $0.match.kind == .device && $0.match.matches(device?.id) }) }
    var allMice: String { mice.count == 2 ? "both mice" : "every mouse" }
    var whichMice: String { scope.kind == .device ? "only the \(scope.name)" : allMice }

    func pickOnlyThisMouse() { if let device { pick(target(of: device)) } }

    private func target(of mouse: PointingDevice) -> Scope.Target { .mouse(mouse.id, name: store.displayName(mouse)) }

    private func add(_ match: ProfileMatch, name: String) {
        closeList()
        guard let new = Scope.adding(match, name: name, to: store.settings) else { return }
        make(new.change)
        pick(.profile(new.id))
    }

    /// The lines of a list that floats over the window. Empty for what isn't a list.
    func rows(of popup: Popup) -> [PopupRow] {
        var rows: [PopupRow] = []
        func row(_ title: String, _ detail: String = "", _ icon: PopupRow.Icon? = nil, isOn: Bool = false, heading: String? = nil, action: @escaping () -> Void) {
            rows.append(PopupRow(id: rows.count, title: title, detail: detail, icon: icon, isOn: isOn, heading: heading, action: action))
        }
        switch popup {
        case .addPlace:
            let open = NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
                .compactMap { app in app.bundleIdentifier.flatMap { id in app.bundleURL.map { (id: id, name: app.localizedName ?? "App", path: $0.path) } } }
                .filter { app in !store.settings.profiles.contains { $0.match.kind == .app && $0.match.matches(app.id) } }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            for (i, app) in open.enumerated() { row(app.name, "", .app(app.path), heading: i == 0 ? "Open now" : nil) { [weak self] in self?.add(.app(app.id), name: app.name) } }
            row("Another App…", "", .symbol("ellipsis.circle")) { [weak self] in
                self?.closeList()
                guard let path = AppList.choose(button: "Add") else { return }
                guard let id = Bundle(path: path)?.bundleIdentifier else { self?.problem = "Glyo can’t tell which app that is, so it can’t be different there."; return }
                let name = FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
                // Already there: then it's what you want to see.
                if let old = self?.places.first(where: { $0.match.kind == .app && $0.match.matches(id) }) { self?.pick(.profile(old.id)) } else { self?.add(.app(id), name: name) }
            }
            let displays = DisplayList.current().filter { d in !store.settings.profiles.contains { $0.match.kind == .display && $0.match.matches(d.id) } }
            for (i, d) in displays.enumerated() { row(d.name, "", .symbol("display"), heading: i == 0 ? "Displays" : nil) { [weak self] in self?.add(.display(d.id), name: d.name) } }
        case .morePlaces:
            let all = places, picked = all.firstIndex { .profile($0.id) == target }
            for i in PlaceRow(count: all.count, picked: picked).hidden {
                let scope = Scope(store.settings, .profile(all[i].id)), path = scope.appID.flatMap(PlaceIcon.path)
                row(all[i].name, use(of: scope).inList,
                    path.map { .app($0) } ?? .symbol(scope.kind == .display ? "display" : "app.dashed")) { [weak self] in self?.pick(.profile(all[i].id)) }
            }
        case .moreMice:
            let lines = Dictionary(app.deviceLines().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), off = MouseSwitch(devices: devices, store: store).offNow
            for mouse in mice {
                let battery = lines[mouse.id]?.battery
                row(store.displayName(mouse), off.contains(mouse.id) ? "Glyo is off" : !mouse.isOnline ? "Off or asleep" : battery.map { $0.isLow ? "Battery low, \($0.text)" : $0.text } ?? "",
                    .symbol("computermouse.fill"), isOn: mouse.id == device?.id) { [weak self] in
                    self?.closeList()
                    self?.pick(device: mouse.id)
                }
            }
        case .whichMice:
            row(mice.count == 2 ? "Both mice" : "Every mouse", "Also mice you connect later", isOn: scope.kind != .device) { [weak self] in self?.pick(.every) }
            for mouse in mice {
                let target = target(of: mouse), changes = Scope(store.settings, target).changes
                row("Only the \(store.displayName(mouse))", changes == 0 ? "In every app" : "In every app, \(changes) change\(changes == 1 ? "" : "s")", isOn: scope.kind == .device && mouse.id == device?.id) { [weak self] in
                    self?.pick(device: mouse.id)
                    self?.pick(target)
                }
            }
        case .placeMenu:
            guard let profile = scope.profile else { break }
            row("Save What’s Different to a File…", "To use on another Mac, or to keep", .symbol("square.and.arrow.up")) { [weak self] in
                self?.closeList()
                self?.save([profile], name: profile.name)
            }
            if scope.forgetting() != nil { row("Forget \(scope.keeperName)’s Changes…", "It’s like every \(scope.per) then\(profile.glyoOff && scope.kind == .device ? ", and still off" : "")", .symbol("arrow.uturn.backward")) { [weak self] in self?.toggle(.forget) } }
        default: break
        }
        return rows
    }

    var forgetText: String {
        let isOff = scope.kind == .device && scope.profile?.glyoOff == true
        return "Everything works there as in every \(scope.per) again\(isOff ? ", and Glyo stays off for it" : ""). Undo brings it back."
    }

    func forgetPlace() {
        let change = scope.forgetting()
        pick(.every)
        make(change)
    }
}
