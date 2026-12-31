import GlyoModel
import SwiftUI
import WindowLogic

/// Hold a button and move the mouse: a job for each direction, or the page comes along.
struct MovesPage: View {
    @Environment(\.windowTheme) private var theme
    @Environment(WindowModel.self) private var model
    let number: Int

    var body: some View {
        let words = model.buttonWords, moves = words.moves(number), drags = words.dragsThePage(number)
        PageColumn(back: (model.backTitle, model.back), title: "Press and move", detail: "Hold \(words.name(number)), move the mouse, let go.") {
            PillChoice(choices: ["Four jobs", "Drag the page around"], picked: drags ? 1 : moves.contains { $0.action != nil } ? 0 : nil) {
                model.make($0 == 0 ? model.buttonWords.fourJobs(number) : model.buttonWords.draggingThePage(number))
            }
            if drags {
                VStack(spacing: 12) {
                    Image(systemName: "hand.draw").font(.system(size: 34)).foregroundStyle(theme.mark).frame(width: 110, height: 110).background(Circle().fill(theme.softFill))
                    Text("Hold it and move the mouse to push the page anywhere, like with your hand. Let go while you move and it glides on.")
                        .font(.window13).foregroundStyle(theme.softText).multilineTextAlignment(.center).frame(maxWidth: 330)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
            } else {
                VStack(spacing: 10) {
                    card(moves[0])
                    HStack(spacing: 10) {
                        card(moves[1])
                        Image(systemName: "hand.draw").font(.system(size: 24)).foregroundStyle(theme.mark).frame(width: 82, height: 82)
                            .background(Circle().fill(theme.softFill)).frame(width: 110).accessibilityHidden(true)
                        card(moves[2])
                    }
                    card(moves[3])
                    Text("Click a direction to change it.").font(.window13).foregroundStyle(theme.softText).padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
            }
            if words.noMoves(number) != nil {
                Button { model.make(model.buttonWords.noMoves(number)) } label: {
                    HStack(spacing: 7) { Image(systemName: "arrow.uturn.backward").font(.system(size: 11, weight: .semibold)); Text("No job for pressing and moving") }
                        .font(.window13).foregroundStyle(theme.softText)
                }
                .buttonStyle(QuietPress())
            }
        }
    }

    private func card(_ move: ButtonWords.Move) -> some View {
        let isOn = move.action != nil && model.out == nil, place = JobPlace.move(number, move.direction)
        return Button { model.show(.pick(place, nil)) } label: {
            VStack(spacing: 5) {
                JobPicture(summary: PartSummary([.init("", byGlyo: isOn)], picture: move.action.map { $0 == .actionRing ? .ring : .action($0) } ?? .symbol("plus")), size: 36)
                Text(move.how).font(.window12).foregroundStyle(theme.softText)
                Text(move.what).font(.window13Bold).foregroundStyle(isOn ? theme.mark : theme.softText).lineLimit(1).padding(.horizontal, 6)
            }
            .frame(width: 160, height: 100)
            .background(windowShape(11).fill(theme.flash.opacity(model.justChosen == place ? 1 : 0)))
            .background(windowShape(11).fill(theme.panel))
            .overlay(windowShape(11).strokeBorder(theme.hair, lineWidth: 1))
        }
        .buttonStyle(QuietPress())
        .onHover { if $0 { model.restingMove = move.direction } else if model.restingMove == move.direction { model.restingMove = nil } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(move.how): \(move.what)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.show(.pick(place, nil)) }
    }
}
