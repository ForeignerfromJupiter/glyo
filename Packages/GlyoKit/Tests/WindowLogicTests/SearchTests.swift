import GlyoModel
import Testing
@testable import WindowLogic

/// The way people would ask for each of the 93 settings in `.akatsuki/app-3/where-everything-goes.md`, by its number. 94 to 96 came with how the pointer looks, 97 with forgetting a mouse.
private let asks: [(Int, String)] = [
    (1, "scrolling preset"), (1, "precise scrolling"), (2, "scroll speed"), (2, "scrolling is too slow"), (3, "slides too far"), (3, "glide length"),
    (4, "glide after scrolling"), (4, "stop the page gliding"), (5, "reset scrolling to normal"), (6, "acceleration when I spin fast"), (6, "fast scrolling jumps too much"),
    (7, "trackpad slow-down"), (7, "stop like a trackpad"), (8, "smooth scrolling"), (8, "scrolling is jumpy"), (9, "wrong direction"), (9, "reverse scrolling"),
    (10, "wheel spins free"), (10, "ratchet mode"), (11, "how hard do I have to flick for free spin"), (12, "clicks feel too strong"), (13, "finer wheel steps"),
    (14, "volume changes by itself"), (14, "wheel over a video"), (15, "finish scrolling the page first"), (15, "video slides under the pointer"),
    (16, "key for smaller steps"), (17, "scroll faster while holding a key"), (18, "hold shift to scroll sideways"), (19, "try scrolling on a long page"),
    (20, "canvas to try on"), (21, "compare two glides"), (22, "record my scrolling"),
    (23, "change what a button does"), (24, "double click"), (25, "hold a button"), (26, "drag up with a button"), (27, "pan by holding a button"),
    (28, "zoom with a button and the wheel"), (29, "press two buttons together"), (30, "make the button normal again"), (31, "mission control on a button"),
    (31, "copy and paste with the mouse"), (32, "play and pause music"), (33, "middle click"), (33, "button to switch dpi"), (34, "keyboard shortcut"),
    (35, "menu command"), (36, "open an app with a button"), (37, "open a website"), (38, "run an apple shortcut"), (39, "applescript"), (40, "shell command"),
    (41, "which button opens the ring"), (42, "hold or press to open the ring"), (43, "number of bubbles"), (44, "ring is too small"), (45, "ring on a link"),
    (46, "change a bubble"), (47, "folder in the ring"), (48, "show my open windows in the ring"), (49, "empty bubble"), (50, "move the bubbles around"),
    (51, "add an app to the ring"), (52, "remove an app from the ring"), (53, "try the ring"), (54, "reset the ring"), (55, "how does the ring work"), (56, "different ring for figma"),
    (57, "thumb wheel"), (57, "zoom with the thumb wheel"), (58, "rest my thumb on the thumb wheel"), (59, "thumb wheel goes the wrong way"), (60, "skip in videos"), (61, "allow safari"),
    (61, "allow the browser"), (62, "pointer shakes"), (62, "mouse acceleration"), (63, "pointer speed"), (63, "cursor is too slow"), (64, "dpi"), (64, "sensor speed"), (65, "polling rate"), (65, "report rate"),
    (66, "change settings only in one app"), (67, "add an app"), (68, "different on my second display"), (69, "only one mouse"), (70, "turn glyo off in a game"), (70, "disable in an app"),
    (71, "what is different in figma"), (72, "same as every app again"), (73, "delete a profile"), (74, "export one profile"), (75, "export all profiles"), (75, "back up my settings"), (76, "import profiles"),
    (77, "rename my mouse"), (78, "battery"), (79, "set up my buttons again"), (79, "a button does nothing"), (80, "restore device defaults"), (80, "put the mouse back"),
    (81, "turn the mouse back on"), (82, "test my mouse"), (83, "what is glyo doing"), (84, "product id"), (85, "trackpad"),
    (86, "open at login"), (86, "start automatically"), (87, "check for updates automatically"), (88, "update glyo"), (89, "emergency off"), (89, "panic shortcut"),
    (90, "request a feature"), (91, "report a bug"), (92, "license"), (92, "which version do I have"), (93, "permissions"), (93, "accessibility permission"),
    (14, "youtube volume"), (18, "horizontal scroll"), (57, "horizontal scroll"), (10, "smart shift"), (41, "radial menu"), (94, "pointer size"),
    (94, "bigger pointer"), (94, "bigger cursor"), (94, "pointer colour"), (94, "pointer color"), (94, "change my cursor"), (95, "can't find my pointer"), (95, "crosshair"), (95, "I lose my cursor"),
    (97, "forget a mouse"), (97, "remove my old mouse"), (97, "disconnected mouse"), (95, "spotlight"), (96, "show my clicks"), (96, "pointer trail"),
]

