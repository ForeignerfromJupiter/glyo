import SwiftUI
import WindowLogic

/// Always says where a change works.
struct BottomStrip: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            if model.mice.isEmpty {
                hint(alone ?? "")
                Spacer(minLength: 0)
                hint("Trackpads and Apple mice already scroll well, so Glyo doesn’t touch them")
            } else {
                if let place = model.place { only(place) } else { apps }
                Spacer(minLength: 0)
                hint(hintText)
            }
        }
        .padding(.horizontal, 20)
        .frame(width: WindowSize.window.width, height: WindowSize.foot)
        .background(theme.base)
        .overlay(alignment: .top) { Rectangle().fill(theme.hair).frame(height: 1) }
        // It says where you are, so it's never halfway.
        .transaction { $0.animation = nil }
    }

    private func hint(_ text: String) -> some View { Text(text).font(.window13).foregroundStyle(theme.softText) }

    private var hintText: String {
        if model.isHome { return model.out == nil ? "Click a part, or press it on your mouse" : "Click a part" }
        if model.hasList { return "" }
        if model.part?.isLocked == true { return "" }
        switch model.page {
        case .pick(_, .keys), .pick(_, .more), .ringJobs(_, .keys), .ringJobs(_, .more): return ""
        case .pick, .scroll, .turnThumb, .ringApps, .ringJobs, .ringFills: return "Click one and it works right away"
        case .partner: return "Pick the other button first"
        default: break
        }
        return model.out == nil ? "Changes work right away" : "You can still change things here"
    }

    private var alone: String? { model.leftAlone }

    private var apps: some View {
        HStack(spacing: 8) {
            hint(lead).fixedSize().padding(.trailing, 4)
            HStack(spacing: 7) { Tick(); Text("Every app").font(.window13Bold).foregroundStyle(theme.onAction) }
                .padding(.horizontal, 12).frame(height: 34).background(Capsule().fill(theme.action))
                .overlay { if let edge = theme.actionEdge { Capsule().strokeBorder(edge, lineWidth: 1) } }
            // Comes with a later part. Plainly off until then.
            Button {} label: {
                HStack(spacing: 7) {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.offText)
                    Text("App or display").font(.window13Bold).foregroundStyle(theme.offText)
                }
                .padding(.horizontal, 12).frame(height: 34)
            }
            .buttonStyle(Pressable(.quiet, radius: 17))
            .disabled(true)
            .help("Settings for one app or display aren’t ready here yet")
        }
        .fixedSize()
    }

    /// On a page with things for one mouse too, it says which of them an app can have for itself.
    private var lead: String {
        switch (model.open, model.page) {
        case (_, .wheelMore), (.thumbWheel, .part): "First part works in"
        case (.behindWheel, .part): "Its jobs work in"
        default: "Works in"
        }
    }

    private func only(_ place: WindowPlace) -> some View {
        HStack(spacing: 8) {
            hint("Works on").padding(.trailing, 4)
            HStack(spacing: 7) {
                Image(systemName: place == .everyMouse ? "globe" : "computermouse.fill").font(.system(size: 13)).foregroundStyle(theme.softText)
                Text(place == .everyMouse ? "Every mouse, in every app" : "Only the \(model.mouseName), in every app").font(.window13Bold).foregroundStyle(theme.text).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .overlay(Capsule().strokeBorder(theme.edge, lineWidth: 1))
        }
    }
}

extension WindowModel {
    /// "Left alone: Built-in Trackpad". Nil when there's nothing Glyo leaves alone.
    var leftAlone: String? {
        let names = devices.devices.filter(\.isUntouched).map { $0.connection == .builtIn ? "Built-in Trackpad" : store.displayName($0) }
        return names.isEmpty ? nil : "Left alone: " + names.joined(separator: ", ")
    }
}
