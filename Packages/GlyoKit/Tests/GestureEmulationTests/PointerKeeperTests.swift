import Foundation
import GlyoModel
import Testing
@testable import GestureEmulation

@MainActor
@Suite("Keeping the pointer's look, and telling the page")
struct PointerKeeperTests {
    let screen = FakeScreen()
    let note = FileManager.default.temporaryDirectory.appendingPathComponent("glyo-keeper-\(UUID().uuidString)/originals.plist")

    final class Page { var worn = 0, trouble: PointerSwapper.Trouble?, told = 0 }
    let page = Page()

    func keeper() -> PointerKeeper {
        PointerKeeper(originals: note, access: screen) { kind, look in PointerSwapperTests.look(look.glows ? 8 : 9, [kind])[kind] }
    }
    func begin(_ keeper: PointerKeeper) {
        keeper.begin { [page] worn, trouble in (page.worn, page.trouble, page.told) = (worn, trouble, page.told + 1) }
    }
    let ink = PointerKeeper.Look(arrow: .ink, size: .usual, glows: false)

    @Test("Left on by a crash, and what was there before is unknown: the page is told at launch, with nothing picked")
    func unknownAtLaunch() throws {
        PointerSwapper(originals: note, access: screen).wear(PointerSwapperTests.look(9))
        try FileManager.default.removeItem(at: note)
        begin(keeper())
        #expect(page.trouble == .unknownOriginals)
    }

    @Test("Left on by a crash, and macOS doesn't take its own back: told at launch and tried again until it does, with nothing picked")
    func notBackAtLaunch() {
        PointerSwapper(originals: note, access: screen).wear(PointerSwapperTests.look(9))
        screen.ignores = [.hand]
        let keeper = keeper()
        begin(keeper)
        #expect(page.trouble == .notBack && keeper.isWatching)
        keeper.look()
        #expect(page.trouble == .notBack && keeper.isWatching)
        screen.ignores = []
        keeper.look()
        #expect(page.trouble == nil && page.worn == 0 && !keeper.isWatching)
        #expect(screen.isAllMacs)
    }

    @Test("A launch with nothing left on says nothing and watches nothing")
    func quiet() {
        let keeper = keeper()
        begin(keeper)
        keeper.wear(nil)
        #expect(page.told == 0 && !keeper.isWatching && screen.writes.isEmpty)
    }

    @Test("Picked, paused, picked again, quit")
    func picked() async {
        let keeper = keeper()
        begin(keeper)
        keeper.wear(ink)
        await keeper.making?.value
        #expect(page.worn == 36 && page.trouble == nil && keeper.isWatching)
        keeper.wear(nil)
        #expect(page.worn == 0 && screen.isAllMacs && !keeper.isWatching)
        keeper.wear(ink)
        await keeper.making?.value
        #expect(screen.ours == 36)
        keeper.stop()
        #expect(screen.isAllMacs && !keeper.isWatching)
    }

    @Test("Paused while the pictures are still being put on: none comes after")
    func pausedHalfway() async {
        let keeper = keeper()
        begin(keeper)
        keeper.wear(ink)
        let making = keeper.making
        while screen.writes.count < 5 { await Task.yield() }
        #expect(screen.writes.count < 36)
        keeper.wear(nil)
        await making?.value
        #expect(screen.isAllMacs, "\(screen.ours) left")
        #expect(page.worn == 0)
    }

    @Test("What macOS reset is put on again; a refusal is said, and can be tried again")
    func resetAndRetry() async {
        let keeper = keeper()
        begin(keeper)
        keeper.wear(ink)
        await keeper.making?.value
        screen.registered[.bar] = FakeScreen.macs(.bar, year: 99)
        keeper.look()
        await keeper.making?.value
        #expect(screen.ours == 36)
        keeper.wear(nil)
        screen.ignores = [.arrow]
        keeper.wear(ink)
        await keeper.making?.value
        #expect(page.trouble == .refused && screen.ours == 0)
        screen.ignores = []
        keeper.retry()
        await keeper.making?.value
        #expect(page.trouble == nil && page.worn == 36)
    }
}
