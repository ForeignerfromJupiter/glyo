import Foundation
import GlideModel
import Testing

/// The action ring's saved form (M6, revised Nov 12, 2026 with plain, everyday actions).
@Suite struct ActionRingConfigTests {
    @Test func untouchedEarlierDefaultsMoveToTheNewDefault() throws {
        for earlier in ActionRingConfig.earlierDefaults {
            var settings = GlideSettings()
            settings.ring = earlier
            settings.ring.size = .large
            let data = try JSONEncoder().encode(settings)
            let decoded = try JSONDecoder().decode(GlideSettings.self, from: data)
            #expect(decoded.ring.slots == ActionRingConfig.default.slots)
            #expect(decoded.ring.size == .large)  // the person's other choices stay
        }
    }

    @Test func anEditedRingIsKept() throws {
        var settings = GlideSettings()
        var ring = ActionRingConfig.earlierDefaults[0]
        ring.slots[0] = .action(.system(.lockScreen))
        settings.ring = ring
        let decoded = try JSONDecoder().decode(GlideSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.ring == ring)
    }

    @Test func defaultRingLeavesOnlyItsAppSlotsEmptyAndUsesNamedActions() {
        let ring = ActionRingConfig.default
        #expect(ring.slots.count == 8)
        for (i, slot) in ring.slots.enumerated() {
            #expect((slot == nil) == ActionRingConfig.appSlots.contains(i))
        }
        // Copy, Paste and Undo left the starting ring: they have nothing visible to act on.
        #expect(!ring.allActions.contains(.system(.copy)))
        #expect(!ring.allActions.contains(.system(.undo)))
        // No raw keyboard shortcuts: every bubble has a plain name.
        #expect(!ring.allActions.contains { if case .keyboardShortcut = $0 { true } else { false } })
    }

    @Test func seedingFillsTheAppSlotsOfTheStartingRingOnly() {
        let seeded = ActionRingConfig.default.seedingApps(["/Applications/Brave Browser.app", "/Applications/Slack.app"])
        #expect(seeded.slots[0] == .action(.openApp(path: "/Applications/Brave Browser.app")))
        #expect(seeded.slots[1] == .action(.openApp(path: "/Applications/Slack.app")))
        #expect(seeded.slots[7] == nil)  // fewer apps than slots: the rest stay empty
        // Once filled (or edited), seeding never touches it again.
        #expect(seeded.seedingApps(["/Applications/Figma.app"]) == seeded)
        var edited = ActionRingConfig.default
        edited.size = .large
        #expect(edited.seedingApps(["/Applications/Figma.app"]).slots[0] != nil)  // size isn't part of "edited"
        edited.slots[2] = nil
        #expect(edited.seedingApps(["/Applications/Figma.app"]) == edited)
    }

    @Test func addingAppsFillsGapsThenGrowsThenUsesAGroup() {
        let brave = "/Applications/Brave Browser.app", figma = "/Applications/Figma.app", iina = "/Applications/IINA.app"
        // A gap first.
        var ring = ActionRingConfig(slots: [.action(.system(.newTab)), nil, .action(.system(.closeTab)), nil])
        var result = ring.addingApp(brave)
        #expect(result.placement == .bubble(1))
        #expect(result.ring.addingApp(brave).placement == .alreadyThere)
        // A full ring under 8 grows.
        ring = ActionRingConfig(slots: Array(repeating: RingSlot.action(.system(.newTab)), count: 5))
        result = ring.addingApp(figma)
        #expect(result.placement == .bubble(5) && result.ring.slots.count == 6)
        // A full 8: into a group with room, "Apps" before "More". Nothing else moves.
        var slots = Array(repeating: Optional(RingSlot.action(.system(.newTab))), count: 6)
        slots.append(.group(RingGroup(name: "More", slots: [.system(.emoji), nil, nil, nil])))
        slots.append(.group(RingGroup(name: "Apps", slots: [.openApp(path: brave), .openApp(path: figma), .system(.lastApp), .system(.emoji)])))
        ring = ActionRingConfig(slots: slots)
        result = ring.addingApp(iina)
        #expect(result.placement == .group(slot: 7, name: "Apps"))
        #expect(result.ring.appPaths == [brave, figma, iina])
        #expect(Array(result.ring.slots.prefix(7)) == Array(ring.slots.prefix(7)))
        // Removing closes the gap inside the group.
        #expect(result.ring.removingApp(figma).appPaths == [brave, iina])
        // Nowhere to go.
        let full = ActionRingConfig(slots: Array(repeating: RingSlot.action(.system(.newTab)), count: 8))
        #expect(full.addingApp(iina).placement == .full)
    }

    @Test func everySystemActionHasANameDetailAndGroup() {
        for action in SystemAction.allCases {
            #expect(!action.title.isEmpty)
            #expect(!action.detail.isEmpty)
            #expect(SystemAction.Group.allCases.contains(action.group))
        }
    }
}
