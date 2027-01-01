import Testing
@testable import WindowLogic

/// What's said beside an app or a display in the bottom line and in its list.
@Suite struct PlaceUseTests {
    private func use(off: Bool = false, _ changes: Int = 0, now: Bool = false) -> PlaceUse { PlaceUse(isOff: off, changes: changes, isNow: now) }

    @Test func inTheBottomLine() {
        #expect(use().chip == nil && use(1).chip == "1 change" && use(2).chip == "2 changes" && use(off: true, 2).chip == "off")
        #expect(use(now: true).chip == "in use now")
        #expect(use(2, now: true).chip == "in use now, 2 changes")
        #expect(use(off: true, 2, now: true).chip == "in use now, off")
    }

    /// With little room only one of them is said. Off is what you have to know.
    @Test func withLittleRoom() {
        #expect(use(2).tightChip == "2 changes" && use(2, now: true).tightChip == "in use now" && use(off: true, now: true).tightChip == "off")
    }

    @Test func inTheList() {
        #expect(use().inList == "Nothing different yet" && use(2).inList == "2 changes" && use(off: true, 3).inList == "Glyo is off there")
        #expect(use(2, now: true).inList == "In use now. 2 changes")
    }

    @Test func readOut() {
        #expect(use(2, now: true).spoken("Figma") == "Figma, in use now, 2 changes" && use().spoken("Figma") == "Figma")
    }
}
