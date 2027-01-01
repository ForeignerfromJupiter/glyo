import Testing
@testable import WindowLogic

/// The mice at the top: what gives way first when there's little room. Search, the gear and Resume now never do.
@Suite struct MouseRowTests {
    @Test func namesGiveWayBeforeMice() {
        let all = MouseRow.narrowing(count: 3, picked: 1)
        #expect(all.map(\.names) == [.whole, .short, .shorter, .onlyPicked, .onlyPicked, .onlyPicked])
        #expect(all.map(\.shown) == [[0, 1, 2], [0, 1, 2], [0, 1, 2], [0, 1, 2], [0, 1], [1]])
        #expect(all.map(\.hidden) == [0, 0, 0, 0, 1, 2])
    }

    /// Never more than four, and the one you look at is always one of them.
    @Test func moreThanFourGoInTheList() {
        for count in 1...9 {
            for picked in 0..<count {
                let all = MouseRow.narrowing(count: count, picked: picked)
                for row in all {
                    #expect(row.shown.contains(picked) && row.shown.count <= 4 && !row.shown.isEmpty)
                    #expect(row.shown == row.shown.sorted() && Set(row.shown).count == row.shown.count)
                    #expect(row.shown.count + row.hidden == count)
                }
                #expect(all.last?.shown == [picked])
                #expect(all.first?.hidden == max(count - 4, 0))
            }
        }
        #expect(MouseRow.narrowing(count: 6, picked: 5)[0].shown == [0, 1, 2, 5])
    }

    @Test func oneMouse() {
        #expect(MouseRow.narrowing(count: 1, picked: 0).map(\.names) == [.whole, .short, .shorter])
        #expect(MouseRow.narrowing(count: 0, picked: nil).isEmpty)
        // Nothing picked can't happen for long; then the first ones stand there.
        #expect(MouseRow.narrowing(count: 2, picked: nil).last?.shown == [0])
    }
}
