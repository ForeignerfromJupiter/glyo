import DeviceDatabase
import Foundation
import Testing
@testable import DeviceKit

@Suite("Setup and learn mode")
struct SetupFlowTests {
    let templates = try! DeviceDatabase.bundledTemplates()
    func template(_ id: String) -> DeviceEntry { templates.first { $0.id == id }! }

    @Test func templatesComeInOrderAndAreValid() throws {
        #expect(templates.map(\.id) == DeviceDatabase.templateOrder)
        for url in DeviceDatabase.templateFiles() {
            let problems = DeviceValidation.problems(inJSON: try Data(contentsOf: url), fileName: url.lastPathComponent)
            #expect(problems.isEmpty, "\(problems)")
        }
        #expect(templates.allSatisfy { $0.match == nil })
    }

    @Test func confirmsEachPromptInOrder() {
        var flow = SetupFlow(template: template("everyday"))
        #expect(flow.prompts.map(\.id) == ["wheel", "back", "forward"])
        #expect(flow.current?.id == "wheel")
        #expect(flow.receive(.wheelVertical) == .confirmed(controlID: "wheel"))
        #expect(flow.receive(.button(3)) == .confirmed(controlID: "back"))
        #expect(flow.receive(.button(4)) == .confirmed(controlID: "forward"))
        #expect(flow.isComplete)
    }

    @Test func leftRightAndMiddleArePreChecked() {
        var flow = SetupFlow(template: template("everyday"))
        #expect(flow.receive(.button(0)) == .ignored)
        #expect(flow.receive(.button(2)) == .ignored)
        #expect(flow.current?.id == "wheel")
    }

    @Test func aPressBeforeItsPromptIsStillCaught() {
        var flow = SetupFlow(template: template("everyday"))
        // The wheel is asked first, but the user presses back: it goes to the first button prompt.
        #expect(flow.receive(.button(3)) == .confirmed(controlID: "back"))
        #expect(flow.current?.id == "wheel")
        #expect(flow.receive(.wheelVertical) == .confirmed(controlID: "wheel"))
        #expect(flow.current?.id == "forward")
    }

    @Test func theSameInputTwiceIsADuplicate() {
        var flow = SetupFlow(template: template("everyday"))
        _ = flow.receive(.wheelVertical)
        _ = flow.receive(.button(3))
        #expect(flow.receive(.button(3)) == .duplicate(controlID: "back"))
        #expect(flow.current?.id == "forward")
    }

    @Test func skippedButtonsBecomeHardwareOnly() throws {
        var flow = SetupFlow(template: template("gaming"))
        _ = flow.receive(.wheelVertical)
        _ = flow.receive(.button(3))
        _ = flow.receive(.button(4))
        #expect(flow.current?.id == "dpi")
        flow.skipCurrent()
        #expect(flow.isComplete)
        let entry = flow.makeEntry(name: "Swift", brand: "Acme", transport: .usb, vendorID: 0x1234, productID: 0xABCD)
        #expect(entry.controls?.first { $0.id == "dpi" }?.hardwareOnly == true)
        #expect(entry.controls?.first { $0.id == "back" }?.cgButton == 3)
    }

    @Test func extraButtonsSuggestABiggerTemplateAndKeepAnswers() throws {
        var flow = SetupFlow(template: template("everyday"))
        _ = flow.receive(.wheelVertical)
        _ = flow.receive(.button(3))
        _ = flow.receive(.button(4))
        #expect(flow.receive(.button(5)) == .extra(.button(5)))
        #expect(flow.receive(.button(6)) == .extra(.button(6)))
        let better = try #require(flow.betterTemplate(from: templates))
        #expect(better.id == "ambidextrous")
        flow.switchTemplate(to: better)
        #expect(flow.template.id == "ambidextrous")
        #expect(flow.outcome("back") == .confirmed("back", .button(3)))
        // The extras filled the new template's remaining button prompts.
        #expect(flow.isComplete)
        #expect(flow.extras.isEmpty)
    }

