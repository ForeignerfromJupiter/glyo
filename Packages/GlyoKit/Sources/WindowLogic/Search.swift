import Foundation

/// One thing the search can answer with: what it's called, where it is, and the ways people ask for it.
public struct Finding: Equatable, Identifiable, Sendable {
    /// Where its link leads.
    public enum Goal: Hashable, Sendable {
        case part(MousePart.Kind), wheelMore, looks, tryPage, tryCanvas, tryCompare
        /// A button: its page, one of its ways, or its list of jobs.
        case button, moves, scroll, partner, jobs(JobGroup?)
        case ring, turnThumb, restThumb
        /// The line at the bottom: adding an app, which mouse, and what's in the three dots.
        case addPlace, whichMice, placeMenu, place
        case mouse, setUp, putBack, check, numbers, record
        case glyo, awayMice, licenses, feature, problem, permissions
    }

    /// The control itself, to change it right there.
    public enum Control: Hashable, Sendable { case speed, glide, word(WindowWord) }

    /// What the mouse has to have for it.
    public enum Need: Sendable { case thumbWheel, freeSpin, clickStrength, fineSteps, sensor, reports }

    public var title: String
    /// Without a control: what you'll find there.
    public var detail: String
    public var goal: Goal
    public var control: Control?
    public var need: Need?
    /// Its numbers in the list of every setting.
    public var numbers: [Int]
    var asks: [String]

    public var id: String { title }

    private init(_ numbers: [Int], _ title: String, _ goal: Goal, _ control: Control?, _ need: Need?, _ detail: String, _ asks: [String]) {
        self.numbers = numbers
        self.title = title
        self.goal = goal
        self.control = control
        self.need = need
        self.detail = detail
        self.asks = asks
    }

    init(_ numbers: [Int], _ title: String, _ goal: Goal, _ control: Control, need: Need? = nil, asks: [String]) {
        self.init(numbers, title, goal, control, need, "", asks)
    }

    init(_ numbers: [Int], _ title: String, _ goal: Goal, need: Need? = nil, _ detail: String, asks: [String]) {
        self.init(numbers, title, goal, nil, need, detail, asks)
    }
}

// MARK: Finding

extension Finding {
    public static let most = 4
    /// Each leads to something people notice and can't name.
    public static let ideas = ["Volume changes by itself", "Pointer shakes", "Wrong direction", "Turn Glyo off in a game", "Wheel spins free"]

