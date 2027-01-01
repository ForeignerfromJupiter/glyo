import CoreGraphics
import Foundation
import os

/// Reads and changes the pictures the window server has for each pointer. The real one is private API
/// (`WindowServerPointers`); tests use a fake screen. Without it the Mac's own pointers simply stay.
@MainActor
public protocol PointerPictureAccess: AnyObject {
    /// False when this macOS doesn't have the calls.
    var isAvailable: Bool { get }
    func read(_ kind: PointerKind) -> PointerPicture?
    /// Whether Glyo's picture is there. Nil: this macOS doesn't have that pointer.
    func isGlyos(_ kind: PointerKind) -> Bool?
    /// It's on screen at once, in every app.
    func write(_ picture: PointerPicture, as kind: PointerKind) -> Bool
}

/// Gives the Mac Glyo's pointers and always puts its own back.
///
/// A changed picture belongs to the window server, so it stays when Glyo is gone. That's why:
/// - the Mac's own pictures are on disk, and read back from there, before the first one changes;
/// - a picture with Glyo's mark is never kept as an original;
/// - every change is read back, and one that didn't take is undone.
///
/// Main thread only. Never touches the event tap.
@MainActor
public final class PointerSwapper {
    public enum Trouble: Equatable, Sendable {
        /// This macOS doesn't let Glyo change them, or something else keeps changing them back.
        case refused
        /// Glyo's pictures are on, and what was there before isn't known. Logging out brings the Mac's own back.
        case unknownOriginals
        /// The Mac's own didn't go back. They're still on disk and are tried again.
        case notBack
    }

    /// So many checks in a row may find the look gone before Glyo gives up.
    static let maxReturns = 5

    /// The pointers that have Glyo's pictures now.
    public private(set) var worn: Set<PointerKind> = []
    public private(set) var trouble: Trouble?

