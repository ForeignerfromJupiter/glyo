import GlyoModel
import InputCore
import Observation
import SwiftUI

/// Feel playground (PRD F9, scroll part): surfaces to try scrolling on, live while settings change,
/// plus the guided reference recordings for the feel lab (upgrade 5).
struct PlaygroundView: View {
    @Bindable var store: SettingsStore
    let recorder: ReferenceRecorder

    enum Surface: String, CaseIterable, Identifiable {
        case list = "Long list"
        case canvas = "Canvas"
        case compare = "Compare"
        case record = "Record reference"
        var id: Self { self }
    }

    @State private var surface: Surface = {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "GlyoOpenPlayground"), let surface = Surface(rawValue: name) { return surface }
        #endif
        return .list
    }()

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Picker("Surface", selection: $surface) {
                    ForEach(Surface.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                Picker("Preset", selection: Binding(get: { store.scrolling.preset }, set: { store.choose($0) })) {
                    ForEach(ScrollPreset.allCases) { Text($0.displayName).tag($0) }
                }
                .frame(maxWidth: 200)
            }
            .padding(.horizontal)

            switch surface {
            case .list: LongList()
            case .canvas: PanCanvas()
            case .compare: CompareView(store: store)
            case .record: ReferenceRecordingView(recorder: recorder)
            }
        }
    }
}

/// Try both slow-downs without knowing which is which, then keep the better one.
///
/// The version you're on is live (it's the real scroll engine) but only as a trial: nothing is saved until you pick,
/// and leaving goes back to what you had.
private struct CompareView: View {
    let store: SettingsStore

    enum Side: String, CaseIterable { case a = "A", b = "B" }

    @State private var side: Side = .a
    /// Shuffled each round, so neither the order nor the name gives it away.
    @State private var curves: [Side: GlideCurve] = CompareView.shuffled()
    @State private var tried: Set<Side> = [.a]
    @State private var original: GlideCurve?
    @State private var picked: GlideCurve?

    private static func shuffled() -> [Side: GlideCurve] {
        Bool.random() ? [.a: .classic, .b: .trackpad] : [.a: .trackpad, .b: .classic]
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if !store.settings.scrolling.tuning.momentum {
                    Text("This compares how glides slow down. Turn on Feel → Glide after scrolling first.")
                        .foregroundStyle(.secondary)
                } else if let picked {
                    result(picked)
                } else {
                    question
                }
            }
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .padding(.horizontal)
            .padding(.bottom, 8)
            Divider()
            LongList()
        }
        .onAppear(perform: start)
        .onDisappear { store.tryGlide(nil, in: .settings) }
        .onChange(of: side) {
            tried.insert(side)
            if picked == nil { store.tryGlide(curves[side], in: .settings) }
        }
    }

    private var question: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Spin the wheel, let the page glide, then switch.").font(.headline)
                Text(tried.count < 2 ? "Try A a few times, then B." : "Switch as often as you like. Keep the one that feels better.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            PillPicker(selection: $side, options: Side.allCases.map { ($0, $0.rawValue) })
                .frame(width: 120)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Version to try")
            Button("Keep \(side.rawValue)") {
                guard let curve = curves[side] else { return }
                store.settings = store.settings.withGlideCurve(curve)
                store.tryGlide(nil, in: .settings)
                withAnimation(motion(.snappy(duration: 0.25))) { picked = curve }
            }
            .buttonStyle(.borderedProminent)
            .disabled(tried.count < 2)
            .help(tried.count < 2 ? "Try both first" : "Use this one everywhere")
        }
    }

    private func result(_ curve: GlideCurve) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2).foregroundStyle(.green).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("You picked \(curve.displayName)\(curve == original ? ", the one you already had" : "").").font(.headline)
                Text("It's now used everywhere. You can change it in Feel → Slow-down.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Compare Again") {
                withAnimation(motion(.snappy(duration: 0.25))) { start() }
            }
        }
    }

    private func start() {
        original = store.settings.scrolling.glideCurve
        picked = nil
        curves = Self.shuffled()
        side = .a
        tried = [.a]
        store.tryGlide(curves[.a], in: .settings)
    }
}

private struct LongList: View {
    var body: some View {
        List(1...400, id: \.self) { row in
            HStack {
                Text("Row \(row)").monospacedDigit()
                Spacer()
                if row % 25 == 0 { Text("— \(row / 25) of 16 —").foregroundStyle(.secondary) }
            }
            .padding(.vertical, 6)
        }
        .accessibilityLabel("Long list to test scrolling")
    }
}

/// A large grid for horizontal and diagonal panning (thumb wheel, Shift-scroll).
private struct PanCanvas: View {
    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            Canvas { context, size in
                let step: CGFloat = 80
                for x in stride(from: 0, through: size.width, by: step) {
                    for y in stride(from: 0, through: size.height, by: step) {
                        let rect = CGRect(x: x + 4, y: y + 4, width: step - 8, height: step - 8)
                        let shade = ((Int(x / step) + Int(y / step)) % 2 == 0) ? 0.10 : 0.18
                        context.fill(Path(roundedRect: rect, cornerRadius: 8), with: .color(.accentColor.opacity(shade)))
                        context.draw(Text("\(Int(x / step)),\(Int(y / step))").font(.caption2).foregroundStyle(.secondary),
                                     at: CGPoint(x: rect.midX, y: rect.midY))
                    }
                }
            }
            .frame(width: 4000, height: 4000)
        }
        .accessibilityLabel("Large canvas to test panning in two directions")
    }
}

/// Guided recordings that calibrate "Natural" against the user's own trackpad (feel lab).
private struct ReferenceRecordingView: View {
    let recorder: ReferenceRecorder

    var body: some View {
        Form {
            Section {
                ForEach(ReferenceRecorder.Reference.allCases) { reference in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: recorder.saved.contains(reference) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(recorder.saved.contains(reference) ? .green : .secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reference.title).font(.headline)
                            Text(reference.instructions).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if recorder.recording == reference {
                            Text("Recording… \(recorder.secondsLeft)s").monospacedDigit()
                        } else {
                            Button(recorder.saved.contains(reference) ? "Record again" : "Record") {
                                recorder.record(reference)
                            }
                            .disabled(recorder.recording != nil)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(recorder.saved.contains(reference) ? "Saved" : "Not recorded yet")
                }
            } header: {
                Text("Reference recordings")
            } footer: {
                Text("Each recording lasts 6 seconds and captures scrolling only, never keystrokes. Files are saved in Application Support/Glyo/recordings and stay on this Mac. Quit any other mouse app first so it doesn't change the wheel's signals.")
            }
            Button("Show Recordings Folder") { recorder.revealFolder() }
        }
        .formStyle(.grouped)
    }
}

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
