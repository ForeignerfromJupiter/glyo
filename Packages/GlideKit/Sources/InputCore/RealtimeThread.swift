import CoreFoundation
import Foundation

/// The one dedicated thread that handles every mouse event (and, from M2, every scroll frame).
/// It runs its own run loop and nothing else.
public final class RealtimeThread: @unchecked Sendable {
    public static let threadName = "io.github.foreignerfromjupiter.Glide.realtime"

    /// Written once by the thread before `start()` returns, then read-only.
    public private(set) var runLoop: CFRunLoop?
    private var thread: Thread?

    public init() {}

    /// Starts the thread and waits until its run loop is ready. This is a one-time wait at launch,
    /// before any events flow.
    public func start() {
        guard thread == nil else { return }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            let loop = CFRunLoopGetCurrent()
            self.runLoop = loop
            // A run loop with no sources exits right away. This empty source keeps it alive.
            var context = CFRunLoopSourceContext()
            context.perform = { _ in }
            let keepAlive = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &context)
            CFRunLoopAddSource(loop, keepAlive, .commonModes)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = Self.threadName
        thread.qualityOfService = .userInteractive
        thread.stackSize = 1 << 20
        self.thread = thread
        thread.start()
        ready.wait()
    }

    /// Attaches a run-loop source (for example an event tap) to the RT thread. Adding a source
    /// to another thread's run loop is thread-safe in CoreFoundation.
    public func add(_ source: CFRunLoopSource) {
        guard let runLoop else { return }
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CFRunLoopWakeUp(runLoop)
    }

    /// Runs a block on the RT thread, asynchronously. Never use it for anything that has to be
    /// fast or frequent. It exists for rare control work and the debug "simulate stall" item.
    public func performAsync(_ block: @escaping @Sendable () -> Void) {
        guard let runLoop else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue, block)
        CFRunLoopWakeUp(runLoop)
    }
}
