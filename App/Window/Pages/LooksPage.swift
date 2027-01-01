import AppKit
import GestureEmulation
import GlyoModel
import SwiftUI
import WindowLogic

/// How the pointer looks: its arrow, and what's around it. One look for every mouse and every app.
struct LooksPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(WindowModel.self) private var model

    var body: some View {
        let words = model.lookWords
        PageColumn(back: ("Pointer", model.back), title: "How it looks", detail: "Pick one and move the mouse. It’s on your pointer at once.", gap: 20) {
            VStack(alignment: .leading, spacing: 10) {
                GroupHeading(title: "The arrow", place: .everyMouse)
                arrows(words)
                about(words)
            }
            VStack(alignment: .leading, spacing: 10) {
                GroupHeading(title: "Around the pointer", place: .everyMouse)
                effects(words)
                aboutEffects(words)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !words.look.isPlain { PushButton(title: "Back to Normal") { model.make(model.lookWords.backToNormal()) }.padding(.top, 24) }
        }
    }

    // MARK: The arrow

    private func arrows(_ words: LookWords) -> some View {
        HStack(spacing: 7) {
            ForEach([nil] + PointerArrow.allCases, id: \.self) { arrow in
                LookTile(name: LookWords.name(arrow), isOn: words.look.arrow == arrow) {
                    PointerDrawing(arrow: arrow, scale: 1.62, tip: arrow == nil ? CGPoint(x: 23, y: 13) : CGPoint(x: 21, y: 12))
                } pick: {
                    model.make(model.lookWords.choosing(arrow))
                }
                .accessibilityLabel(arrow == nil ? "The Mac’s own" : LookWords.name(arrow))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("The arrow")
    }

    @ViewBuilder
    private func about(_ words: LookWords) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let note = words.note {
                NoteBox(text: note)
                if words.trouble == .refused {
                    HStack(spacing: 8) {
                        PushButton(title: "Try Again", isMain: true) { model.app.retryLook() }
                        PushButton(title: "Use the Mac’s Own") { model.make(model.lookWords.choosing(nil)) }
                    }
                    .padding(.top, 2)
                }
            }
            if let sentence = words.aboutTheArrow {
                HStack(spacing: 8) {
                    SentenceView(sentence: sentence).fixedSize()
                    if words.worn > 1 {
                        HStack(spacing: 4) {
                            ForEach([PointerKind.open, .bar, .copy], id: \.self) { PointerDrawing(arrow: words.look.arrow, kind: $0, scale: 0.95) }
                        }
                        .frame(height: 28)
                        .accessibilityHidden(true)
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: 30)
            } else if words.look.arrow == nil {
                HStack(spacing: 10) {
                    Text("Its size and colours are set in macOS.").font(.system(size: 15)).foregroundStyle(theme.text)
                    PushButton(title: "Open Pointer Settings…", height: 28) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?AX_CURSOR_SIZE") { NSWorkspace.shared.open(url) }
                    }
                }
                .frame(height: 30)
            }
            if words.trouble == nil { Text(words.fine).font(.window13).foregroundStyle(theme.softText) }
        }
    }

    // MARK: Around it

    private func effects(_ words: LookWords) -> some View {
        let look = words.look
        return HStack(spacing: 7) {
            tile(nil, "Nothing", isOn: look.effects.isEmpty, look) { model.make(model.lookWords.withoutEffects()) }
            ForEach(PointerEffect.allCases, id: \.self) { effect in
                tile(effect, LookWords.name(effect), isOn: look.effects.contains(effect), look) { model.toggle(effect) }
                    .accessibilityAddTraits(.isToggle)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Around the pointer. More than one can be on")
    }

    private func tile(_ effect: PointerEffect?, _ name: String, isOn: Bool, _ look: PointerLook, pick: @escaping () -> Void) -> some View {
        LookTile(name: name, isOn: isOn, isDark: effect == .spotlight) {
            if let effect, let image = LookPictures.effect(effect, glowsInPicture: look.arrow != nil) {
                let size = LookPictures.size(effect)
                Image(decorative: image, scale: 1).resizable().frame(width: size.width, height: size.height).offset(x: (LookPictures.tile.width - size.width) / 2)
            }
            PointerDrawing(arrow: look.arrow, scale: 0.95, glows: effect == .glow && look.arrow != nil, tip: LookPictures.tip(effect))
        } pick: {
            pick()
        }
        .accessibilityLabel(name)
    }

    private func aboutEffects(_ words: LookWords) -> some View {
        let said = words.aboutTheEffects(last: model.lastEffect, calm: reduceMotion)
        return VStack(alignment: .leading, spacing: 4) {
            SentenceView(sentence: said.first).frame(minHeight: 30)
            Text(said.detail).font(.window13).foregroundStyle(theme.softText).fixedSize(horizontal: false, vertical: true)
            if let also = said.also { SentenceView(sentence: also).frame(minHeight: 30) }
        }
    }
}

/// One thing to pick. The picture stays on its own ground, so an orange arrow is never on orange.
private struct LookTile<Picture: View>: View {
    @Environment(\.windowTheme) private var theme
    let name: String
    let isOn: Bool
    /// Its picture is dark in light too.
    var isDark = false
    @ViewBuilder let picture: Picture
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) { picture }
                    .frame(width: LookPictures.tile.width, height: 62, alignment: .topLeading)
                    .frame(maxWidth: .infinity)
                    .background(isOn ? theme.panel : .clear)
                    .clipShape(windowShape(9))
                    .overlay(alignment: .topTrailing) { if isOn { Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(isDark ? .white : theme.text).padding(5) } }
                Text(name).font(.system(size: 12, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? theme.onAction : theme.text).lineLimit(1).frame(height: 24)
            }
            .padding(3)
        }
        .buttonStyle(Pressable(isOn ? .picked : .tile, radius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, pick)
    }
}

/// The way there, on the pointer's page.
struct LooksRow: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model

    var body: some View {
        let words = model.lookWords
        Button { model.show(.looks) } label: {
            HStack(spacing: 11) {
                ZStack(alignment: .topLeading) {
                    PointerDrawing(arrow: words.look.arrow, tip: words.look.arrow == nil ? CGPoint(x: 11.5, y: 8) : CGPoint(x: 9.5, y: 7.5))
                }
                .frame(width: 34, height: 34, alignment: .topLeading)
                .background(Circle().fill(theme.tile))
                VStack(alignment: .leading, spacing: 1) {
                    Text("How it looks").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.text)
                    Text(words.row).font(.window12).foregroundStyle(theme.softText).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.softText)
            }
            .padding(.horizontal, 12)
            .frame(height: 56)
        }
        .buttonStyle(Pressable(.tile, radius: 11))
        .accessibilityElement(children: .combine)
    }
}
