import CoreGraphics
import Foundation
import os

/// Reads and changes the pictures the window server has for each pointer. The real one is private API
/// (`WindowServerPointers`); tests use a fake screen. Without it the Mac's own pointers simply stay.
@MainActor
public protocol PointerPictureAccess: AnyObject {
    /// False when this macOS doesn't have the calls.
    var isAvailable: Bool { get }
    func read(_ kind: PointerKind, _ name: String) -> PointerPicture?
    func write(_ picture: PointerPicture, as name: String) -> Bool
    /// Shows the change on the pointer that's on screen now.
    func refresh()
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
    /// The Mac's own, by registered name.
    private var originals: [String: PointerPicture] = [:]
    private var look: [PointerKind: PointerPicture] = [:]
    private var returns = 0
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "pointer")

    public init(originals note: URL, access: PointerPictureAccess) { (self.note, self.access) = (note, access) }

    // MARK: Changing them

    /// Puts these on. Pointers that aren't in `pictures` get the Mac's own back.
    public func wear(_ pictures: [PointerKind: PointerPicture]) {
        returns = 0
        put(pictures)
    }

    /// Puts all of the Mac's own back.
    public func restoreAll() {
        look = [:]
        returns = 0
        guard !worn.isEmpty || trouble == .notBack else {
            if trouble == .refused { trouble = nil }
            return
        }
        putBack(Array(originals.keys))
    }

    /// At launch, before anything else: a Glyo that crashed or was forced to quit can have left its pictures on.
    public func restoreLeftovers() {
        guard access.isAvailable else { return }
        if originals.isEmpty { originals = Self.readOriginals(note) ?? [:] }
        // Nobody ever picked one here: a look at the arrow is enough.
        let kinds = originals.isEmpty ? [.arrow] : PointerKind.allCases
        let left = kinds.flatMap { kind in kind.names.filter { access.read(kind, $0)?.isGlyos == true } }
        guard !left.isEmpty else { return }
        log.notice("The last run left \(left.count) pointers changed; putting the Mac's own back")
        putBack(left.filter { originals[$0] != nil })
        if left.contains(where: { originals[$0] == nil }) { trouble = .unknownOriginals }
    }

    /// Whether macOS took any of them away (after sleep, a new display, another person's session), and if so, puts
    /// the look back.
    @discardableResult
    public func check() -> Bool {
        guard !worn.isEmpty else { return false }
        let gone = worn.contains { kind in
            kind.names.contains { name in !(access.read(kind, name).map { now in look[kind].map(now.looksLike) ?? false } ?? false) }
        }
        guard gone else {
            returns = 0
            return false
        }
        returns += 1
        if returns > Self.maxReturns {
            log.error("Something keeps changing the pointers back; leaving the Mac's own")
            restoreAll()
            trouble = .refused
            return true
        }
        log.notice("macOS changed the pointers back; putting the look on again")
        put(look)
        return true
    }

    private func put(_ pictures: [PointerKind: PointerPicture]) {
        guard access.isAvailable else {
            trouble = .refused
            return
        }
        if originals.isEmpty { originals = Self.readOriginals(note) ?? [:] }
        // What's there now. Anything that isn't Glyo's is the Mac's own, and newer than what was kept.
        var known = originals, here: Set<PointerKind> = []
        for kind in PointerKind.allCases where pictures[kind] != nil {
            var all = true
            for name in kind.names {
                guard let now = access.read(kind, name) else {
                    all = false
                    continue
                }
                if !now.isGlyos { known[name] = now } else if known[name] == nil { all = false }
            }
            if all { here.insert(kind) }
        }
        guard here.contains(.arrow) || pictures[.arrow] == nil else {
            trouble = PointerKind.arrow.names.contains { access.read(.arrow, $0)?.isGlyos == true } ? .unknownOriginals : .refused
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
        putBack(worn.subtracting(here).flatMap(\.names))
        look = pictures
        // The arrow first: if that doesn't take, the rest isn't tried.
        for kind in PointerKind.allCases where here.contains(kind) {
            guard let picture = pictures[kind] else { continue }
            let took = kind.names.allSatisfy { name in
                access.write(picture, as: name) && access.read(kind, name).map(picture.looksLike) == true
            }
            if took {
                worn.insert(kind)
            } else {
                log.error("The pointer \(kind.rawValue, privacy: .public) can't be changed; the Mac's own stays")
                putBack(kind.names)
                if kind == .arrow {
                    putBack(worn.flatMap(\.names))
                    look = [:]
                    if trouble == nil { trouble = .refused }
                    break
                }
            }
        }
        access.refresh()
    }

    /// Exactly as they were, and read back to be sure.
    private func putBack(_ names: [String]) {
        guard !names.isEmpty else { return }
        let kinds = Dictionary(uniqueKeysWithValues: PointerKind.allCases.flatMap { kind in kind.names.map { ($0, kind) } })
        var stuck: [String] = []
        for name in names {
            guard let kind = kinds[name], let own = originals[name] else { continue }
            let isBack = access.read(kind, name) == own || (0..<2).contains { _ in access.write(own, as: name) && access.read(kind, name) == own }
            if isBack { worn.remove(kind) } else { stuck.append(name) }
        }
        if stuck.isEmpty {
            if trouble == .notBack || trouble == .refused { trouble = nil }
        } else {
            log.error("\(stuck.count) of the Mac's own pointers didn't go back")
            trouble = .notBack
        }
        access.refresh()
    }

    // MARK: The note on disk

    public static func readOriginals(_ note: URL) -> [String: PointerPicture]? {
        guard let data = try? Data(contentsOf: note), let plain = try? (data as NSData).decompressed(using: .lzfse) else { return nil }
        return try? PropertyListDecoder().decode([String: PointerPicture].self, from: plain as Data)
    }

    /// It stays there, also after they're back: it's the way out if anything is ever left on.
    private func save(_ originals: [String: PointerPicture]) -> Bool {
        do {
            let coder = PropertyListEncoder()
            coder.outputFormat = .binary
            try FileManager.default.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true)
            try ((coder.encode(originals) as NSData).compressed(using: .lzfse) as Data).write(to: note, options: .atomic)
        } catch {
            log.error("Couldn't save the Mac's own pointers: \(error.localizedDescription, privacy: .public)")
            return false
        }
        return Self.readOriginals(note) == originals
    }
}
