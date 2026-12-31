import DeviceKit
import Foundation
import GlyoModel
import Observation

/// What the drawn part of the menu shows. `StatusMenuController` fills it in; the views only read it.
@MainActor
@Observable
final class MenuModel {
    struct AppTile: Equatable {
        var name: String
        var bundle: String
        var isOff: Bool
    }

    struct Choice: Equatable, Identifiable {
        var length: PauseLength
        var title: String
        var detail: String
        var id: PauseLength { length }
    }

    struct Paused: Equatable {
        var title: String
        var detail: String
        /// How much of the pause is left (1...0). Nil when it has no end.
        var fraction: Double?
    }

    enum Trouble: Equatable { case permission, steppedAside, safeMode }

    enum Controls: Equatable {
        case tiles(AppTile?)
        case choosing([Choice], last: PauseLength)
        case paused(Paused)
        case trouble(Trouble)
        /// No mouse: nothing to pause.
        case none
    }

    /// Something the arrow keys can reach. The matching native menu row is invisible; the drawing lights up instead.
    enum Focus: Equatable { case device(String), pause, choice(PauseLength), app, resume, extend, fix }

    var devices: [DeviceLine] = []
    var hasMouse = false
    var controls: Controls = .none
    var otherMouseApp = false
    var focus: Focus?

    @ObservationIgnored var clickDevice: (DeviceLine) -> Void = { _ in }
    @ObservationIgnored var choosePause: () -> Void = {}
    @ObservationIgnored var cancelChoosing: () -> Void = {}
    @ObservationIgnored var pause: (PauseLength) -> Void = { _ in }
    @ObservationIgnored var resume: () -> Void = {}
    @ObservationIgnored var extend: () -> Void = {}
    @ObservationIgnored var toggleApp: (AppTile) -> Void = { _ in }
    @ObservationIgnored var fix: (Trouble) -> Void = { _ in }
}
