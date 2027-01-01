import DeviceDatabase
import Testing
@testable import DeviceKit

@Suite struct NameFromIDTests {
    @Test func aMouseThatIsntThere() throws {
        let database = try DeviceDatabase.bundled()
        func name(_ id: String) -> String? { PointingDevice.name(fromID: id, database: database) }
        #expect(name("Bluetooth Low Energy-046d-b034-0a1b2c3d")?.contains("MX Master 3S") == true)
        // Behind a receiver the numbers are the receiver's.
        #expect(name("USB-046d-c53f-02100000-slot1") == "Logitech mouse")
        #expect(name("USB-fffe-0001-02100000") == nil)
        #expect(name("demo") == nil)
    }
}