    /// The best answers, best first.
    public static func all(for text: String) -> [Finding] {
        let typed = words(text)
        // Little words only count when there's nothing else.
        let telling = typed.filter { !little.contains($0) }
        let query = telling.isEmpty ? typed : telling
        guard !query.isEmpty else { return [] }
        let weights = query.map(weight), whole = weights.reduce(0, +)
        var scored: [(finding: Finding, score: Double)] = []
        for (finding, index) in zip(everything, Index.all) {
            var matches = [Double](repeating: 0, count: query.count), best = 0.0, together = 0.0
            for phrase in index {
                var hit = 0.0, used = 0.0
                for (i, word) in query.enumerated() {
                    let m = phrase.map { match(word, $0) }.max() ?? 0
                    matches[i] = max(matches[i], m)
                    hit += m * weights[i]
                    if m > 0 { used += 1 }
                }
                // All of what was typed in one way of asking beats the same words spread over many.
                together = max(together, used)
                best = max(best, hit / whole + 0.35 * min(used / Double(max(phrase.count, 1)), 1) * (hit / whole))
            }
            let covered = zip(matches, weights).map(*).reduce(0, +) / whole
            // In a long sentence, two words that belong together are enough.
            guard covered >= 0.45 || (together >= 2 && covered >= 0.25) else { continue }
            scored.append((finding, covered + best))
        }
        guard let top = scored.map(\.score).max() else { return [] }
        // The list's own order decides between equals.
        return scored.enumerated().filter { $0.element.score >= top * 0.62 }
            .sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }
            .prefix(most).map(\.element.finding)
    }

    private static let little: Set<String> = ["a", "an", "the", "my", "i", "it", "is", "to", "in", "on", "of", "do", "does", "how", "with", "for", "and", "or", "when", "while", "what",
                                              "which", "me", "that", "this", "can", "be", "am", "are", "have", "too", "by", "at", "want", "make", "get", "glyo", "mouse", "not", "so", "if", "again", "only", "s", "from", "you", "there", "its", "feels"]

    private static func words(_ text: String) -> [String] {
        text.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "en")).replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// "scrolling", "scrolls" and "scrolled" are "scroll".
    private static func stem(_ word: String) -> String {
        for end in ["ing", "ed", "es", "s", "er"] where word.hasSuffix(end) && word.count - end.count >= 3 {
            var out = String(word.dropLast(end.count))
            if end != "s", let last = out.last, out.dropLast().last == last, !"lsz".contains(last) { out.removeLast() }
            return out
        }
        return word.hasSuffix("e") && word.count > 4 ? String(word.dropLast()) : word
    }

    private static func match(_ typed: String, _ word: String) -> Double {
        if typed == word { return 1 }
        let a = stem(typed), b = stem(word)
        if a == b { return 0.95 }
        // Still typing.
        if typed.count >= 3, word.hasPrefix(typed) { return 0.8 }
        let shorter = min(a.count, b.count)
        if shorter >= 5, distance(a, b) <= (shorter >= 8 ? 2 : 1) { return 0.7 }
        return 0
    }

    /// How many letters are wrong, missing, too many or swapped.
    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard abs(a.count - b.count) <= 2 else { return 9 }
        var before = [Int](), last = Array(0...b.count)
        for i in 1...a.count {
            var row = [i] + [Int](repeating: 0, count: b.count)
            for j in 1...b.count {
                row[j] = min(last[j] + 1, row[j - 1] + 1, last[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { row[j] = min(row[j], before[j - 2] + 1) }
            }
            (before, last) = (last, row)
        }
        return last[b.count]
    }

    /// A word that only a few things are asked by says more than one that's everywhere.
    private static func weight(_ word: String) -> Double {
        let many = Index.all.count { $0.contains { $0.contains { match(word, $0) > 0 } } }
        // One that nothing is asked by is a name or a mood: it doesn't spoil the rest.
        return many == 0 ? 1.4 : max(log(Double(Index.all.count) / Double(many)), 0.35)
    }

    /// Every way of asking, as words.
    private enum Index {
        static let all: [[[String]]] = everything.map { f in ([f.title] + f.asks).map { phrase in
            let all = words(phrase), telling = all.filter { !little.contains($0) }
            return telling.isEmpty ? all : telling
        } }
    }
}

// MARK: Everything there is

extension Finding {
    static let everything: [Finding] = wheel + buttons + ring + thumbAndPointer + places + mouse + glyo

