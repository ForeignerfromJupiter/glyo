import AppKit
import GlyoModel
import SwiftUI
import WindowLogic

/// The sign of the place that's picked: the app's own icon, a display or a mouse.
struct PlaceIcon: View {
    @Environment(\.windowTheme) private var theme
    let scope: Scope
    var size = 18.0
    /// On an orange button.
    var ink: Color?

    var body: some View {
        Group {
            if let id = scope.appID, let path = Self.path(id) {
                AppIcon(path: path, size: size)
            } else {
                Image(systemName: scope.kind == .display ? "display" : scope.kind == .device ? "computermouse.fill" : "app.dashed")
                    .font(.system(size: size * 0.62, weight: .semibold))
                    .foregroundStyle(ink ?? theme.text)
                    .frame(width: size, height: size)
                    .background { if ink == nil { windowShape(size * 0.27).fill(theme.tile) } }
            }
        }
        .accessibilityHidden(true)
    }

    private static var paths: [String: String] = [:]
    /// Nil when the app isn't on this Mac any more.
    static func path(_ bundleID: String) -> String? {
        if let known = paths[bundleID] { return known }
        let path = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.path
        paths[bundleID] = path
        return path
    }
}

/// Glyo keeps a whole button, or all of scrolling, apart for an app. This says so, and how to undo it.
struct OwnNote: View {
    @Environment(WindowModel.self) private var model
    let note: Scope.Note
    let thing: Scope.Thing
    var name: String?
    /// One line, where the page is nearly full.
    var isShort = false

    var body: some View {
        // Some things are kept by being in a list with something else. Then there's nothing to put back here.
        let again = model.scope.sameAgain(thing, button: name)
        NoteTile(note: note, isShort: isShort, icon: "arrow.uturn.backward", title: again == nil ? nil : model.scope.sameAgainTitle) { model.make(again) }
    }
}

/// The mouse in the picture has settings of its own, so what this page shows and changes isn't what it does.
struct KeptNote: View {
    @Environment(WindowModel.self) private var model
    let note: Scope.Note
    var isShort = false

    var body: some View {
        NoteTile(note: note, isShort: isShort, icon: nil, title: "Only the \(model.mouseName)", action: model.pickOnlyThisMouse)
    }
}

/// Grey, with the way on.
private struct NoteTile: View {
    @Environment(\.windowTheme) private var theme
    let note: Scope.Note
    let isShort: Bool
    let icon: String?
    let title: String?
    let action: () -> Void

    var body: some View {
        let layout = isShort ? AnyLayout(HStackLayout(spacing: 9)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(note.title).font(.window13Bold).foregroundStyle(theme.text)
                if !isShort { Text(note.text).font(.window13).lineSpacing(2).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true) }
            }
            .help(isShort ? note.text : "")
            if isShort { Spacer(minLength: 0) }
            if let title {
                Button(action: action) {
                    HStack(spacing: 6) {
                        if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
                        Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    }
                    .foregroundStyle(theme.text).padding(.horizontal, 12).frame(height: 28)
                }
                .buttonStyle(Pressable(.tile))
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, isShort ? 7 : 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(windowShape(11).fill(theme.tile))
    }
}

/// Under the groups that are the same everywhere, while an app is picked: one button to where they can be changed.
struct NotHere: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    /// Of every group on the page.
    let places: [WindowPlace]
    /// Beside answers of the search, the parts of a page mean nothing.
    var isMixed = false

    var body: some View {
        let scope = model.scope, count = places.count { !scope.canChange($0) }
        if count > 0 {
            HStack(spacing: 10) {
                Text(isMixed ? "\(count == 1 ? "One of these" : "\(count) of these") can’t be different \(scope.inPlace)." : places.count == 1 ? "How it turns can’t be different \(scope.inPlace)." : count == 1 ? "This can’t be different \(scope.inPlace)." : "The last two parts can’t be different \(scope.inPlace).")
                    .font(.window13).foregroundStyle(theme.softText).lineLimit(2)
                Spacer(minLength: 4)
                PushButton(title: "Change \(count == 1 ? "It" : "Them") for Every \(scope.per.capitalized)") { model.pick(.every) }
            }
        }
    }
}

extension WindowModel {
    /// What a filled or a hollow sign says out loud.
    func meaning(_ isFilled: Bool) -> String {
        scope.isEvery ? (isFilled ? "Glyo does it" : "As the mouse came") : isFilled ? scope.onlyHere : scope.sameAs
    }
}
