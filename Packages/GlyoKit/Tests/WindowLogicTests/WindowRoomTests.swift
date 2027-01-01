import Foundation
import Testing
@testable import WindowLogic

/// The window on a screen that's smaller than it.
@Suite struct WindowRoomTests {
    private let whole = CGSize(width: 1040, height: 730)
    private func fitted(_ w: CGRect, _ screen: CGRect) -> CGRect { WindowRoom.frame(w, on: screen, whole: whole) }

    /// A MacBook as it comes, and a desk display: nothing changes, wherever the window stands.
    @Test(arguments: [CGRect(x: 0, y: 75, width: 1470, height: 848), CGRect(x: 0, y: 0, width: 2560, height: 1415), CGRect(x: 0, y: 0, width: 1040, height: 730)])
    func whereItFitsNothingChanges(screen: CGRect) {
        #expect(WindowRoom.size(on: screen.size, whole: whole) == whole)
        // Also half off the screen: that's where someone put it.
        for at in [CGPoint(x: 200, y: 100), CGPoint(x: -500, y: -300), CGPoint(x: 1200, y: 90)] {
            let window = CGRect(origin: at, size: whole)
            #expect(fitted(window, screen) == window)
        }
    }

    /// 13-inch at the largest text size, with the menu bar and the Dock.
    @Test func asSmallAsNeededAndNoSmaller() {
        #expect(WindowRoom.size(on: CGSize(width: 1024, height: 553), whole: whole) == CGSize(width: 1024, height: 553))
        // One step larger text than usual: only a little too low.
        #expect(WindowRoom.size(on: CGSize(width: 1280, height: 722), whole: whole) == CGSize(width: 1040, height: 722))
        // Never so small that there's nothing to see.
        #expect(WindowRoom.size(on: CGSize(width: 300, height: 200), whole: whole) == WindowRoom.least)
    }

    @Test func allOfItIsOnTheSmallScreen() {
        let screen = CGRect(x: 1470, y: 80, width: 1024, height: 553)
        #expect(screen.contains(fitted(CGRect(x: 1700, y: 300, width: 1040, height: 730), screen)))
        #expect(screen.contains(fitted(CGRect(x: 1300, y: -200, width: 1040, height: 730), screen)))
    }

    // MARK: More than one display

    private let desk = WindowRoom.Screen(frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), visible: CGRect(x: 0, y: 70, width: 2560, height: 1340))
    private let book = WindowRoom.Screen(frame: CGRect(x: 2560, y: 0, width: 1024, height: 666), visible: CGRect(x: 2560, y: 80, width: 1024, height: 553))
    private func placed(_ w: CGRect, _ screens: [WindowRoom.Screen], main: WindowRoom.Screen) -> CGRect { WindowRoom.frame(w, among: screens, main: main, whole: whole) }

    /// Let go anywhere between a big and a small display: it gets its size once, and doesn't jump back and forth.
    @Test func itSettlesAtOnce() {
        let above = WindowRoom.Screen(frame: CGRect(x: 300, y: 1440, width: 1024, height: 666), visible: CGRect(x: 300, y: 1520, width: 1024, height: 553))
        for other in [book, above] {
            for size in [whole, CGSize(width: 1024, height: 553)] {
                for x in stride(from: -300.0, through: 3500, by: 37) {
                    for y in stride(from: -300.0, through: 2000, by: 41) {
                        let window = CGRect(origin: CGPoint(x: x, y: y), size: size), once = placed(window, [desk, other], main: desk)
                        #expect(placed(once, [desk, other], main: desk) == once, "\(window) to \(once)")
                    }
                }
            }
        }
    }

    /// Its display was unplugged while the window was closed.
    @Test func itsDisplayIsGone() {
        let there = CGRect(x: 2700, y: 200, width: 1024, height: 433), before = CGRect(x: 1400, y: 500, width: 1040, height: 730)
        // To the MacBook alone, which is the main one now and starts at zero.
        let alone = WindowRoom.Screen(frame: CGRect(x: 0, y: 0, width: 1470, height: 956), visible: CGRect(x: 0, y: 75, width: 1470, height: 848))
        for window in [there.offsetBy(dx: 0, dy: 2000), CGRect(x: 5000, y: 100, width: 1040, height: 730), CGRect(x: -3000, y: -900, width: 1040, height: 730)] {
            #expect(placed(window, [alone], main: alone) == CGRect(x: 215, y: 134, width: 1040, height: 730))
        }
        // A corner that's left without its top can't be seen or dragged. With enough of its top, it stays where it was put.
        #expect(alone.visible.contains(placed(CGRect(x: 1300, y: 850, width: 1040, height: 730), [alone], main: alone)))
        #expect(placed(CGRect(x: 1300, y: 100, width: 1040, height: 730), [alone], main: alone) == CGRect(x: 1300, y: 100, width: 1040, height: 730))
        #expect(placed(before, [desk, book], main: book) == before)
    }

    /// The top stays where it is when there's room for it, so the window doesn't jump under the pointer.
    @Test func itGrowsBackDownwards() {
        let small = CGRect(x: 100, y: 200, width: 1024, height: 553), screen = CGRect(x: 0, y: 0, width: 1920, height: 1055)
        #expect(fitted(small, screen) == CGRect(x: 100, y: 23, width: 1040, height: 730))
        #expect(fitted(CGRect(x: 1000, y: 10, width: 1024, height: 553), screen) == CGRect(x: 880, y: 0, width: 1040, height: 730))
    }
}