    private static let wheel: [Finding] = [
        .init([1], "The feel of scrolling", .part(.wheel), "Precise, Natural, Fast or No glide.",
              asks: ["preset", "precise scrolling", "natural scrolling feel", "fast", "no glide", "scrolling feels odd", "scroll feel"]),
        .init([2], "How fast the page moves", .part(.wheel), .speed, asks: ["scroll speed", "scrolling too slow", "scrolling too fast", "scroll faster", "scroll slower", "scrolling too sensitive"]),
        .init([3], "How far the page glides", .part(.wheel), .glide, asks: ["slides too far", "glide length", "page keeps going", "page does not stop", "overshoots", "momentum", "inertia", "glides too far", "glides too short"]),
        .init([6], "How fast spins behave", .wheelMore, .word(.fastSpin), asks: ["acceleration scrolling spin fast", "slides too far on a fast spin", "fast scrolling jumps too much", "scroll acceleration", "scrolls too far when fast"]),
        .init([4, 7], "How the page stops", .wheelMore, .word(.flickEnd), asks: ["slides too far after a flick", "glide after scrolling", "stop gliding", "turn glide off", "slow-down", "slow down like a trackpad", "stop like a trackpad", "drifts", "classic"]),
        .init([5], "Back to plain scrolling", .part(.wheel), "Takes your own speed and glide away again. It’s there once something differs.",
              asks: ["reset scrolling", "reset to preset", "scrolling back to normal", "default scrolling", "undo my scroll settings"]),
        .init([8], "Smooth or in jumps", .wheelMore, .word(.smoothness), asks: ["smooth scrolling", "scrolling is jumpy", "choppy scrolling", "scrolling jumps", "line by line", "turn smooth scrolling off"]),
        .init([9], "Which way the page moves", .wheelMore, .word(.direction), asks: ["wrong direction", "reverse scrolling", "invert wheel", "upside down", "wrong way", "opposite way", "reverse vertical", "natural direction"]),
        .init([10, 11], "How the wheel clicks and spins", .wheelMore, .word(.turning), need: .freeSpin,
              asks: ["wheel spins free", "free spin", "wheel mode", "ratchet", "smartshift", "smart shift", "wheel clicks", "always clicks", "how hard to flick for free spin", "wheel runs away", "loose wheel", "stop the wheel spinning"]),
        .init([12], "How strong the clicks are", .wheelMore, need: .clickStrength, "Below the ways the wheel can turn.", asks: ["clicks feel too strong", "clicks feel weak", "click strength", "wheel force", "torque", "resistance"]),
        .init([13], "How finely Glyo reads the wheel", .wheelMore, .word(.finerSteps), need: .fineSteps, asks: ["finer wheel steps", "high resolution wheel", "small steps per click", "experimental", "smoother when slow"]),
        .init([14], "The wheel over a video", .wheelMore, .word(.videoWheel), asks: ["volume changes by itself", "volume over a video", "sound changes when scrolling", "wheel turns volume", "scroll changes volume", "youtube volume", "wheel over youtube"]),
        .init([15], "When a video slides under the pointer", .wheelMore, .word(.videoSlide), asks: ["finish scrolling the page first", "scrolling stops at a video", "scrolling stuck on a video", "page finishes first"]),
        .init([16], "A key for small steps", .wheelMore, .word(.smallKey), asks: ["key for smaller steps", "scroll slowly holding a key", "option key scrolling", "precision key", "modifier key", "slower while holding"]),
        .init([17], "A key for big steps", .wheelMore, .word(.bigKey), asks: ["key for bigger steps", "scroll faster holding a key", "control key scrolling", "turbo key", "modifier key", "faster while holding"]),
        .init([18], "A key for scrolling sideways", .wheelMore, .word(.sidewaysKey), asks: ["hold shift to scroll sideways", "shift key", "horizontal scrolling", "scroll left and right", "horizontal scroll", "modifier key"]),
        .init([19], "A long page to try on", .tryPage, "Something to scroll, right here.", asks: ["try scrolling", "test scrolling", "playground", "long list"]),
        .init([20], "A big canvas to try on", .tryCanvas, "Goes in every direction.", asks: ["canvas", "test panning", "try sideways", "map to try"]),
        .init([21], "Compare two ways to glide", .tryCompare, "Feel both without knowing which is which.", asks: ["compare glides", "a or b", "blind test", "which glide is better"]),
        .init([22], "Record your scrolling", .record, "Six seconds in a file, to compare later.", asks: ["record scrolling", "record reference", "recording"]),
    ]

    private static let buttons: [Finding] = [
        .init([23], "What a button does", .button, "Click the button on the mouse, or press it.", asks: ["change a button", "button job", "remap buttons", "customize button", "assign an action", "click action", "press", "side button", "back and forward button"]),
        .init([24], "Press a button twice", .button, "One of the ways on a button’s page.", asks: ["double click", "double press", "two clicks", "twice"]),
        .init([25], "Hold a button", .button, "One of the ways on a button’s page.", asks: ["hold action", "long press", "keep pressed", "press and hold"]),
        .init([26], "Press a button and move", .moves, "A job for up, down, left and right.", asks: ["drag with a button", "drag up down left right", "gesture", "swipe with the mouse", "switch desktops by moving", "spaces"]),
        .init([27], "Drag the page around", .moves, "Hold a button and the page follows the mouse.", asks: ["hold and move to pan", "pan by holding a button", "panning", "grab the page", "hand tool"]),
        .init([28], "Press a button and scroll", .scroll, "Zoom, volume, brightness, tabs, undo, sideways or video.",
              asks: ["hold and scroll", "zoom with a button and the wheel", "zoom", "brightness with the wheel", "volume with the wheel and a button", "switch tabs by scrolling", "layer"]),
        .init([29], "Two buttons together", .partner, "Press one while you hold the other.", asks: ["press two buttons together", "chord", "both buttons", "with another button", "combination"]),
        .init([30], "Make a button normal again", .button, "At the end of a button’s page, once it has a job.", asks: ["reset a button", "button back to normal", "remove the action", "normal button", "clear a button"]),
        .init([31], "Windows, tabs and editing", .jobs(.windows), "For a button: Mission Control, copy and paste, tabs and more.",
              asks: ["mission control on a button", "show desktop", "copy and paste", "undo button", "screenshot", "new tab", "close tab", "app expose", "launchpad", "spotlight", "lock screen", "full screen", "emoji", "mac action"]),
        .init([32], "Music, sound and screen", .jobs(.sound), "For a button: play, next, volume and brightness.", asks: ["play and pause music", "next song", "mute", "volume up button", "brightness button", "media keys"]),
        .init([33], "Mouse clicks, and the mouse’s own switches", .jobs(.mouse), "For a button: middle click, clicks or free spin, next sensor speed.",
              asks: ["middle click", "right click button", "button to switch dpi", "next sensor speed", "switch free spin with a button", "click lock", "mouse click action"]),
        .init([34], "A keyboard shortcut on a button", .jobs(.keys), "For a button: press the keys once and it’s set.", asks: ["keyboard shortcut", "key combination", "hotkey", "press keys", "send keystroke", "macro"]),
        .init([35], "A command from an app’s menu", .jobs(.menu), "For a button: pick it from the app’s own menus.", asks: ["menu command", "menu item", "app command"]),
        .init([36], "Open an app with a button", .jobs(nil), "The first line in a button’s list.", asks: ["open app", "launch app", "start an app", "button opens app"]),
        .init([37], "Open a website with a button", .jobs(.more), "For a button: paste the address.", asks: ["open a web address", "website", "url", "link button", "open page in browser"]),
        .init([38], "Run an Apple Shortcut", .jobs(.more), "For a button: pick one of your shortcuts.", asks: ["apple shortcut", "shortcuts app", "automation", "siri shortcut"]),
        .init([39], "Run an AppleScript", .jobs(.more), "For a button.", asks: ["applescript", "apple script", "script"]),
        .init([40], "Run a shell command", .jobs(.more), "For a button.", asks: ["shell command", "terminal command", "bash", "shell script", "run code"]),
    ]

