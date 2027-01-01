import AppKit
import GestureEmulation
import GlyoModel

/// Keeps the pointer looking the way the settings say: Glyo's pictures through `PointerKeeper`, the light around it
/// through `EffectsController`. Everything of it goes on pause, quit and emergency off, and the Mac's own comes back.
@MainActor
final class PointerLookController {
    let effects = EffectsController()
    let pictures: PointerKeeper
    /// Esc was pressed with the spotlight on.
    var onEscape: (() -> Void)?
    /// Whether Esc reaches Glyo. Another app can have taken it.
    var onEscapeWorks: ((Bool) -> Void)?

    private lazy var escape = HotKey(key: 53, modifiers: 0, id: 2) { [weak self] in self?.onEscape?() }

    init(originals: URL, access: PointerPictureAccess) { pictures = PointerKeeper(originals: originals, access: access) }

    /// - Parameters:
    ///   - isActive: not paused, not in safe mode.
    ///   - drawsHere: the app in front isn't one where Glyo is off.
    func apply(_ look: PointerLook, isActive: Bool, drawsHere: Bool) {
        let light = isActive && drawsHere ? look.drawn : []
        effects.apply(light, spotlight: look.spotlight)
        if light.contains(.spotlight) {
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "GlyoNoEscape") { onEscapeWorks?(false); return wear(look, isActive) }
            #endif
            onEscapeWorks?(escape.register())
        } else {
            escape.unregister()
        }
        wear(look, isActive)
    }

    private func wear(_ look: PointerLook, _ isActive: Bool) {
        pictures.wear(isActive ? look.arrow.map { .init(arrow: $0, size: look.size, glows: look.glowsInPicture) } : nil)
    }

    /// Quitting: the Mac's own pointers first, then the light.
    func stop() {
        pictures.stop()
        effects.stop()
        escape.unregister()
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
        registered[kind] ?? PointerPicture(size: kind.macs.size, tip: kind.macs.tip, images: [.init(width: 8, height: 8, bytes: Data(count: 256))])
    }
    func isGlyos(_ kind: PointerKind) -> Bool? { read(kind)?.isGlyos }
    func write(_ picture: PointerPicture, as kind: PointerKind) -> Bool {
        registered[kind] = picture
        return true
    }
}
#endif
