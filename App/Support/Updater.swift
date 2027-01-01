import AppKit
import Sparkle
import os

/// Automatic updates (PRD: Sparkle 2 with an EdDSA-signed appcast on GitHub Pages). This is Glyo's only network
/// call, and the gear in the window turns it off. Sparkle runs on the main thread only; the input thread never sees it.
@MainActor
enum Updater {
    private static let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "updates")
    private static let feed = FeedDelegate()
    private static let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: feed, userDriverDelegate: nil)

    /// True once Sparkle is running. Builds without the update key (and debug builds without a test feed) never
    /// start it, so they never touch the network and never offer to replace themselves.
    private(set) static var isRunning = false

    /// The version Sparkle has found and the person hasn't installed or skipped yet, for the menu.
    fileprivate(set) static var waitingVersion: String?

    static func start() {
        guard !isRunning, hasPublicKey else { return }
        #if DEBUG
        // A dev build only checks a test feed given with `-GlyoFeedURL <url>` (to try an update end to end).
        guard FeedDelegate.debugFeed != nil else { return }
        #endif
        do {
            try controller.updater.start()
            isRunning = true
        } catch {
            log.error("Updates couldn't start: \(error.localizedDescription, privacy: .public)")
        }
    }

    #if DEBUG
    static func pretend(waiting version: String) { waitingVersion = version }
    /// For pictures of the window: looks as in a release, and still never goes online.
    private(set) static var isPretending = false
    static func pretendToRun() { isRunning = true; isPretending = true }
    #endif

    static func checkForUpdates() {
        guard isRunning else { return }
        #if DEBUG
        if isPretending { return }
        #endif
        controller.checkForUpdates(nil)
    }

    /// Sparkle keeps this setting itself (on by default, from `SUEnableAutomaticChecks` in Info.plist).
    static var checksAutomatically: Bool {
        get {
            #if DEBUG
            if isPretending { return true }
            #endif
            return isRunning && controller.updater.automaticallyChecksForUpdates
        }
        set {
            #if DEBUG
            if isPretending { return }
            #endif
            guard isRunning else { return }
            controller.updater.automaticallyChecksForUpdates = newValue
        }
    }

    private static var hasPublicKey: Bool {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        return !key.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// Points a debug build at a test feed. Release builds use `SUFeedURL` from Info.plist.
private final class FeedDelegate: NSObject, SPUUpdaterDelegate, Sendable {
    static var debugFeed: String? {
        #if DEBUG
        let url = UserDefaults.standard.string(forKey: "GlyoFeedURL") ?? ""
        return url.isEmpty ? nil : url
        #else
        nil
        #endif
    }

    func feedURLString(for updater: SPUUpdater) -> String? { Self.debugFeed }

    // Sparkle calls its delegate on the main thread.
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.displayVersionString
        MainActor.assumeIsolated { Updater.waitingVersion = version }
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        MainActor.assumeIsolated { Updater.waitingVersion = nil }
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate updateItem: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip { MainActor.assumeIsolated { Updater.waitingVersion = nil } }
    }
}