    private static let ring: [Finding] = [
        .init([41, 42], "How the ring opens", .ring, "Press or hold, and with which button.", asks: ["which button opens the ring", "ring button", "open the ring", "ring hold or press", "ring does not open", "action ring", "turn the ring off", "radial menu", "pie menu"]),
        .init([43, 44], "How big the ring is", .ring, "4 to 8 bubbles, and small, medium or large.", asks: ["ring size", "ring too small", "ring too big", "number of bubbles", "how many bubbles", "more bubbles", "larger ring"]),
        .init([45], "What the ring starts with on a link", .ring, "Copy and search, or your own bubbles.", asks: ["ring on a link", "ring on marked text", "selected text", "under the pointer first", "copy and search"]),
        .init([46, 49], "What a bubble does", .ring, "Click the bubble. Nothing leaves it empty.", asks: ["change a bubble", "bubble action", "empty bubble", "remove a bubble", "ring action", "edit the ring"]),
        .init([47], "A bubble that holds more bubbles", .ring, "Click a bubble, then Holds more bubbles.", asks: ["folder in the ring", "group in the ring", "bubble group", "more group", "submenu"]),
        .init([48], "A bubble that fills itself", .ring, "Click a bubble: open windows, your last copies, what’s playing.", asks: ["show open windows in the ring", "clipboard history", "last copies", "open apps in the ring", "now playing in the ring", "smart group"]),
        .init([50], "Move bubbles around", .ring, "Drag one onto another and they swap.", asks: ["swap bubbles", "order of the ring", "rearrange bubbles", "sort bubbles"]),
        .init([51, 52], "Apps on the ring", .ring, "Add an App is under the ring. To take one off, click it and pick Nothing.", asks: ["add an app to the ring", "remove an app from the ring", "app in the ring", "ring apps"]),
        .init([53], "Try the ring", .ring, "Try It opens it for real, without a button.", asks: ["test the ring", "try it", "see the ring"]),
        .init([54], "Reset the ring", .ring, "Back to the bubbles it came with.", asks: ["ring default", "ring back to normal", "original ring"]),
        .init([55], "How the ring works", .ring, "How It Works is under the ring.", asks: ["ring help", "ring tips", "how to use the ring", "explain the ring"]),
        .init([56], "A ring for one app", .ring, "Pick the app at the bottom first. It can have its own ring.", asks: ["different ring for an app", "own ring", "ring per app", "ring only in figma", "different ring for figma"]),
    ]

