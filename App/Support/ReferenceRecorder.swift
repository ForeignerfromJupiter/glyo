import AppKit
import InputCore
import Observation

/// Runs the guided reference recordings.
@MainActor
@Observable
final class ReferenceRecorder {
    enum Reference: String, CaseIterable, Identifiable {
        case trackpadGentle = "trackpad-gentle-flick"
        case trackpadHard = "trackpad-hard-flick"
        case mxSlow = "mx-master-slow-ratchet"
        case mxFreeSpin = "mx-master-free-spin"
        case g304Slow = "g304-slow"
        case g304Fast = "g304-fast"

        var id: Self { self }

        var title: String {
            switch self {
            case .trackpadGentle: "Trackpad: gentle flick"
            case .trackpadHard: "Trackpad: hard flick"
            case .mxSlow: "MX Master 3S: slow clicks"
            case .mxFreeSpin: "MX Master 3S: free-spin flick"
            case .g304Slow: "G304: slow clicks"
            case .g304Fast: "G304: fast spin"
            }
        }

        var instructions: String {
            switch self {
            case .trackpadGentle: "Two-finger flick down the list a few times, gently, and let it glide to a stop each time."
            case .trackpadHard: "Two-finger flick hard a few times, and let it glide to a stop each time."
            case .mxSlow: "In ratchet mode, turn the wheel one click at a time, about twice a second."
            case .mxFreeSpin: "Switch to free-spin, give the wheel one strong flick, and let it spin out."
            case .g304Slow: "Turn the wheel one click at a time, about twice a second."
            case .g304Fast: "Spin the wheel quickly for a second, then stop."
            }
        }
    }

    private let input: InputController
    private(set) var recording: Reference?
    private(set) var secondsLeft = 0
    private(set) var saved: Set<Reference> = []
    @ObservationIgnored private var timer: Timer?

    init(input: InputController) {
        self.input = input
        refreshSaved()
    }

    func record(_ reference: Reference) {
        guard recording == nil else { return }
        recording = reference
        secondsLeft = 6
        input.startRecording()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.countDown() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func countDown() {
        secondsLeft -= 1
        guard secondsLeft <= 0, let reference = recording else { return }
        timer?.invalidate()
        timer = nil
        let result = input.stopRecording(label: reference.title)
        do {
            try FileManager.default.createDirectory(at: AppPaths.recordings, withIntermediateDirectories: true)
            try result.encoded().write(to: url(for: reference), options: .atomic)
            HUD.show("Saved \(result.samples.count) scroll samples", symbol: "checkmark.circle")
        } catch {
            HUD.show("Couldn't save the recording", symbol: "exclamationmark.triangle")
        }
        recording = nil
        refreshSaved()
    }

    func revealFolder() {
        try? FileManager.default.createDirectory(at: AppPaths.recordings, withIntermediateDirectories: true)
        NSWorkspace.shared.open(AppPaths.recordings)
    }

    private func url(for reference: Reference) -> URL {
        AppPaths.recordings.appendingPathComponent("reference-\(reference.rawValue).json")
    }

    private func refreshSaved() {
        saved = Set(Reference.allCases.filter { FileManager.default.fileExists(atPath: url(for: $0).path) })
    }
}
