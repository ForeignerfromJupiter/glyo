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
        if model.open == nil { return model.out == nil ? "Click a part, or press it on your mouse" : "Click a part" }
        if model.openWord != nil { return "" }
        if model.part?.isLocked == true { return "" }
        switch model.page {
        case .pick(_, .keys), .pick(_, .more): return ""
        case .pick, .scroll: return "Click one and it works right away"
        case .partner: return "Pick the other button first"
        default: break
        }
        // These pages only show what they do, so far.
        if model.page == .part, model.open == .thumbWheel || model.open == .pointer { return "" }
        return model.out == nil ? "Changes work right away" : "You can still change things here"
    }

    private var alone: String? { model.leftAlone }

    private var apps: some View {
        HStack(spacing: 8) {
            hint(model.page == .wheelMore ? "First part works in" : "Works in").fixedSize().padding(.trailing, 4)
            Text("Every app").font(.window13Bold).foregroundStyle(theme.onAction)
                .padding(.horizontal, 12).frame(height: 34).background(Capsule().fill(theme.action))
            // Comes with a later part. Plainly off until then.
            Button {} label: {
                HStack(spacing: 7) {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.softText)
                    Text("App or display").font(.window13Bold).foregroundStyle(theme.text)
                }
                .padding(.horizontal, 12).frame(height: 34).background(Capsule().fill(theme.tile))
            }
            .buttonStyle(QuietPress())
            .disabled(true)
            .opacity(0.4)
            .help("Settings for one app or display aren’t ready here yet")
        }
        .fixedSize()
    }

    private func only(_ place: WheelWords.Place) -> some View {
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
