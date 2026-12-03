import Foundation

/// Reads and writes the crash-loop marker in Application Support. Main thread only.
public struct LaunchGuardStore: Sendable {
    public let fileURL: URL

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("launch-state.json")
    }

    public func load() -> LaunchGuard.State {
        guard let data = try? Data(contentsOf: fileURL),
              let state = try? JSONDecoder().decode(LaunchGuard.State.self, from: data)
        else { return LaunchGuard.State() }
        return state
    }

    public func save(_ state: LaunchGuard.State) {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: fileURL, options: .atomic)
        } catch {
            // If the marker can't be written, safe mode just won't trigger. That isn't worth crashing over.
        }
    }
}
