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
        // A Bluetooth number can be from either list. 046d is another company in Bluetooth's, but Glyo knows Logitech's mice.
        #expect(name("Bluetooth Low Energy-046d-ffff-0a1b2c3d") == "Logitech mouse")
        // 045e is Microsoft for USB and someone else for Bluetooth, and nothing says which. 1532 is only in the USB list.
        #expect(name("Bluetooth Low Energy-045e-ffff-0a1b2c3d") == "Bluetooth mouse")
        #expect(name("USB-045e-ffff-02100000") == "Microsoft mouse")
        #expect(name("Bluetooth Low Energy-1532-ffff-0a1b2c3d") ?.hasPrefix("Razer") == true)
        #expect(name("demo") == nil)
    }
}
