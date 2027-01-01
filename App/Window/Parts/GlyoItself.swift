import AppKit
import SwiftUI
import WindowLogic

/// Behind the gear: what's about Glyo and not about a mouse.
struct GlyoItself: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    @State private var opensAtLogin = LoginItem.isEnabled
    @State private var loginFailed = false
    @State private var looksByItself = Updater.checksAutomatically

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            line("Open Glyo at login", loginFailed ? "macOS didn’t take it. Look in System Settings, General, Login Items" : nil) {
                WindowSwitch(title: "Open Glyo at login", isOn: opensAtLogin) { on in
                    LoginItem.setEnabled(on)
                    opensAtLogin = LoginItem.isEnabled
                    loginFailed = opensAtLogin != on
                }
            }
            if Updater.isRunning {
                line("Look for updates by itself", "The only time Glyo goes online") {
                    WindowSwitch(title: "Look for updates by itself", isOn: looksByItself) { on in
                        Updater.checksAutomatically = on
                        looksByItself = Updater.checksAutomatically
                    }
                }
                line(Updater.waitingVersion.map { "Glyo \($0) is out, you have \(Self.version)" } ?? "You have \(Self.version)") {
                    PushButton(title: Updater.waitingVersion == nil ? "Check Now" : "Update…", height: 26) { model.closeList(); Updater.checkForUpdates() }
                }
            } else {
                line("You have \(Self.version)", "This copy doesn’t update itself. The one from Glyo’s page does") { EmptyView() }
            }
            line("Pause right away, anywhere", "Hold ⌥ while opening Glyo to start it paused") {
                Text(EmergencyHotKey.displayString).font(.window13Bold).foregroundStyle(theme.text)
                    .padding(.horizontal, 8).frame(height: 24).background(windowShape(6).fill(theme.tile))
            }
            .accessibilityElement(children: .combine)
            hair
            door("Save what’s different per app to a file…", isOn: !model.store.settings.profiles.isEmpty) { model.closeList(); model.save(model.store.settings.profiles, name: "Glyo per app") }
            door("Load it from a file…") { model.closeList(); model.load() }
            if !model.awayMice.isEmpty { door(AwayMouse.title(model.awayMice), leads: true) { model.toggle(.awayMice) } }
            hair
            door("Request a Feature…") { model.closeList(); model.app.giveFeedback(.feature) }
            door("Report a Problem…") { model.closeList(); model.app.giveFeedback(.problem) }
            door("Licenses", leads: true) { model.toggle(.licenses) }
        }
        .padding(8)
    }

    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "an unknown version" }

    private var hair: some View { WindowHair().padding(.horizontal, 8).padding(.vertical, 6) }

    private func line(_ title: String, _ detail: String? = nil, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.text)
                if let detail { Text(detail).font(.window12).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 4)
            control()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(minHeight: detail == nil ? 36 : 46)
    }

    private func door(_ title: String, isOn: Bool = true, leads: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(isOn ? theme.text : theme.offText)
                Spacer()
                if leads { Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.softText) }
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
        }
        .buttonStyle(Pressable(.row))
        .disabled(!isOn)
        .help(isOn ? "" : "Nothing is different in any app yet")
    }
}