    private static let thumbAndPointer: [Finding] = [
        .init([57], "What the thumb wheel does", .turnThumb, need: .thumbWheel, "Sideways, zoom, volume, brightness, tabs, undo or video.",
              asks: ["thumb wheel", "turning the thumb wheel", "zoom with the thumb wheel", "volume with the thumb wheel", "side wheel", "horizontal wheel", "horizontal scroll", "scroll sideways"]),
        .init([58], "Rest your thumb on the thumb wheel", .restThumb, need: .thumbWheel, "Then the big wheel gets another job.", asks: ["thumb resting on it", "touch the thumb wheel", "rest thumb main wheel"]),
        .init([59], "Which way the thumb wheel goes", .part(.thumbWheel), .word(.thumbDirection), need: .thumbWheel, asks: ["thumb wheel wrong way", "reverse thumb wheel", "reverse horizontal", "sideways wrong direction", "invert thumb wheel"]),
        .init([60], "The thumb wheel in a video", .part(.thumbWheel), .word(.thumbVideo), need: .thumbWheel, asks: ["skip in videos", "seek in a video", "forward and back in youtube", "netflix", "rewind", "fast forward video"]),
        .init([61], "Allow a browser", .part(.thumbWheel), need: .thumbWheel, "So Glyo can see which page is a video. It’s there while one is missing.",
              asks: ["allow safari", "allow the browser", "allow chrome", "browser permission", "automation permission"]),
        .init([62], "How the pointer moves", .part(.pointer), "Mac’s own, Steady or Exact.",
              asks: ["pointer shakes", "mouse acceleration", "pointer acceleration", "cursor jumps", "pointer feels wrong", "pointer jitters", "steady", "exact", "aiming", "cursor shaking"]),
        .init([63], "Pointer speed", .part(.pointer), "With Steady, it has its own slider.", asks: ["pointer too slow", "pointer too fast", "cursor too slow", "cursor speed", "tracking speed", "mouse speed"]),
        .init([64], "Sensor speed", .part(.pointer), need: .sensor, "In DPI, kept inside the mouse.", asks: ["dpi", "sensor", "sensitivity", "resolution of the sensor"]),
        .init([65], "How often the mouse tells the Mac where it is", .part(.pointer), .word(.reports), need: .reports, asks: ["report rate", "polling rate", "hz", "1000 times a second", "lag", "laggy", "latency"]),
        .init([94], "How the pointer looks", .looks, "Another arrow, in three sizes, for every mouse and every app.",
              asks: ["bigger pointer", "pointer size", "bigger cursor", "cursor size", "large pointer", "pointer colour", "pointer color", "orange pointer", "another arrow", "change the cursor", "pointer theme", "arrow",
                     "ink", "paper", "fold", "pebble", "glass", "signal", "normal cursor", "normal pointer", "old cursor", "mac cursor", "my arrow back"]),
        .init([95], "Finding the pointer", .looks, "Spotlight, Lines or Glow, around the pointer.",
              asks: ["can’t find my pointer", "where is my pointer", "lost cursor", "lose the pointer", "find the mouse", "spotlight", "crosshair", "lines through the pointer", "glow", "highlight the pointer",
                     "lines", "screen went dark", "screen is dark", "dark", "dim the screen"]),
        .init([96], "Showing what your hand does", .looks, "Thread, Clicks or Scroll, around the pointer.",
              asks: ["show my clicks", "presenting", "recording a demo", "pointer trail", "trail behind the cursor", "click effect", "show scrolling on screen",
                     "thread", "clicks", "ring around clicks", "scroll effect", "scroll around the pointer"]),
    ]

