import AppKit

/// The pictures macOS has registered for its pointers, read and changed through the window server.
///
/// **Private API #3.** Nothing public changes the pointer outside an app's own windows. The names were found in
/// CoreGraphics' own list of symbols and tried on macOS 27.2.1 (`docs/ARCHITECTURE.md`). Each is looked up when Glyo
/// runs: if one is missing, `isAvailable` is false and the Mac keeps its own pointers.
@MainActor
public final class WindowServerPointers: PointerPictureAccess {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Read = @convention(c) (Int32, UnsafePointer<CChar>, UnsafeMutablePointer<CGSize>, UnsafeMutablePointer<CGPoint>, UnsafeMutablePointer<UInt>,
                                             UnsafeMutablePointer<CGFloat>, UnsafeMutablePointer<Unmanaged<CFArray>?>) -> Int32
    private typealias Write = @convention(c) (Int32, UnsafePointer<CChar>, Bool, Bool, CGSize, CGPoint, UInt, CGFloat, CFArray, UnsafeMutablePointer<Int32>) -> Int32
    /// macOS's own pointer by number. It also loads one that no app has used since login.
    private typealias Load = @convention(c) (Int32, Int32, UnsafeMutablePointer<Unmanaged<CFArray>?>, UnsafeMutablePointer<CGSize>, UnsafeMutablePointer<CGPoint>,
                                             UnsafeMutablePointer<UInt>, UnsafeMutablePointer<CGFloat>) -> Int32

    private let connection: Int32
    private let readCall: Read?
    private let writeCall: Write?
    private let loadCall: Load?

    public var isAvailable: Bool { readCall != nil && writeCall != nil && loadCall != nil }

    public init() {
        func call<T>(_ name: String, as type: T.Type) -> T? {
            // -2 is RTLD_DEFAULT: everything AppKit has already loaded.
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
        }
        guard let connect = call("CGSMainConnectionID", as: Connection.self) else {
            (connection, readCall, writeCall, loadCall) = (0, nil, nil, nil)
            return
        }
        connection = connect()
        readCall = call("CGSCopyRegisteredCursorImages", as: Read.self)
        writeCall = call("CGSRegisterCursorWithImages", as: Write.self)
        loadCall = call("CoreCursorCopyImages", as: Load.self)
    }

    public func read(_ kind: PointerKind) -> PointerPicture? {
        if let now = registered(kind.name) { return now }
        guard let loadCall else { return nil }
        var images: Unmanaged<CFArray>?, size = CGSize.zero, tip = CGPoint.zero, frames: UInt = 0, seconds: CGFloat = 0
        _ = loadCall(connection, Int32(kind.number), &images, &size, &tip, &frames, &seconds)
        images?.release()
        return registered(kind.name)
    }

    public func isGlyos(_ kind: PointerKind) -> Bool? {
        // The smallest picture is enough, and a moving one is a single tall picture.
        if let smallest = raw(kind.name)?.images.min(by: { $0.width < $1.width }) { return PointerPicture.Pixels(smallest)?.isMarked ?? false }
        return read(kind)?.isGlyos
    }

    private func registered(_ name: String) -> PointerPicture? {
        guard let raw = raw(name) else { return nil }
        let pixels = raw.images.compactMap(PointerPicture.Pixels.init)
        guard pixels.count == raw.images.count else { return nil }
        return PointerPicture(size: raw.size, tip: raw.tip, frames: raw.frames, secondsPerFrame: raw.seconds, images: pixels)
    }

    private func raw(_ name: String) -> (size: CGSize, tip: CGPoint, frames: Int, seconds: Double, images: [CGImage])? {
        guard let readCall else { return nil }
        var images: Unmanaged<CFArray>?, size = CGSize.zero, tip = CGPoint.zero, frames: UInt = 0, seconds: CGFloat = 0
        let result = readCall(connection, name, &size, &tip, &frames, &seconds, &images)
        guard let all = images?.takeRetainedValue() as? [CGImage], result == 0, !all.isEmpty else { return nil }
        return (size, tip, Int(frames), seconds, all)
    }

    public func write(_ picture: PointerPicture, as kind: PointerKind) -> Bool {
        guard let writeCall else { return false }
        let images = picture.images.compactMap(\.image)
        guard images.count == picture.images.count, !images.isEmpty else { return false }
        var seed: Int32 = 0
        return writeCall(connection, kind.name, true, true, picture.size, picture.tip, UInt(picture.frames), picture.secondsPerFrame, images as CFArray, &seed) == 0
    }
}