/// What's kept for mice that aren't there. Only you can make it go.
struct AwayMice: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    /// More than these and the list scrolls.
    private static let most = 4

    private typealias Row = (mouse: AwayMouse, isForgotten: Bool)

    var body: some View {
        let all = AwayMouse.rows(model.awayShown, now: model.awayMice, in: model.store.settings), mice = all.map(\.mouse)
        let gone = all.filter { !$0.mouse.mayBeConnected }, elsewhere = all.filter(\.mouse.mayBeConnected)
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(AwayMouse.title(mice)).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.text)
                if mice.isEmpty || !gone.isEmpty {
                    text(mice.isEmpty ? "Nothing is saved for any." : "They may only be asleep or switched off. When one is back, Glyo uses what’s saved here. One with a cable or a receiver has to be in the same port.")
                }
            }
            .padding(.horizontal, 8)
            if mice.count > Self.most { ScrollView { groups(gone, elsewhere) }.frame(height: 280) } else { groups(gone, elsewhere) }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 14)
    }

    private func text(_ words: String) -> some View {
        Text(words).font(.window13).lineSpacing(2).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
    }

    private func groups(_ gone: [Row], _ elsewhere: [Row]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !gone.isEmpty { rows(gone) }
            if !elsewhere.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    if !gone.isEmpty { Text("Saved for another port").font(.window13Bold).foregroundStyle(theme.text) }
                    text("A mouse like this is connected, and may be the same one. Glyo knows it by its port or its Bluetooth channel. Back in the one it had, it uses what’s saved here.")
                }
                .padding(.horizontal, 8)
                .padding(.top, gone.isEmpty ? 0 : 6)
                rows(elsewhere)
            }
        }
    }

    private func rows(_ rows: [Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows, id: \.mouse.id) { row in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.mouse.name).font(.system(size: 13, weight: .medium)).foregroundStyle(row.isForgotten ? theme.softText : theme.text).lineLimit(1)
                        // As high as before, so the mouse below doesn't come up under the pointer.
                        Text(row.mouse.detail).font(.window12).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
                            .opacity(row.isForgotten ? 0 : 1)
                            .overlay(alignment: .topLeading) { if row.isForgotten { Text("Forgotten. Undo brings it back.").font(.window12).foregroundStyle(theme.softText) } }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(row.mouse.name), \(row.isForgotten ? "Forgotten. Undo brings it back." : row.mouse.detail)")
                    Spacer(minLength: 4)
                    PushButton(title: "Forget", height: 26) { model.forget(row.mouse) }
                        .accessibilityLabel("Forget \(row.mouse.called)")
                        .opacity(row.isForgotten ? 0 : 1)
                        .disabled(row.isForgotten)
                        .accessibilityHidden(row.isForgotten)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(minHeight: 50)
            }
        }
    }
}

/// The two files that ship inside Glyo.
struct Licenses: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Glyo \(GlyoItself.version)").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.text)
                Text("Free and open source, under the MIT License. Not affiliated with or endorsed by Logitech.").font(.window13).lineSpacing(2).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                PushButton(title: "Glyo’s License") { open("LICENSE", nil) }
                PushButton(title: "What It’s Made With") { open("THIRD_PARTY_NOTICES", "md") }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func open(_ name: String, _ type: String?) {
        model.closeList()
        if let url = Bundle.main.url(forResource: name, withExtension: type), NSWorkspace.shared.open(url) { return }
        model.problem = "The file couldn’t be opened. It’s also on Glyo’s page on GitHub."
    }
}

/// Before a file is loaded: what's in it, and what could do harm.
struct LoadQuestion: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        if let file = model.loading {
            if file.risky.isEmpty {
                PopupQuestion(title: file.question, text: file.replacing(in: model.store.settings),
                              yes: "Load It", no: "Cancel", action: { model.finishLoading(keepRisky: false) }, cancel: model.closeList)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text(file.question).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.text).fixedSize(horizontal: false, vertical: true)
                    Text(file.replacing(in: model.store.settings)).font(.window13).lineSpacing(2).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
                    Text("These run code or open things on your Mac. Only keep them if you trust whoever made this file.").font(.window13).lineSpacing(2).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(file.risky.enumerated()), id: \.offset) { Text($1).font(.window13).foregroundStyle(theme.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                    }
                    .frame(maxHeight: 160)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(windowShape(8).fill(theme.tile))
                    HStack(spacing: 8) {
                        PushButton(title: "Load Without Them", isMain: true) { model.finishLoading(keepRisky: false) }
                        PushButton(title: "Load Everything") { model.finishLoading(keepRisky: true) }
                        PushButton(title: "Cancel", action: model.closeList)
                    }
                }
                .padding(16)
            }
        }
    }
}
