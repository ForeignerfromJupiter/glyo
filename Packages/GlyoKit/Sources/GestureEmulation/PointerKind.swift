import CoreGraphics

/// Every pointer Glyo has a picture for: the arrow and the 35 that go with it.
public enum PointerKind: String, CaseIterable, Codable, Sendable {
    case arrow, bar, hand, open, closed, copy, alias, no, menu, gone, busy, help
    case ew, ns, nesw, nwse, col, row, cross, cell, move, vbar, zoomin, zoomout
    case colEast = "col-e", colWest = "col-w", rowNorth = "row-n", rowSouth = "row-s"
    case toNorth = "to-n", toNorthEast = "to-ne", toEast = "to-e", toSouthEast = "to-se"
    case toSouth = "to-s", toSouthWest = "to-sw", toWest = "to-w", toNorthWest = "to-nw"

    /// Its box at the usual size, in points.
    public var box: CGSize {
        switch self {
        case .arrow, .copy, .alias, .no, .menu, .gone, .busy, .help: CGSize(width: 28, height: 40)
        case .hand: CGSize(width: 36, height: 40)
        case .open, .closed: CGSize(width: 34, height: 36)
        default: CGSize(width: 30, height: 31)
        }
    }

    /// The spot that clicks.
    public var tip: CGPoint {
        switch self {
        case .arrow, .copy, .alias, .no, .menu, .gone, .busy, .help: CGPoint(x: 5, y: 5)
        case .hand: CGPoint(x: 10, y: 6)
        case .open, .closed: CGPoint(x: 17, y: 17)
        default: CGPoint(x: 15, y: 15)
        }
    }

    /// The number macOS gives it. Checked one by one on macOS 27.2.1, by AppKit's own numbers and by eye.
    public var number: Int {
        switch self {
        case .arrow: 0
        case .bar: 1
        case .alias: 2
        case .no: 3
        case .busy: 4
        case .copy: 5
        case .closed: 11
        case .open: 12
        case .hand: 13
        case .colWest: 17
        case .colEast: 18
        case .col: 19
        case .cross: 20
        case .rowNorth: 21
        case .rowSouth: 22
        case .row: 23
        case .menu: 24
        case .gone: 25
        case .vbar: 26
        case .toEast: 27
        case .ew: 28
        case .toNorthEast: 29
        case .nesw: 30
        case .toNorth: 31
        case .ns: 32
        case .toNorthWest: 33
        case .nwse: 34
        case .toSouthEast: 35
        case .toSouth: 36
        case .toSouthWest: 37
        case .toWest: 38
        case .move: 39
        case .help: 40
        case .cell: 41
        case .zoomin: 42
        case .zoomout: 43
        }
    }

    /// The name it's registered under. The arrow and the text bar also have one without the S. That one is never on
    /// screen and can't be read (macOS answers with the other), so Glyo leaves it alone.
    public var name: String {
        switch self {
        case .arrow: "com.apple.coregraphics.ArrowS"
        case .bar: "com.apple.coregraphics.IBeamS"
        default: "com.apple.cursor.\(number)"
        }
    }
}