@Suite struct SearchTests {
    private func found(_ text: String) -> [Finding] { Finding.all(for: text) }

    /// Every setting has a place, and only the 97 that exist are there.
    @Test func everySettingIsInIt() {
        #expect(Set(Finding.everything.flatMap(\.numbers)) == Set(1...97))
        #expect(Set(asks.map(\.0)) == Set(1...97))
        #expect(Set(Finding.everything.map(\.title)).count == Finding.everything.count)
    }

    @Test(arguments: asks) func plainWordsFindIt(_ number: Int, _ ask: String) {
        let first = found(ask).prefix(3)
        #expect(first.contains { $0.numbers.contains(number) }, "“\(ask)” finds \(first.map(\.title))")
    }

    /// Picture 13: what it finds, in this order.
    @Test func theDrawnOne() {
        #expect(found("slides too far").map(\.title) == ["How far the page glides", "How fast spins behave", "How the page stops"])
    }

    /// The five on the page lead where they say.
    @Test func theOnesYouCanAlsoType() {
        #expect(Finding.ideas == ["Volume changes by itself", "Pointer shakes", "Wrong direction", "Turn Glyo off in a game", "Wheel spins free"])
        #expect(Finding.ideas.map { found($0).first?.numbers.first } == [14, 62, 9, 70, 10])
    }

    @Test(arguments: [("scrol speeed", 2), ("SMOOTH SCROLLING!", 8), ("  batery ", 78), ("volum", 14), ("aceleration", 62), ("open slack", 36), ("scrolling in figma is too fast", 2), ("mouse is laggy", 65), ("the pointer moves too slow on my 4k monitor", 63)])
    func typosAndHalfWords(_ ask: String, _ number: Int) {
        #expect(found(ask).prefix(3).contains { $0.numbers.contains(number) }, "\(found(ask).map(\.title))")
    }

    /// The first answer, and the ring's size isn't what was asked.
    @Test func thePointersSizeIsNotTheRings() {
        for ask in ["bigger pointer", "pointer size", "pointer colour"] { #expect(found(ask).first?.numbers == [94], "\(found(ask).map(\.title))") }
        for ask in ["can't find my pointer", "crosshair"] { #expect(found(ask).first?.numbers == [95], "\(found(ask).map(\.title))") }
        for ask in ["pointer size", "bigger cursor"] { #expect(!found(ask).contains { $0.numbers.contains(43) || $0.numbers.contains(14) }, "\(found(ask).map(\.title))") }
    }

    /// The names on the tiles, as people type them, also halfway.
    @Test func everyLookAndEffectByItsName() {
        for arrow in PointerArrow.allCases { #expect(found(LookWords.name(arrow)).first?.numbers == [94], "\(arrow): \(found(LookWords.name(arrow)).map(\.title))") }
        for effect in [PointerEffect.thread, .glow, .lines] {
            let name = LookWords.name(effect), number = effect == .thread ? 96 : 95
            #expect(found(name).first?.numbers == [number], "\(name): \(found(name).map(\.title))")
        }
        // The Mac's own search is called Spotlight too.
        #expect(found("spotlight").prefix(2).contains { $0.numbers == [95] })
        // These two are words for other things too.
        for name in ["clicks", "clicks effect", "scroll effect", "scroll around the pointer"] {
            #expect(found(name).contains { $0.numbers == [96] }, "\(name): \(found(name).map(\.title))")
        }
        #expect(found("thre").first?.numbers == [96])
    }

    @Test(arguments: [("screen went dark", 95), ("dark", 95), ("why is my screen dark", 95), ("everything is dark", 95), ("dim the screen", 95),
                      ("normal cursor", 94), ("normal pointer", 94), ("old cursor back", 94), ("mac cursor", 94), ("get my arrow back", 94), ("orange arrow", 94), ("ring around the clicks", 96)])
    func whatTheLooksDo(_ ask: String, _ number: Int) {
        #expect(found(ask).first?.numbers == [number], "\(found(ask).map(\.title))")
    }

    @Test func nothingFitsIsNothing() {
        #expect(found("").isEmpty)
        #expect(found("   ").isEmpty)
        #expect(found("xqzzv").isEmpty)
        #expect(found("banana bread").isEmpty)
        #expect(found("the").count <= 5)
    }

    @Test func neverMoreThanFitOnThePage() {
        for (_, ask) in asks { #expect(found(ask).count <= Finding.most) }
        #expect(found("wheel").count > 1)
    }

    /// Plain words, no dashes, and no name of today's page that nobody would know.
    @Test func itsWordsArePlain() {
        for f in Finding.everything {
            #expect(!(f.title + f.detail).contains("—"))
            #expect(f.control != nil || !f.detail.isEmpty, "\(f.title)")
        }
    }
}
