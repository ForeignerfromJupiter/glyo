import AppKit
import GlyoModel

/// Keeps Glyo's pictures on the pointer for as long as they're wished for: puts them on again when macOS took them
/// away, and keeps trying when the Mac's own didn't all go back.
@MainActor
public final class PointerKeeper {
    public struct Look: Equatable, Sendable {
        public var arrow: PointerArrow
        public var size: PointerSize
        public var glows: Bool

        public init(arrow: PointerArrow, size: PointerSize, glows: Bool) { (self.arrow, self.size, self.glows) = (arrow, size, glows) }
    }

    private let swapper: PointerSwapper
    private let draw: @Sendable (PointerKind, Look) -> PointerPicture?
    private var onChange: ((_ worn: Int, _ trouble: PointerSwapper.Trouble?) -> Void)?
    private var wish: Look?
    private(set) var making: Task<Void, Never>?
    private var looking: Timer?
    private var observers: [NSObjectProtocol] = []

    public init(originals: URL, access: PointerPictureAccess,
                draw: @escaping @Sendable (PointerKind, Look) -> PointerPicture? = { PointerArtist.picture($0, $1.arrow, size: $1.size, glows: $1.glows) }) {
        (swapper, self.draw) = (PointerSwapper(originals: originals, access: access), draw)
    }

    /// At launch: puts back what a Glyo that crashed or was forced to quit left on.
    /// - Parameter onChange: how many pointers have Glyo's pictures, and why not. Called right away if something's wrong.
    public func begin(onChange: @escaping (_ worn: Int, _ trouble: PointerSwapper.Trouble?) -> Void) {
        self.onChange = onChange
        swapper.restoreLeftovers()
        if swapper.trouble != nil { tell() }
        watch()
    }

    /// - Parameter look: nil gives the Mac its own pointers back.
    public func wear(_ look: Look?) {
        guard look != wish else { return }
        wish = look
        making?.cancel()
        if look == nil {
            swapper.restoreAll()
            tell()
        } else {
            put(again: false)
        }
        watch()
    }

    /// Somebody asks for it again after it didn't work.
    public func retry() {
        guard wish != nil else { return }
        making?.cancel()
        put(again: true)
    }

    /// Quitting: everything back, now.
    public func stop() {
        making?.cancel()
        wish = nil
        swapper.restoreAll()
        watch()
    }

    /// The pictures are drawn in the background and put on one by one, the arrow first.
    private func put(again: Bool) {
        guard let wish else { return }
        making = Task { [weak self, draw] in
            for kind in PointerKind.allCases {
                let picture = await Task.detached(priority: .userInitiated) { draw(kind, wish) }.value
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

    var isWatching: Bool { looking != nil }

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
    public func lookSoon() {
        guard looking != nil else { return }
        for delay in [0.3, 3] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.look() } }
    }

    func look() {
        if wish == nil {
            guard swapper.trouble == .notBack else { return }
            swapper.restoreAll()
            tell()
            watch()
            return
        }
        // Still being put on for the first time.
        guard making?.isCancelled != false || swapper.worn.count > 0 else { return }
        if swapper.isGone() {
            making?.cancel()
            put(again: true)
        } else if swapper.trouble != nil {
            tell()
        }
    }
}
