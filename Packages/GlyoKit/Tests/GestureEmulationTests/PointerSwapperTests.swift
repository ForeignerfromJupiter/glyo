import CoreGraphics
import Foundation
import GlyoModel
import Testing
@testable import GestureEmulation

/// Stands in for the window server: it outlives every Glyo in a test, as the real one does.
@MainActor
final class FakeScreen: PointerPictureAccess {
    var isAvailable = true
    var registered: [PointerKind: PointerPicture]
    /// Accepts the picture but keeps what it had.
    var ignores: Set<PointerKind> = []
    var refuses: Set<PointerKind> = []
    var writes: [PointerKind] = []
    var onWrite: (() -> Void)?

    init() { registered = Dictionary(uniqueKeysWithValues: PointerKind.allCases.map { ($0, Self.macs($0)) }) }

    static func macs(_ kind: PointerKind, year: UInt8 = 27) -> PointerPicture {
        PointerPicture(size: kind.box, tip: kind.tip,
                       images: [.init(width: 28, height: 40, bytes: Data(repeating: UInt8(kind.number + 50), count: 28 * 40 * 4 - 1) + [year])])
    }

    func read(_ kind: PointerKind) -> PointerPicture? { registered[kind] }
    func isGlyos(_ kind: PointerKind) -> Bool? { registered[kind]?.isGlyos }

    func write(_ picture: PointerPicture, as kind: PointerKind) -> Bool {
        onWrite?()
        writes.append(kind)
        if refuses.contains(kind) { return false }
        if !ignores.contains(kind) { registered[kind] = picture }
        return true
    }

    var isAllMacs: Bool { registered.allSatisfy { $0.value == Self.macs($0.key) } }
    var ours: Int { registered.values.filter(\.isGlyos).count }
}

@MainActor
@Suite("Swapping the pointer, and always giving the Mac's own back")
struct PointerSwapperTests {
    let screen = FakeScreen()
    let note = FileManager.default.temporaryDirectory.appendingPathComponent("glyo-pointer-\(UUID().uuidString)/originals.plist")

    func glyo() -> PointerSwapper { PointerSwapper(originals: note, access: screen) }

    static func look(_ byte: UInt8, _ kinds: [PointerKind] = PointerKind.allCases) -> [PointerKind: PointerPicture] {
        Dictionary(uniqueKeysWithValues: kinds.map { kind in
            var p = PointerPicture.Pixels(width: 28, height: 40, bytes: Data(repeating: byte, count: 28 * 40 * 4))
            p.setMark()
            return (kind, PointerPicture(size: kind.box, tip: kind.tip, images: [p]))
        })
    }

    @Test("All 36 change, and Back to Normal gives every one back exactly")
    func thereAndBack() {
        let glyo = glyo()
        glyo.wear(Self.look(9))
        #expect(glyo.worn == Set(PointerKind.allCases))
        #expect(screen.ours == 36)
        glyo.restoreAll()
        #expect(glyo.worn.isEmpty && glyo.trouble == nil)
        #expect(screen.isAllMacs)
    }

    @Test("The originals are on disk before the first picture changes")
    func noteFirst() {
        var wasThere: [Bool] = []
        screen.onWrite = { [note] in wasThere.append(PointerSwapper.readOriginals(note)?.count == 36) }
        glyo().wear(Self.look(9))
        #expect(wasThere.count == 36 && !wasThere.contains(false))
    }

    @Test("If they can't be saved, nothing changes")
    func cantSave() throws {
        try Data().write(to: FileManager.default.temporaryDirectory.appendingPathComponent(note.deletingLastPathComponent().lastPathComponent))
        let glyo = glyo()
        glyo.wear(Self.look(9))
        #expect(screen.writes.isEmpty && glyo.worn.isEmpty)
        #expect(glyo.trouble == .refused)
    }

