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

    /// The size and the tip of the Mac's own picture on macOS 27.2.1, where the numbers were checked. Other versions may
    /// use a number for something else; the size tells most of those apart (`PointerSwapper.isTheOne`).
    public var macs: (size: CGSize, tip: CGPoint) {
        func own(_ w: Double, _ h: Double, _ x: Double, _ y: Double) -> (size: CGSize, tip: CGPoint) { (CGSize(width: w, height: h), CGPoint(x: x, y: y)) }
        return switch self {
        case .arrow, .no, .busy, .copy, .menu, .gone: own(28, 40, 5, 5)
        case .bar: own(23, 22, 12, 11)
        case .alias: own(16, 21, 11, 3)
        case .closed, .open: own(32, 32, 15, 16)
        case .hand: own(32, 32, 12, 8)
        case .colWest, .colEast, .move: own(24, 24, 12, 12)
        case .col: own(30, 24, 15, 12)
        case .cross: own(24, 24, 11, 11)
        case .rowNorth: own(24, 24, 12, 13)
        case .rowSouth: own(24, 24, 12, 11)
        case .row: own(24, 28, 12, 14)
        case .vbar: own(22, 21, 11, 10)
        case .toEast, .ew, .toWest: own(24, 18, 12, 9)
        case .toNorthEast, .nesw, .toNorthWest, .nwse, .toSouthEast, .toSouthWest: own(22, 22, 11, 11)
        case .toNorth, .ns, .toSouth: own(18, 28, 9, 14)
        case .help, .cell: own(18, 18, 9, 9)
        case .zoomin, .zoomout: own(28, 26, 12, 11)
        }
    }

    /// The macOS the numbers were tried on.
    public static let checkedOn = 27

    /// No other pointer has this size and tip, so a number that means something else is noticed.
    var cannotBeMistaken: Bool {
        hasName || !Self.allCases.contains { $0 != self && $0.macs.size == macs.size && $0.macs.tip == macs.tip }
    }

    /// Known by its name, not only by a number.
    var hasName: Bool { self == .arrow || self == .bar }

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
