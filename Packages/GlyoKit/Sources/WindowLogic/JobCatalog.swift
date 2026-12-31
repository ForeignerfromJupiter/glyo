import Foundation
import GlyoModel

/// The groups at the end of the list of jobs. Each opens a page of its own.
public enum JobGroup: String, CaseIterable, Sendable {
    case windows, sound, keys, menu, mouse, more

    public var title: String {
        switch self {
        case .windows: "Windows, tabs and editing"
        case .sound: "Music, sound and screen"
        case .keys: "Keyboard shortcut…"
        case .menu: "A command from an app’s menu…"
        case .mouse: "Mouse clicks and wheel"
        case .more: "Website, shortcut or script…"
        }
    }

    public var symbol: String {
        switch self {
        case .windows: "macwindow.on.rectangle"
        case .sound: "playpause"
        case .keys: "keyboard"
        case .menu: "filemenu.and.selection"
        case .mouse: "computermouse"
        case .more: "link"
        }
    }
}

/// Everything a button or a bubble can do, in the order the window lists it.
public enum JobCatalog {
    public struct App: Equatable, Hashable, Sendable {
        public var name: String, path: String
        public init(name: String, path: String) { self.name = name; self.path = path }
    }

    public struct Section: Equatable, Sendable {
        public var title: String?
        public var actions: [GlyoAction]
    }

    public static let mostUsed: [GlyoAction] = [.system(.missionControl), .actionRing, .system(.spotlight), .system(.screenshot), .system(.copy),
                                                .system(.paste), .system(.newTab), .system(.lastApp)]

    /// Only what's a click away. A shortcut, a menu command or a website has to be typed first, so those groups have none.
    /// - Parameters:
    ///   - wheelSwitch: this mouse's wheel can spin free.
    ///   - sensorSteps: this mouse's sensor speed can be changed.
    public static func sections(_ group: JobGroup, wheelSwitch: Bool, sensorSteps: Bool) -> [Section] {
        switch group {
        case .windows:
            return [("Desktop", .desktop), ("Tabs and windows", .windows), ("Editing", .editing), ("Tools", SystemAction.Group.tools)].map { title, group in
                Section(title: title, actions: SystemAction.allCases.filter { $0.group == group }.map { .system($0) })
            }
        case .sound:
            return [Section(title: "Music", actions: [.media(.playPause), .media(.next), .media(.previous)]),
                    Section(title: "Sound", actions: [.media(.volumeUp), .media(.volumeDown), .media(.mute)]),
                    Section(title: "Screen", actions: [.media(.brightnessUp), .media(.brightnessDown)])]
        case .mouse:
            let own: [GlyoAction] = (wheelSwitch ? [.logitech(.toggleWheelMode)] : []) + (sensorSteps ? [.logitech(.nextDPI)] : [])
            return [Section(title: "Clicks", actions: MouseAction.allCases.map { .mouse($0) })] + (own.isEmpty ? [] : [Section(title: "The mouse itself", actions: own)])
        case .keys, .menu, .more: return []
        }
    }

    /// How it's listed: "Open the ring".
    public static func title(_ action: GlyoAction) -> String { action == .actionRing ? "Open the ring" : ButtonJobs.name(action) }

    /// What someone types, matched with names first and then with what each one does.
    public static func find(_ text: String, apps: [App], wheelSwitch: Bool, sensorSteps: Bool) -> [GlyoAction] {
        let query = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return [] }
        let actions = [.actionRing] + JobGroup.allCases.flatMap { sections($0, wheelSwitch: wheelSwitch, sensorSteps: sensorSteps) }.flatMap(\.actions)
        func rank(_ name: String, _ detail: String) -> Int? {
            let name = name.lowercased()
            if name.hasPrefix(query) { return 0 }
            if name.split(separator: " ").contains(where: { $0.hasPrefix(query) }) { return 1 }
            if name.contains(query) { return 2 }
            return query.count > 2 && detail.lowercased().contains(query) ? 3 : nil
        }
        var found: [(rank: Int, action: GlyoAction)] = []
        for app in apps { if let r = rank(app.name, "") { found.append((r, .openApp(path: app.path))) } }
        for action in actions {
            let detail = if case let .system(a) = action { a.detail } else { "" }
            if let r = rank(title(action), detail) { found.append((r, action)) }
        }
        // Same rank: the order they came in.
        return found.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element.action)
    }
}

extension ButtonJobs {
    /// What an action does, as the end of a sentence: "Forward now opens Slack".
    public static func does(_ action: GlyoAction) -> String {
        switch action {
        case let .keyboardShortcut(s): return "presses \(s.displayString)"
        case let .openApp(path): return path.isEmpty ? "opens an app" : "opens \(appName(path))"
        case let .openURL(url): return "opens \(url)"
        case let .appleShortcut(name): return "runs “\(name)”"
        case .appleScript: return "runs your script"
        case .shellCommand: return "runs your command"
        case .logitech(.toggleWheelMode): return "switches clicks and free spin"
        case .logitech(.nextDPI): return "goes to the next sensor speed"
        case .actionRing: return "opens the ring"
        case let .menuCommand(c): return "chooses \(c.path.last ?? "a menu command")"
        case let .mouse(m): return switch m { case .middleClick: "middle-clicks"; case .back: "goes back"; case .forward: "goes forward" }
        case let .media(m):
            return switch m {
            case .playPause: "plays and pauses"
            case .next: "skips to the next track"
            case .previous: "goes back one track"
            case .volumeUp: "turns the volume up"
            case .volumeDown: "turns the volume down"
            case .mute: "mutes the sound"
            case .brightnessUp: "makes the screen brighter"
            case .brightnessDown: "makes the screen darker"
            }
        case let .system(a):
            return switch a {
            case .missionControl: "opens Mission Control"
            case .appExpose: "shows this app’s windows"
            case .launchpad: "shows all apps"
            case .showDesktop: "shows the desktop"
            case .spaceLeft: "goes to the desktop on the left"
            case .spaceRight: "goes to the desktop on the right"
            case .lookUp: "defines the word under the pointer"
            case .screenshot: "takes a picture of an area"
            case .siri: "opens Siri"
            case .spotlight: "searches the Mac"
            case .copy: "copies"
            case .paste: "pastes"
            case .cut: "cuts"
            case .undo: "undoes the last step"
            case .redo: "redoes the last step"
            case .newTab: "opens a new tab"
            case .closeTab: "closes the tab"
            case .reopenTab: "reopens the closed tab"
            case .minimize: "minimizes the window"
            case .fullScreen: "goes full screen"
            case .lastApp: "goes to the last app"
            case .screenshotTools: "opens the screenshot tools"
            case .emoji: "opens the emoji list"
            case .lockScreen: "locks the screen"
            }
        }
    }

    static func appName(_ path: String) -> String { path.split(separator: "/").last.map { $0.replacingOccurrences(of: ".app", with: "") } ?? "app" }
}