    @Test("They can come one by one: all originals are noted once, before the first")
    func oneByOne() {
        let glyo = glyo()
        var notes = Set<Data>()
        screen.onWrite = { [note] in (try? Data(contentsOf: note)).map { _ = notes.insert($0) } }
        for kind in PointerKind.allCases { glyo.wear(Self.look(9, [kind])) }
        #expect(notes.count == 1 && glyo.worn.count == 36)
        glyo.restoreAll()
        #expect(screen.isAllMacs)
    }

    @Test("Picking one look after another never takes Glyo's own picture for the Mac's")
    func twice() {
        let glyo = glyo()
        glyo.wear(Self.look(9))
        glyo.wear(Self.look(10))
        glyo.wear(Self.look(11, [.arrow]))
        glyo.restoreAll()
        #expect(screen.isAllMacs)
    }

    @Test("After a crash or a force quit, the next Glyo puts them back before anything else")
    func crash() {
        glyo().wear(Self.look(9))   // and it's gone
        #expect(screen.ours == 36)
        let next = glyo()
        next.restoreLeftovers()
        #expect(screen.isAllMacs)
        #expect(next.trouble == nil)
    }

    @Test("Opened again while swapped and picked again: still the Mac's own underneath")
    func relaunchWhileSwapped() {
        glyo().wear(Self.look(9))
        let next = glyo()
        next.wear(Self.look(10))   // without putting back first
        next.restoreAll()
        #expect(screen.isAllMacs)
    }

    @Test("A crash in the middle of a swap")
    func halfway() {
        var left = 7
        let whole = Self.look(9)
        screen.onWrite = { left -= 1 }
        let glyo = glyo()
        glyo.wear(whole.filter { $0.key == .arrow || $0.key == .hand })
        #expect(left < 7)
        let next = self.glyo()
        next.restoreLeftovers()
        #expect(screen.isAllMacs)
    }

    @Test("macOS brought its own back by itself (a restart, an update): an old note doesn't overwrite them")
    func afterRestart() {
        glyo().wear(Self.look(9))
        for kind in PointerKind.allCases { screen.registered[kind] = FakeScreen.macs(kind, year: 28) }
        screen.writes = []
        let next = glyo()
        next.restoreLeftovers()
        #expect(screen.writes.isEmpty)
        next.wear(Self.look(9))
        next.restoreAll()
        let isNew = screen.registered.allSatisfy { $0.value == FakeScreen.macs($0.key, year: 28) }
        #expect(isNew)
    }

    @Test("Without the note, a Glyo picture is never kept as an original, and the page can say so")
    func noteGone() throws {
        glyo().wear(Self.look(9))
        try FileManager.default.removeItem(at: note)
        let next = glyo()
        next.restoreLeftovers()
        #expect(next.trouble == .unknownOriginals)
        screen.writes = []
        next.wear(Self.look(10))
        #expect(screen.writes.isEmpty)
        #expect(PointerSwapper.readOriginals(note) == nil)
    }

    @Test("A damaged note is the same as none")
    func damaged() throws {
        glyo().wear(Self.look(9))
        try Data("nonsense".utf8).write(to: note)
        let next = glyo()
        next.restoreLeftovers()
        #expect(next.trouble == .unknownOriginals)
    }

    @Test("macOS without these calls: the Mac's own stays, and it's said")
    func missing() {
        screen.isAvailable = false
        let glyo = glyo()
        glyo.wear(Self.look(9))
        #expect(glyo.trouble == .refused && screen.writes.isEmpty)
    }

    @Test("A picture that doesn't read back is put back, and doesn't count")
    func doesntTake() {
        screen.ignores = [.hand, .cell]
        screen.refuses = [.zoomin]
        let glyo = glyo()
        glyo.wear(Self.look(9))
        #expect(glyo.worn.count == 33)
        #expect(glyo.trouble == nil)
        glyo.restoreAll()
        #expect(screen.isAllMacs)
    }

    @Test("If the arrow itself doesn't take, nothing is changed at all")
    func arrowDoesntTake() {
        screen.ignores = [.arrow]
        let glyo = glyo()
        glyo.wear(Self.look(9))
        #expect(glyo.worn.isEmpty && glyo.trouble == .refused)
        #expect(screen.isAllMacs)
    }

