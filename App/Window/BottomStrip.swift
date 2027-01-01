import DeviceKit
import Profiles
import SwiftUI
import WindowLogic

/// Always says where a change works.
struct BottomStrip: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            if let setup = model.setup {
                hint("Buttons do nothing else while you do this")
                Spacer(minLength: 0)
                PushButton(title: "Do This Later", height: 32) { model.endSetup(decline: true) }
                PushButton(title: "Done", isMain: true, height: 32, action: model.finishSetup).disabled(setup.flow?.freeLearn == true ? setup.flow?.prompts.isEmpty != false : setup.flow?.isComplete != true)
            } else if [.check, .numbers, .record].contains(model.page) {
                only(.thisMouse, everywhere: false)
                Spacer(minLength: 0)
                hint("Nothing here is sent")
            } else if model.homeState == .off {
                hint(model.stillWorksOn)
                Spacer(minLength: 0)
            } else if model.mice.isEmpty {
                hint(alone ?? "")
                Spacer(minLength: 0)
                hint("Trackpads and Apple mice already scroll well, so Glyo doesn’t touch them")
            } else {
                if let place = model.place { only(place) } else { apps }
                Spacer(minLength: 0)
                if showsActions, model.place == nil { PlaceActions() } else {
                    // With long names there's no room, and half a hint is worse than none.
                    ViewThatFits(in: .horizontal) { hint(hintText).fixedSize(); Color.clear.frame(width: 0, height: 0) }
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(width: model.width, height: WindowSize.foot)
        .background(theme.base)
        .overlay(alignment: .top) { Rectangle().fill(theme.hair).frame(height: 1) }
        // It says where you are, so it's never halfway.
        .transaction { $0.animation = nil }
    }

    private func hint(_ text: String) -> some View { Text(text).font(.window13).foregroundStyle(theme.softText) }

    private var hintText: String {
        if let state = model.homeState { return state == .permission ? "Nothing is recorded or sent" : "" }
        if model.isHome { return model.out == nil ? "Click a part, or press it on your mouse" : "Click a part" }
        if model.hasList { return "" }
        if model.part?.isLocked == true { return "" }
        switch model.page {
        case .pick(_, .keys), .pick(_, .more), .ringJobs(_, .keys), .ringJobs(_, .more): return ""
        case .pick, .scroll, .turnThumb, .ringApps, .ringJobs, .ringFills: return "Click one and it works right away"
        case .tryPage where model.tryKind == .compare: return model.trial?.result == nil ? "Which is which shows after you keep one" : "Changes work right away"
        case .tryPage: return ""
        case .search: return "Type it the way you’d say it"
        case .partner: return "Pick the other button first"
        default: break
        }
        return model.out == nil ? "Changes work right away" : "You can still change things here"
    }

    private var alone: String? { model.leftAlone }

    /// Two long names, both with something to say, need more than there is.
    private var apps: some View {
        ViewThatFits(in: .horizontal) { apps(isTight: false); apps(isTight: true) }.layoutPriority(1)
    }

    private func apps(isTight: Bool) -> some View {
        HStack(spacing: 8) {
            hint(lead).fixedSize().padding(.trailing, 4)
            PlacesRow(isTight: isTight)
        }
        .fixedSize()
    }

    /// Where you see all of a place, or one of its parts. Deeper in, the hint is worth more.
    private var showsActions: Bool { !model.scope.isEvery && !model.isDeeper && (model.scope.kind != .device || model.scope.profile != nil) }

    /// On a page with things for one mouse too, it says which of them an app can have for itself.
    private var lead: String {
        switch (model.open, model.page) {
        case (_, .wheelMore), (.thumbWheel, .part): "First part works in"
        case (.behindWheel, .part): "Its jobs work in"
        default: "Works in"
        }
    }

    private func only(_ place: WindowPlace, everywhere: Bool = true) -> some View {
        HStack(spacing: 8) {
            hint("Works on").padding(.trailing, 4)
            HStack(spacing: 7) {
                Image(systemName: place == .everyMouse ? "globe" : "computermouse.fill").font(.system(size: 13)).foregroundStyle(theme.softText).accessibilityHidden(true)
                Text(place == .everyMouse ? "Every mouse, in every app" : "Only the \(model.mouseName)\(everywhere ? ", in every app" : "")").font(.window13Bold).foregroundStyle(theme.text).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .overlay(Capsule(style: .circular).strokeBorder(theme.edge, lineWidth: 1))
        }
        .accessibilityElement(children: .combine)
    }
}

extension WindowModel {
    /// "Left alone: Built-in Trackpad". Nil when there's nothing Glyo leaves alone.
    /// Turned off, and still on because it's alone.
    var onForNow: String? {
        guard out == nil, let device, MouseSwitch(devices: devices, store: store).onForNow.contains(device.id) else { return nil }
        return DeviceLines.onForNowText
    }

    var leftAlone: String? {
        let names = devices.devices.filter(\.isUntouched).map { $0.connection == .builtIn ? "Built-in Trackpad" : store.displayName($0) }
        return names.isEmpty ? nil : "Left alone: " + names.joined(separator: ", ")
    }
}
