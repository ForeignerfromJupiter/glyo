import Testing
@testable import DeviceKit

@Test func moduleIsLinked() {
    #expect(DeviceKitModule.name == "DeviceKit")
}