    private let note: URL
    private let access: PointerPictureAccess
    private var originals: [PointerKind: PointerPicture] = [:]
    private var returns = 0
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "pointer")

    /// Whether the numbers were tried on this macOS. Elsewhere only the pointers that can't be mistaken are changed.
    private let numbersAreChecked: Bool

    public init(originals note: URL, access: PointerPictureAccess,
                numbersAreChecked: Bool = ProcessInfo.processInfo.operatingSystemVersion.majorVersion == PointerKind.checkedOn) {
        (self.note, self.access, self.numbersAreChecked) = (note, access, numbersAreChecked)
    }

    // MARK: Changing them

    /// Puts these on; the others stay as they are. Together they're 24 MB, so they can come a few at a time, and
    /// nothing is kept here: macOS has its own copy.
    /// - Parameter again: macOS took them away (`isGone`); not a new pick.
    public func wear(_ pictures: [PointerKind: PointerPicture], again: Bool = false) {
        if !again { returns = 0 }
        guard access.isAvailable else {
            trouble = .refused
            return
        }
        knowOriginals()
        // What's there now. Anything that isn't Glyo's is the Mac's own, and newer than what was kept. The first
        // time, all of them: one note, written before anything changes.
        var known = originals
        for kind in worn.isEmpty ? Set(PointerKind.allCases) : Set(pictures.keys) where access.isGlyos(kind) == false {
            known[kind] = access.read(kind)
        }
        let here = PointerKind.allCases.filter { kind in
            guard pictures[kind] != nil, let own = known[kind], access.isGlyos(kind) != nil else { return false }
            guard numbersAreChecked || kind.cannotBeMistaken else { return false }
            return Self.isTheOne(own, kind, beside: known[.arrow])
        }
        guard pictures[.arrow] == nil || here.contains(.arrow) else {
            trouble = access.isGlyos(.arrow) == true ? .unknownOriginals : .refused
            return
        }
        if known != originals || !FileManager.default.fileExists(atPath: note.path) {
            guard save(known) else {
                trouble = .refused
                return
            }
            originals = known
        }
        trouble = nil
        // The arrow first: if that doesn't take, the rest isn't tried.
        for kind in here {
            guard let picture = pictures[kind] else { continue }
            worn.insert(kind)
            if access.write(picture, as: kind), access.read(kind)?.looksLike(picture) == true { continue }
            log.error("The pointer \(kind.rawValue, privacy: .public) can't be changed; the Mac's own stays")
            putBack([kind], justWritten: true)
            guard kind == .arrow else { continue }
            putBack(worn)
            if trouble == nil { trouble = .refused }
            return
        }
    }

    /// Puts all of the Mac's own back.
    public func restoreAll() {
        returns = 0
        if trouble == .refused { trouble = nil }
        putBack(worn)
        forget()
    }

    /// 10 MB, and the note has them.
    private func forget() { if worn.isEmpty { originals = [:] } }
    var keepsOriginals: Bool { !originals.isEmpty }

    /// At launch: a Glyo that crashed or was forced to quit can have left its pictures on.
    public func restoreLeftovers() {
        guard access.isAvailable else { return }
        knowOriginals()
        defer { forget() }
        // Nobody ever picked one here: a look at the arrow is enough.
        let left = Set((originals.isEmpty ? [.arrow] : PointerKind.allCases).filter { access.isGlyos($0) == true })
        guard !left.isEmpty else { return }
        log.notice("The last run left \(left.count) pointers changed; putting the Mac's own back")
        putBack(left.filter { originals[$0] != nil })
        if left.contains(where: { originals[$0] == nil }) { trouble = .unknownOriginals }
    }

    /// Whether macOS took any of them away: after sleep, a new display, another person's session. Then the look has to
    /// be put on again. When it keeps happening, Glyo gives up instead: false, with the Mac's own back.
    public func isGone() -> Bool {
        guard worn.contains(where: { access.isGlyos($0) != true }) else {
            returns = 0
            return false
        }
        returns += 1
        guard returns > Self.maxReturns else {
            log.notice("macOS changed the pointers back")
            return true
        }
        log.error("Something keeps changing the pointers back; leaving the Mac's own")
        restoreAll()
        if trouble == nil { trouble = .refused }
        return false
    }

    /// Exactly as they were, and read back to be sure. What macOS has registered since then (another pointer colour, a
    /// new display) is newer than the note and stays.
    /// - Parameter justWritten: whatever is there came from Glyo a moment ago, with its mark or without.
    private func putBack(_ kinds: Set<PointerKind>, justWritten: Bool = false) {
        var stuck = 0
        for kind in kinds {
            if !justWritten, access.isGlyos(kind) == false {
                worn.remove(kind)
                continue
            }
            guard let own = originals[kind] else { continue }
            let isBack = (0..<2).contains { _ in access.read(kind) == own || (access.write(own, as: kind) && access.read(kind) == own) }
            if isBack { worn.remove(kind) } else {
                worn.insert(kind)
                stuck += 1
            }
        }
        if stuck > 0 {
            log.error("\(stuck) of the Mac's own pointers didn't go back")
            trouble = .notBack
        } else if trouble == .notBack, worn.isEmpty {
            trouble = nil
        }
    }

    /// Whether the Mac's own picture is the pointer Glyo means. The numbers were only checked on macOS 27.2.1. Every
    /// one may be bigger by the same amount, the arrow's (that one is known by its name).
    static func isTheOne(_ own: PointerPicture, _ kind: PointerKind, beside arrow: PointerPicture?) -> Bool {
        if kind.hasName { return true }
        func fits(_ scale: Double) -> Bool {
            let macs = kind.macs
            return [own.size.width - macs.size.width * scale, own.size.height - macs.size.height * scale, own.tip.x - macs.tip.x * scale, own.tip.y - macs.tip.y * scale]
                .allSatisfy { abs($0) <= 0.5 }
        }
        guard let arrow else { return fits(1) }
        let usual = PointerKind.arrow.macs.size, scale = arrow.size.width / usual.width
        return fits(1) || (scale > 1 && abs(arrow.size.height - usual.height * scale) <= 0.5 && fits(scale))
    }

    // MARK: The note on disk

    private func knowOriginals() {
        if originals.isEmpty { originals = Self.readOriginals(note) ?? [:] }
    }

    public static func readOriginals(_ note: URL) -> [PointerKind: PointerPicture]? {
        guard let data = try? Data(contentsOf: note), let plain = try? (data as NSData).decompressed(using: .lzfse),
              let saved = try? PropertyListDecoder().decode([String: PointerPicture].self, from: plain as Data) else { return nil }
        return Dictionary(uniqueKeysWithValues: saved.compactMap { key, picture in PointerKind(rawValue: key).map { ($0, picture) } })
    }

    /// It stays there, also after they're back: it's the way out if anything is ever left on.
    private func save(_ originals: [PointerKind: PointerPicture]) -> Bool {
        do {
            let coder = PropertyListEncoder()
            coder.outputFormat = .binary
            let plain = try coder.encode(Dictionary(uniqueKeysWithValues: originals.map { ($0.key.rawValue, $0.value) }))
            try FileManager.default.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true)
            try ((plain as NSData).compressed(using: .lzfse) as Data).write(to: note, options: .atomic)
        } catch {
            log.error("Couldn't save the Mac's own pointers: \(error.localizedDescription, privacy: .public)")
            return false
        }
        return Self.readOriginals(note) == originals
    }
}