    private static let places: [Finding] = [
        .init([66, 67], "Different in one app", .addPlace, "Add the app at the bottom, pick it, then change things.",
              asks: ["add an app", "only in one app", "per app settings", "app profile", "settings for an app", "change settings only in figma", "profiles", "works in"]),
        .init([68], "Different on one display", .addPlace, "Add the display at the bottom, pick it, then change things.", asks: ["second display", "per display", "external monitor", "other screen", "display profile"]),
        .init([69], "Only for one mouse", .whichMice, "With two mice, pick one at the bottom.", asks: ["settings for one mouse", "only one mouse", "two mice", "both mice", "mouse profile", "different per mouse"]),
        .init([70], "Glyo off in one app", .place, "Pick the app at the bottom, then Turn Glyo Off Here.", asks: ["turn glyo off in a game", "disable in an app", "off in an app", "game", "ignore an app", "exclude an app", "virtual machine"]),
        .init([71], "What’s different in an app", .place, "Pick it at the bottom: its icon is on each part that differs.", asks: ["what is different", "number of changes", "changes in figma", "differences"]),
        .init([72], "Same as every app again", .place, "Pick the app, click the part, and it’s at the top of the page.", asks: ["back to global", "put back for an app", "use the same everywhere", "remove one change"]),
        .init([73], "Forget an app’s changes", .placeMenu, "Pick the app, then the three dots beside it.", asks: ["delete a profile", "remove an app profile", "delete app settings", "forget changes"]),
        .init([74], "Save one app’s changes to a file", .placeMenu, "Pick the app, then the three dots beside it.", asks: ["export one profile", "share a profile", "export app settings"]),
        .init([75], "Save every app’s changes to a file", .glyo, "Behind the gear.", asks: ["export all profiles", "back up settings", "backup", "export settings", "save settings"]),
        .init([76], "Load changes from a file", .glyo, "Behind the gear. It asks before anything is added.", asks: ["import profiles", "import settings", "open a profile file", "restore a backup", "load settings"]),
    ]

    private static let mouse: [Finding] = [
        .init([77], "The mouse’s name", .mouse, "Click its name at the top. Empty the field for its original name.", asks: ["rename mouse", "change name", "nickname", "original name", "maker", "brand"]),
        .init([78], "Battery and connection", .mouse, "Beside its name at the top.", asks: ["battery", "battery low", "charge", "bluetooth", "receiver", "connected"]),
        .init([79], "Set up its buttons", .setUp, "Press each one once, and Glyo knows it.", asks: ["set up buttons again", "button does nothing", "run setup again", "unknown mouse", "button does not work", "learn buttons", "new mouse"]),
        .init([80], "Put the mouse back to how it was", .putBack, "Its wheel and sensor, before Glyo.", asks: ["restore device defaults", "factory settings", "reset mouse", "original settings"]),
        .init([81], "Turn Glyo back on for a mouse", .mouse, "Click the mouse at the top. While it’s off, the button is right there.", asks: ["turn mouse back on", "glyo is off for this mouse", "enable mouse", "turn off for one mouse"]),
        .init([82, 83], "Check this mouse", .check, "See what it sends, and what Glyo does with it.",
              asks: ["test mouse", "try the buttons", "live activity", "what is glyo doing", "whats happening", "taken over by glyo", "diagnose", "not working"]),
        .init([84], "The mouse’s numbers", .numbers, "For a problem report.", asks: ["product id", "vendor id", "details", "model number", "hid++", "id numbers", "features"]),
        .init([85], "Trackpads and Apple mice", .mouse, "They already scroll well, so Glyo leaves them alone.", asks: ["trackpad", "magic mouse", "apple devices", "left alone", "untouched"]),
    ]

    private static let glyo: [Finding] = [
        .init([86], "Open Glyo at login", .glyo, "Behind the gear.", asks: ["start automatically", "launch at startup", "login item", "open at login", "start with the mac"]),
        .init([87, 88], "Updates", .glyo, "Behind the gear: by itself, or Check Now.", asks: ["check for updates automatically", "update glyo", "new version", "latest version", "check now"]),
        .init([89], "Pause right away, anywhere", .glyo, "⌃⌥⌘G. It works even if a setting goes wrong.", asks: ["emergency off", "panic shortcut", "stop glyo", "pause glyo", "pause shortcut", "turn glyo off", "quit glyo", "safe mode"]),
        .init([90], "Request a feature", .feature, "Opens a page you can fill in. Nothing is sent by itself.", asks: ["idea", "suggestion", "wish", "feedback"]),
        .init([91], "Report a problem", .problem, "Opens a page you can fill in. Nothing is sent by itself.", asks: ["bug", "something is broken", "help", "support", "contact", "feedback", "crash"]),
        .init([92], "Version and licenses", .licenses, "What you have, and what Glyo is made with.", asks: ["which version", "license", "open source", "third-party notices", "about glyo"]),
        .init([97], "Mice that aren’t connected", .awayMice, "What’s saved for them, and forgetting it.",
              asks: ["forget a mouse", "remove a mouse", "delete a mouse", "old mouse", "mouse i don’t use any more", "disconnected mouse", "mouse is gone"]),
        .init([93], "The two permissions", .permissions, "Accessibility and Input Monitoring.", asks: ["permission", "accessibility permission", "input monitoring", "allow glyo", "privacy", "glyo does nothing"]),
    ]
}