    @Test("A pointer this macOS doesn't have stays out")
    func notThere() {
        screen.registered[.cell] = nil
        let glyo = glyo()
        glyo.wear(Self.look(9))
        #expect(glyo.worn.count == 35 && !glyo.worn.contains(.cell))
    }

    @Test("After sleep or a new display: what macOS reset is put back, and its newer picture is the one to return to")
    func reset() {
        let glyo = glyo()
        glyo.wear(Self.look(9))
        for kind in [PointerKind.arrow, .bar] { screen.registered[kind] = FakeScreen.macs(kind, year: 99) }
        #expect(glyo.isGone())
        glyo.wear(Self.look(9), again: true)
        #expect(screen.ours == 36)
        #expect(!glyo.isGone())
        glyo.restoreAll()
        #expect(screen.registered[.arrow] == FakeScreen.macs(.arrow, year: 99))
        #expect(screen.registered[.hand] == FakeScreen.macs(.hand))
    }

    @Test("When something keeps taking them away, Glyo stops and says so")
    func fight() {
        let glyo = glyo()
        glyo.wear(Self.look(9))
        for _ in 0..<PointerSwapper.maxReturns + 1 {
            screen.registered[.arrow] = FakeScreen.macs(.arrow)
            if glyo.isGone() { glyo.wear(Self.look(9), again: true) }
        }
        #expect(glyo.worn.isEmpty && glyo.trouble == .refused)
        #expect(screen.isAllMacs)
        glyo.wear(Self.look(9))   // picked again by hand: one more try
        #expect(glyo.worn.count == 36)
    }

    @Test("With nothing picked, macOS is never asked to change anything")
    func nothing() {
        let glyo = glyo()
        glyo.restoreLeftovers()
        glyo.restoreAll()
        #expect(!glyo.isGone())
        #expect(screen.writes.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: note.path))
    }

    @Test("An original that doesn't go back the first time is kept and tried again")
    func stubborn() {
        let glyo = glyo()
        glyo.wear(Self.look(9))
        screen.ignores = [.arrow]
        glyo.restoreAll()
        #expect(glyo.trouble == .notBack)
        screen.ignores = []
        glyo.restoreAll()
        #expect(glyo.trouble == nil && screen.isAllMacs)
    }
}

@Suite("Glyo's pointers")
struct PointerArtistTests {
    @Test("Every arrow has all 36, in four sizes, each with Glyo's mark", arguments: PointerArrow.allCases)
    func whole(_ arrow: PointerArrow) throws {
        for kind in PointerKind.allCases {
            let drawing = try #require(PointerArtist.drawing(kind, arrow), "\(arrow) \(kind)")
            #expect(drawing.width == Int(kind.box.width) * 10 && drawing.height == Int(kind.box.height) * 10, "\(arrow) \(kind)")
        }
        for (kind, glows, size) in [(PointerKind.arrow, false, PointerSize.usual), (.hand, true, .large)] {
            let p = try #require(PointerArtist.picture(kind, arrow, size: size, glows: glows))
            let room = glows ? 26.0 : 0
            #expect(p.images.map(\.width) == [1, 2, 5, 10].map { Int((kind.box.width + room) * $0) })
            #expect(abs(p.size.width - (kind.box.width + room) * size.scale) < 0.001)
            #expect(abs(p.tip.y - (kind.tip.y + room / 2) * size.scale) < 0.001)
            #expect(!p.images.map(\.isMarked).contains(false))
        }
    }

    @Test("The names are all different, and the mark is never found in a soft shadow")
    func names() {
        #expect(Set(PointerKind.allCases.map(\.name)).count == 36)
        #expect(Set(PointerKind.allCases.map(\.number)).count == 36)
        let clear = PointerPicture.Pixels(width: 28, height: 40, bytes: Data(count: 28 * 40 * 4))
        #expect(!clear.isMarked)
    }
}
