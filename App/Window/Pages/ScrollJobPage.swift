import GlyoModel
import SwiftUI
import WindowLogic

/// What the wheel does while a button is held.
struct ScrollJobPage: View {
    @Environment(WindowModel.self) private var model
    let number: Int
    private var isThumb: Bool { number == VirtualButton.thumbTouch }

    var body: some View {
        let words = model.buttonWords, now = words.settings.binding(for: number).wheelLayer
        PageColumn(back: (model.backTitle, model.back), title: isThumb ? "Rest your thumb and turn the big wheel" : "Hold \(words.name(number)) and scroll",
                   detail: "What the wheel does then.") {
            ChoiceBox(options: words.scrollOptions(number), without: now == nil ? nil : "Take this job away") { model.chooseScroll($0.map { ButtonWords.layers[$0] }, with: number) }
        }
    }
}

/// The other button, before its job.
struct PartnerPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let number: Int

    var body: some View {
        let words = model.buttonWords, others = words.partners(of: number)
        PageColumn(back: (model.backTitle, model.back), title: "Press \(words.name(number)) together with…", detail: "Pressed at the same time, the two do a job of their own. Each still does its own job when you press it alone.") {
            WindowBox {
                VStack(spacing: 0) {
                    ForEach(others, id: \.spot) { other in
                        if let n = other.number {
                            Button { model.show(.pick(.with(number, n), nil)) } label: {
                                HStack(spacing: 10) {
                                    Text(words.title(n)).font(.window13).foregroundStyle(theme.text)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.softText)
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 34)
                            }
                            .buttonStyle(QuietPress())
                        }
                    }
                }
                .padding(4)
            }
        }
    }
}

/// A few choices under each other. The one in use is filled.
struct ChoiceBox: View {
    @Environment(\.windowTheme) private var theme
    let options: [WindowLogic.Option]
    var without: String?
    /// Nil: take it away.
    let choose: (Int?) -> Void

    var body: some View {
        WindowBox {
            VStack(spacing: 2) {
                ForEach(Array(options.enumerated()), id: \.offset) { i, option in
                    Button { choose(i) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(option.title).font(.system(size: 13, weight: option.isOn ? .semibold : .medium)).foregroundStyle(option.isOn ? theme.onAction : theme.text)
                                if !option.detail.isEmpty { Text(option.detail).font(.window12).foregroundStyle(option.isOn ? theme.onActionSoft : theme.softText) }
                            }
                            Spacer()
                            if option.isOn { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.onAction) }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: option.detail.isEmpty ? 34 : 48)
                        .background(windowShape(8).fill(option.isOn ? theme.action : .clear))
                    }
                    .buttonStyle(QuietPress())
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(option.isOn ? .isSelected : [])
                }
                if let without {
                    WindowHair().padding(.vertical, 3)
                    Button { choose(nil) } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "arrow.uturn.backward").font(.system(size: 12)).foregroundStyle(theme.softText)
                            Text(without).font(.window13).foregroundStyle(theme.text)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                    }
                    .buttonStyle(QuietPress())
                }
            }
            .padding(6)
        }
    }
}
