import Foundation
import Testing
@testable import GlyoModel

@Suite("How the pointer looks")
struct PointerLookTests {
    @Test("Everything is off until somebody picks something")
    func off() {
        let look = GlyoSettings().pointerLook
        #expect(look.isPlain)
        #expect(look.arrow == nil && look.effects.isEmpty && look.size == .usual && look.spotlight == .medium)
    }

    @Test("A settings file from before the looks loads unchanged, with all of it off")
    func oldFile() throws {
        var file = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(GlyoSettings())) as? [String: Any])
        #expect(file.removeValue(forKey: "pointerLook") != nil)
        let (settings, complete) = GlyoSettings.load(try JSONSerialization.data(withJSONObject: file))
        #expect(complete)
        #expect(settings == GlyoSettings())
    }

    @Test("A look comes back as it was saved")
    func roundTrip() throws {
        var s = GlyoSettings()
        s.pointerLook = PointerLook(arrow: .fold, size: .large, effects: [.thread, .clicks, .spotlight], spotlight: .wide)
        #expect(try JSONDecoder().decode(GlyoSettings.self, from: JSONEncoder().encode(s)) == s)
    }

    @Test("An arrow only a newer Glyo knows: the Mac's own, and the old file is kept")
    func unknown() throws {
        var file = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(GlyoSettings())) as? [String: Any])
        file["pointerLook"] = ["arrow": "comet"]
        let (settings, complete) = GlyoSettings.load(try JSONSerialization.data(withJSONObject: file))
        #expect(!complete)
        #expect(settings.pointerLook.isPlain)
    }

    @Test("Effects go together, but the two that fill the screen take turns")
    func together() throws {
        var look = PointerLook()
        for e in PointerEffect.allCases where e != .spotlight { look = look.toggling(e) }
        #expect(look.effects == [.thread, .clicks, .scroll, .glow, .lines])
        look = look.toggling(.spotlight)
        #expect(look.effects == [.thread, .clicks, .scroll, .glow, .spotlight])
        look = look.toggling(.lines)
        #expect(!look.effects.contains(.spotlight) && look.effects.contains(.lines))
        #expect(!look.toggling(.lines).effects.contains(.lines))
        let both = try JSONDecoder().decode(PointerLook.self, from: Data(#"{"effects":["lines","spotlight"]}"#.utf8))
        #expect(both.effects == [.spotlight])
    }

    @Test("Glow is part of Glyo's arrows, and drawn around the Mac's own")
    func glow() {
        #expect(PointerLook(arrow: .ink, effects: [.glow, .thread]).drawn == [.thread])
        #expect(PointerLook(arrow: .ink, effects: [.glow]).glowsInPicture)
        #expect(PointerLook(effects: [.glow]).drawn == [.glow])
        #expect(!PointerLook(effects: [.glow]).glowsInPicture)
    }
}