    @Test func keystrokeButtonsGetVirtualNumbersAndAValidFile() throws {
        var flow = SetupFlow(template: template("everyday"))
        _ = flow.receive(.wheelVertical)
        _ = flow.receive(.key(usage: 0x68, keyCode: 0x69))   // F13
        _ = flow.receive(.media(usage: 0xE9))                  // volume up: can't be remapped
        let entry = flow.makeEntry(name: "Swift Mouse", brand: "Acme", transport: .usb, vendorID: 0x1234, productID: 0xABCD)
        let back = try #require(entry.controls?.first { $0.id == "back" })
        #expect(back.keyCode == 0x69 && back.cgButton == 27)
        #expect(entry.controls?.first { $0.id == "forward" }?.hardwareOnly == true)
        #expect(entry.id == "user-acme-swift-mouse-1234-abcd")
        #expect(entry.match?.first?.productId == "0xabcd")
        let problems = DeviceValidation.problems(inJSON: try DeviceDatabase.encode(entry), fileName: "learned.json")
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func freeLearnAddsEveryNewPress() {
        var flow = SetupFlow(template: DeviceEntry(id: "free", name: "Free", brand: "Template", controls: [], source: "x"), freeLearn: true)
        #expect(flow.receive(.button(3)) == .confirmed(controlID: "button1"))
        #expect(flow.receive(.button(3)) == .duplicate(controlID: "button1"))
        #expect(flow.receive(.key(usage: 0x3A, keyCode: 0x7A)) == .confirmed(controlID: "button2"))
        #expect(flow.receive(.wheelVertical) == .ignored)
        let entry = flow.makeEntry(name: "X", brand: "Y", transport: .bluetooth, vendorID: 1, productID: 2)
        #expect(entry.template == nil)
        #expect(entry.controls?.contains { $0.kind == .wheel } == true)
    }

    @Test func vendorReportsNeverCountAsExtraButtons() {
        var flow = SetupFlow(template: template("basic"))
        _ = flow.receive(.wheelVertical)
        #expect(flow.isComplete)
        #expect(flow.receive(.vendor(page: 0xFF01, usage: 1)) == .ignored)
        #expect(flow.extras.isEmpty)
    }

    @Test func learnModeReadsRawHIDValues() {
        #expect(LearnMonitor.interpret(page: 0x09, usage: 4, value: 1) == .button(3))
        #expect(LearnMonitor.interpret(page: 0x09, usage: 4, value: 0) == nil)   // release
        #expect(LearnMonitor.interpret(page: 0x07, usage: 0x68, value: 1) == .key(usage: 0x68, keyCode: 0x69))
        #expect(LearnMonitor.interpret(page: 0x07, usage: 0xE0, value: 1) == nil)  // modifier
        #expect(LearnMonitor.interpret(page: 0x01, usage: 0x38, value: -1) == .wheelVertical)
        #expect(LearnMonitor.interpret(page: 0x01, usage: 0x30, value: 5) == nil)  // movement
        #expect(LearnMonitor.interpret(page: 0x0C, usage: 0x238, value: 1) == .wheelHorizontal)
        #expect(LearnMonitor.interpret(page: 0x0C, usage: 0xCD, value: 1) == .media(usage: 0xCD))
        #expect(LearnMonitor.interpret(page: 0xFF00, usage: 1, value: 1) == nil)   // Logitech HID++ channel
        #expect(KeyNames.name(keyCode: 0x69) == "F13")
    }

    @Test func templateGuessFromButtonCount() {
        #expect(TemplateGuess.guess(buttonCount: 3, keyboardInterface: false) == "basic")
        #expect(TemplateGuess.guess(buttonCount: 5, keyboardInterface: false) == "everyday")
        #expect(TemplateGuess.guess(buttonCount: 7, keyboardInterface: false) == "ambidextrous")
        #expect(TemplateGuess.guess(buttonCount: 12, keyboardInterface: true) == "mmo")
    }

    @Test func userFilesWinOverBundledOnesAndBadFilesAreSkipped() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-user-\(UUID().uuidString)")
        var flow = SetupFlow(template: template("basic"))
        _ = flow.receive(.wheelVertical)
        // Same Bluetooth product as the bundled MX Master 3S file.
        let entry = flow.makeEntry(name: "My MX", brand: "Logitech", transport: .bluetooth, vendorID: 0x046D, productID: 0xB034)
        _ = try DeviceDatabase.saveUserFile(entry, to: dir)
        try Data("{ not json".utf8).write(to: dir.appendingPathComponent("broken.json"))
        let db = try DeviceDatabase.bundled(userDirectory: dir)
        #expect(db.userEntryIDs == [entry.id])
        let match = DeviceMatcher.match(DeviceQuery(transport: .bluetooth, vendorID: 0x046D, productID: 0xB034, hidppName: nil), in: db.entries)
        #expect(match?.entry.id == entry.id)
    }
}
