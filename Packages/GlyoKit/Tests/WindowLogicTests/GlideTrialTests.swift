import Foundation
import GlyoModel
import Testing
@testable import WindowLogic

@Suite struct GlideTrialTests {
    /// Nobody can tell A from B before one is kept, and both have to be felt first.
    @Test func bothAreFeltBeforeOneIsKept() {
        var trial = GlideTrial(aIsClassic: false)
        #expect(trial.feeling == .trackpad)
        #expect(!trial.canKeep)
        trial.side = .b
        #expect(trial.feeling == .classic)
        #expect(trial.canKeep)
        trial.side = .a
        #expect(trial.canKeep)
    }

    @Test func keepingOneIsForEveryAppAndUndoPutsAllBack() {
        var s = GlyoSettings()
        var app = Profile(name: "Figma", match: .app("figma"))
        app.overrides.scrolling = s.scrolling
        s.profiles = [app]
        let old = s
        var trial = GlideTrial(aIsClassic: false)
        trial.side = .b
        trial.side = .a
        let change = trial.keep(in: s)
        #expect(trial.result == "You kept A. It slows down like a trackpad.")
        #expect(change.text == "The glide now slows down like a trackpad")
        change.apply(to: &s)
        #expect(s == old.withGlideCurve(.trackpad))
        #expect(change.canUndo(in: s))
        change.undo(in: &s)
        #expect(s == old)
    }

    @Test func keepingWhatYouHadSaysSo() {
        var trial = GlideTrial(aIsClassic: true)
        trial.side = .b
        trial.side = .a
        #expect(trial.keep(in: GlyoSettings()).isNothing)
        #expect(trial.result == "You kept A. It drifts to a slow stop, and that’s what you had.")
    }

    @Test func whyThereIsNothingToCompare() {
        var s = GlyoSettings()
        #expect(GlideTrial.obstacle(s, isSmooth: true) == nil)
        #expect(GlideTrial.obstacle(s, isSmooth: false) == "A and B differ in how the page glides, and Glyo doesn’t smooth this mouse’s wheel.")
        s.scrolling.tuning.momentum = false
        #expect(GlideTrial.obstacle(s, isSmooth: true) == "A and B differ in how the page glides, and your page stops at once. Turn on Glide first.")
    }

    /// Two windows can compare. Closing one doesn't stop the comparison in the other.
    @Test func onlyTheOneThatTriesEndsIt() {
        var felt = GlideOnTrial()
        felt.feel(.trackpad, in: .window)
        felt.feel(nil, in: .settings)
        #expect(felt.curve == .trackpad)
        // Started there as well: the newest one counts, and now it's theirs to end.
        felt.feel(.classic, in: .settings)
        felt.feel(nil, in: .window)
        #expect(felt.curve == .classic && felt.place == .settings)
        felt.feel(nil, in: .settings)
        #expect(felt == GlideOnTrial())
    }

    /// Keep B, then Undo: nothing is kept any more, and both can be felt again.
    @Test func takenBackIsNotKept() {
        var s = GlyoSettings(), trial = GlideTrial(aIsClassic: true)
        trial.side = .b
        let change = trial.keep(in: s)
        change.apply(to: &s)
        let other = trial.undone(SettingChange(text: "", before: .name("mx", nil), after: .name("mx", "Desk")))
        #expect(!other && trial.result != nil)
        let kept = trial.undone(change)
        #expect(kept)
        #expect(trial.result == nil && trial.canKeep && trial.side == .b)
        let again = trial.undone(change)
        #expect(!again)
    }
}
