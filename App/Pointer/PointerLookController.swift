import AppKit
import GestureEmulation
import GlyoModel
import os

/// Keeps the pointer looking the way the settings say: Glyo's pictures through `PointerSwapper`, the light around it
/// through `EffectsController`. Everything of it goes on pause, quit and emergency off, and the Mac's own comes back.
@MainActor
final class PointerLookController {
    let effects = EffectsController()
    /// How many pointers have Glyo's pictures, and why not, for the page.
    var onChange: ((_ worn: Int, _ trouble: PointerSwapper.Trouble?) -> Void)?
    /// Esc was pressed with the spotlight on.
    var onEscape: (() -> Void)?

    private struct Wish: Equatable {
        var arrow: PointerArrow
        var size: PointerSize
        var glows: Bool
    }

    private let swapper: PointerSwapper
    private var wish: Wish?
    private var making: Task<Void, Never>?
    private var looking: Timer?
    private var observers: [NSObjectProtocol] = []
    private lazy var escape = HotKey(key: 53, modifiers: 0, id: 2) { [weak self] in self?.onEscape?() }
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "pointer")

    init(originals: URL, access: PointerPictureAccess) {
        swapper = PointerSwapper(originals: originals, access: access)
    }

    /// At launch, before anything else.
    func restoreLeftovers() {
        swapper.restoreLeftovers()
        if swapper.trouble != nil { tell() }
    }

    /// - Parameters:
    ///   - isActive: not paused, not in safe mode.
    ///   - drawsHere: the app in front isn't one where Glyo is off.
    func apply(_ look: PointerLook, isActive: Bool, drawsHere: Bool) {
        let light = isActive && drawsHere ? look.drawn : []
        effects.apply(light, spotlight: look.spotlight)
        if light.contains(.spotlight) { escape.register() } else { escape.unregister() }

        let next = isActive ? look.arrow.map { Wish(arrow: $0, size: look.size, glows: look.glowsInPicture) } : nil
        guard next != wish else { return }
        wish = next
        making?.cancel()
        if next == nil {
            swapper.restoreAll()
            tell()
        } else {
            put(again: false)
        }
        watch()
    }

    /// Quitting: the Mac's own pointers first, then the light.
    func stop() {
        making?.cancel()
        wish = nil
        swapper.restoreAll()
        effects.stop()
        escape.unregister()
        watch()
    }

    /// Somebody asks for it again after it didn't work.
    func retry() {
        guard wish != nil else { return }
        making?.cancel()
        put(again: true)
    }

    /// The pictures are drawn in the background and put on one by one, the arrow first.
    private func put(again: Bool) {
        guard let wish else { return }
        making = Task { [weak self] in
            for kind in PointerKind.allCases {
                let picture = await Task.detached(priority: .userInitiated) {
                    PointerArtist.picture(kind, wish.arrow, size: wish.size, glows: wish.glows)
                }.value
                guard let self, !Task.isCancelled, self.wish == wish else { return }
                guard let picture else { continue }
                self.swapper.wear([kind: picture], again: again)
                // The arrow itself didn't take: the rest would only look wrong beside it.
                if self.swapper.trouble != nil { break }
            }
            self?.tell()
        }
    }

    private func tell() { onChange?(swapper.worn.count, swapper.trouble) }

    // MARK: What macOS takes away

    private func watch() {
        // Also while the Mac's own didn't all go back.
        guard wish != nil || swapper.trouble == .notBack else {
            looking?.invalidate()
            looking = nil
            observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
            observers = []
            return
        }
        guard looking == nil else { return }
        // Once a minute is a few thousandths of a percent of the processor.
        looking = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        looking?.tolerance = 20
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lookSoon() }
            })
        }
    }

    /// Displays, sleep and login sessions: macOS may load its own pointers a moment later.
    func lookSoon() {
        guard looking != nil else { return }
        for delay in [0.3, 3] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.look() } }
    }

    private func look() {
        if wish == nil, swapper.trouble == .notBack {
            swapper.restoreAll()
            tell()
            watch()
            return
        }
        guard wish != nil, making?.isCancelled != false || swapper.worn.count > 0 else { return }
        if swapper.isGone() {
            making?.cancel()
            put(again: true)
        } else if swapper.trouble != nil {
            tell()
        }
    }
}

#if DEBUG
/// For scripts and pictures: a screen that isn't this Mac's. The real pointer is never touched.
@MainActor
final class PretendPointers: PointerPictureAccess {
    private var registered: [PointerKind: PointerPicture] = [:]
    let isAvailable: Bool
    init(isAvailable: Bool = true) { self.isAvailable = isAvailable }

    func read(_ kind: PointerKind) -> PointerPicture? {
        registered[kind] ?? PointerPicture(size: kind.box, tip: kind.tip, images: [.init(width: 8, height: 8, bytes: Data(count: 256))])
    }
    func isGlyos(_ kind: PointerKind) -> Bool? { read(kind)?.isGlyos }
    func write(_ picture: PointerPicture, as kind: PointerKind) -> Bool {
        registered[kind] = picture
        return true
    }
}
#endif
