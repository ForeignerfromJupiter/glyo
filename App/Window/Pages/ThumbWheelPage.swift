import AppKit
import GlyoModel
import SwiftUI
import WindowLogic

/// The small wheel on the side: turning it, resting on it, and what it does in a video.
struct ThumbWheelPage: View {
    @Environment(WindowModel.self) private var model
    let part: MousePart

    var body: some View {
        let words = model.thumbWords, rest = part.buttons.first?.number
        PageColumn(title: part.name, detail: "The small wheel on the side.", gap: 16) {
            VStack(alignment: .leading, spacing: 8) {
                GroupHeading(title: "Turning it", place: .everyApp)
                WindowBox {
                    JobButton(row: .init(way: .scroll, how: "Turn it", what: words.turning, byGlyo: words.hasJob, action: nil, place: nil),
                              symbol: "arrow.left.and.right", own: model.scope.ownsThumbWheel) { model.show(.turnThumb) }
                }
                if let rest { resting(rest) }
                if let note = model.mouseNote(.thumbWheel) { KeptNote(note: note) } else if let note = model.scope.thumbNote { OwnNote(note: note, thing: .thumbWheel) }
                if let rest, let note = model.mouseNote(.button(rest), button: "resting on the thumb wheel") { KeptNote(note: note) } else if let rest, let note = model.scope.restingNote(button: rest) { OwnNote(note: note, thing: .button(rest), name: "Resting on the thumb wheel") }
            }
            VStack(alignment: .leading, spacing: 4) {
                GroupHeading(title: "In a video", place: .everyMouse)
                SentenceView(sentence: words.inAVideo)
                if words.skipsInVideos, model.scope.isEvery { BrowserPermissions() }
            }
            VStack(alignment: .leading, spacing: 4) {
                GroupHeading(title: "Which way", place: .thisMouse)
                SentenceView(sentence: words.whichWay)
            }
            NotHere(places: [.everyMouse, .thisMouse])
        }
    }

    @ViewBuilder
    private func resting(_ n: Int) -> some View {
        if let layer = model.seen.binding(for: n).wheelLayer {
            WindowBox {
                JobButton(row: .init(way: .scroll, how: "Rest your thumb on it and turn the big wheel", what: PartSummary.turning(layer), byGlyo: true, action: nil, place: nil),
                          symbol: "hand.point.up.left", own: model.scope.owns(button: n, .scroll)) { model.show(.scroll(n)) }
            }
        } else {
            DashedJob(icon: "hand.point.up.left", title: "Rest your thumb on it and turn the big wheel", detail: "Give it a job: zoom, volume, brightness, tabs, undo") { model.show(.scroll(n)) }
        }
    }
}

/// What turning it does.
struct TurnThumbPage: View {
    @Environment(WindowModel.self) private var model
    var body: some View {
        PageColumn(back: (model.backTitle, model.back), title: "Turn the thumb wheel", detail: model.scope.isEvery ? "What it does in every app." : "What it does \(model.scope.inPlace).") {
            ChoiceBox(options: model.thumbWords.turnOptions) { i in model.chooseThumb(i.flatMap { ThumbWords.turns[$0] }) }
        }
    }
}

/// Which page is open is something macOS only lets Glyo see once it's allowed for that browser. Shown for each open
/// browser where it's missing.
struct BrowserPermissions: View {
    @Environment(\.windowTheme) private var theme
    @State private var asking: Set<String> = []
    /// Goes up when the answer may have changed, so the list is made again.
    @State private var round = 0

    #if DEBUG
    /// For pictures: as if no browser had been asked yet, or all had said no.
    static var pretend: BrowserTabs.Permission?
    #endif

    private struct Browser: Identifiable { let id: String, name: String, icon: NSImage?, isDenied: Bool }

    private var missing: [Browser] {
        _ = round
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard let id = app.bundleIdentifier, BrowserTabs.supports(id) else { return nil }
            #if DEBUG
            let permission = Self.pretend ?? BrowserTabs.permission(id)
            #else
            let permission = BrowserTabs.permission(id)
            #endif
            guard permission != .granted else { return nil }
            return Browser(id: id, name: app.localizedName ?? "the browser", icon: app.icon, isDenied: permission == .denied)
        }
    }

    var body: some View {
        VStack(spacing: 8) { ForEach(missing) { card($0) } }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in round += 1 }
    }

    private func card(_ browser: Browser) -> some View {
        HStack(spacing: 11) {
            if let icon = browser.icon { Image(nsImage: icon).resizable().frame(width: 30, height: 30).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(browser.isDenied ? "Glyo may not see which page is open in \(browser.name)" : "Let Glyo see which page is open in \(browser.name)")
                    .font(.window13Bold).foregroundStyle(theme.text)
                Text(browser.isDenied ? "Without it, Glyo goes by the page’s title. You can allow it in System Settings, under Automation." : "Then it skips only on pages with a video.")
                    .font(.window12).foregroundStyle(theme.softText)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if browser.isDenied {
                PushButton(title: "Open Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") { NSWorkspace.shared.open(url) }
                }
            } else {
                PushButton(title: asking.contains(browser.id) ? "Asking…" : "Allow…") { allow(browser.id) }.disabled(asking.contains(browser.id))
            }
        }
        .padding(13)
        .background(windowShape(11).fill(theme.softFill))
    }

    private func allow(_ id: String) {
        asking.insert(id)
        BrowserTabs.requestPermission(id) { _ in
            asking.remove(id)
            round += 1
            (NSApp.delegate as? AppDelegate)?.mediaContext.refresh()
        }
    }
}
