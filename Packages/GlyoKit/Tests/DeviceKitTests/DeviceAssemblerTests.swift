import Testing
import DeviceDatabase
import HIDPP
@testable import DeviceKit

@Suite struct DeviceAssemblerTests {
    let database = try! DeviceDatabase.bundled()

    // Records shaped like what IOKit reports for Ashik's setup.
    let mxMasterBluetooth = HIDDeviceRecord(
        registryID: 10, vendorID: 0x046D, productID: 0xB034, product: "MX Master 3S", manufacturer: "Logitech",
        transport: "Bluetooth Low Energy", locationID: 0x1234, maxOutputReportSize: 20, vendorIDSource: 2
    )
    let lightspeedMouseInterface = HIDDeviceRecord(
        registryID: 20, vendorID: 0x046D, productID: 0xC539, product: "USB Receiver", manufacturer: "Logitech",
        transport: "USB", locationID: 0x0011_0000
    )
    let lightspeedHIDPPChannel = HIDDeviceRecord(
        registryID: 21, vendorID: 0x046D, productID: 0xC539, product: "USB Receiver", manufacturer: "Logitech",
        transport: "USB", locationID: 0x0011_0000, primaryUsagePage: 0xFF00, primaryUsage: 0x01, maxOutputReportSize: 20
    )
    let builtInTrackpad = HIDDeviceRecord(
        registryID: 30, vendorID: 0x05AC, productID: 0x0343, product: "Apple Internal Keyboard / Trackpad",
        transport: "SPI", builtIn: true
    )
    let cheapUSBMouse = HIDDeviceRecord(
        registryID: 40, vendorID: 0x093A, productID: 0x2510, product: "USB OPTICAL MOUSE", manufacturer: "PixArt", transport: "USB", locationID: 0x0012_0000
    )

    @Test func mxMasterOverBluetoothIsTier1() {
        let devices = DeviceAssembler.assemble(records: [mxMasterBluetooth], directHIDPP: [:], receivers: [:], database: database)
        let mx = devices[0]
        #expect(mx.name == "MX Master 3S")
        #expect(mx.brand == "Logitech")
        #expect(mx.connection == .bluetooth)
        #expect(mx.identification == .known(entryID: "logitech-mx-master-3s", reason: .productID))
        #expect(mx.entry?.controls?.count == 9)
    }

    @Test func receiverBecomesOneRowPerPointingSlot() {
        let key = DeviceAssembler.groupingKey(lightspeedMouseInterface)
        let info = ReceiverInfo(family: .lightspeed, status: .ready, slots: [
            ReceiverSlotInfo(slot: 1, wirelessPID: 0x4074, kind: .mouse, pairedName: "G304", online: true,
                             hidpp: HIDPPDetails(name: "G304", protocolVersion: "4.2", features: [0x0000, 0x0001, 0x0005, 0x1000, 0x2201, 0x8060])),
            ReceiverSlotInfo(slot: 2, wirelessPID: 0x4075, kind: .keyboard, pairedName: "G915", online: true),
        ])
        let devices = DeviceAssembler.assemble(
            records: [lightspeedMouseInterface, lightspeedHIDPPChannel], directHIDPP: [:], receivers: [key: info], database: database
        )
        #expect(devices.count == 1, "keyboards on the receiver aren't listed, and the HID++ channel isn't a device")
        let g304 = devices[0]
        #expect(g304.name == "G304 Lightspeed")
        #expect(g304.connection == .lightspeed)
        #expect(g304.receiverSlot == 1)
        #expect(g304.identification == .known(entryID: "logitech-g304", reason: .hidppName))
        #expect(g304.hidpp?.has(.reportRate) == true)
    }

    /// There may be more mice on it than the list has.
    @Test func aReceiverThatIsStillBeingRead() {
        let key = DeviceAssembler.groupingKey(lightspeedMouseInterface), mouse = ReceiverSlotInfo(slot: 1, wirelessPID: 0x4074, kind: .mouse, pairedName: "G304", online: true)
        func unread(_ info: ReceiverInfo?) -> [Bool] {
            DeviceAssembler.assemble(records: [lightspeedMouseInterface, lightspeedHIDPPChannel], directHIDPP: [:], receivers: info.map { [key: $0] } ?? [:], database: database)
                .map(\.isOnUnreadReceiver)
        }
        #expect(unread(nil) == [true])
        #expect(unread(ReceiverInfo(family: .lightspeed, status: .identifying, slots: [])) == [true])
        #expect(unread(ReceiverInfo(family: .lightspeed, status: .identifying, slots: [mouse])) == [true])
        #expect(unread(ReceiverInfo(family: .lightspeed, status: .unavailable("busy"), slots: [])) == [true])
        #expect(unread(ReceiverInfo(family: .lightspeed, status: .ready, slots: [mouse])) == [false])
        #expect(unread(ReceiverInfo(family: .lightspeed, status: .ready, slots: [])) == [false])
    }

    @Test func offlineSlotIsListedButMarkedOffline() {
        let key = DeviceAssembler.groupingKey(lightspeedMouseInterface)
        let info = ReceiverInfo(family: .lightspeed, status: .ready, slots: [
            ReceiverSlotInfo(slot: 1, wirelessPID: 0x4074, kind: .mouse, pairedName: nil, online: false),
        ])
        let devices = DeviceAssembler.assemble(records: [lightspeedMouseInterface], directHIDPP: [:], receivers: [key: info], database: database)
        #expect(devices[0].isOnline == false)
        #expect(devices[0].identification == .known(entryID: "logitech-g305", reason: .wirelessPID), "without a name, the shared PID points at the G305 file")
    }

    @Test func receiverStillBeingReadShowsIdentifying() {
        let devices = DeviceAssembler.assemble(records: [lightspeedMouseInterface], directHIDPP: [:], receivers: [:], database: database)
        #expect(devices.count == 1)
        #expect(devices[0].identification == .identifying)
        #expect(devices[0].connection == .lightspeed)
    }

    @Test func appleDevicesAreLeftUntouchedAndListedLast() {
        let devices = DeviceAssembler.assemble(records: [builtInTrackpad, mxMasterBluetooth], directHIDPP: [:], receivers: [:], database: database)
        #expect(devices.map(\.vendorID) == [0x046D, 0x05AC])
        #expect(devices[1].isUntouched)
        #expect(devices[1].connection == .builtIn)
    }

    @Test func magicMouseOverBluetoothIsUntouched() {
        let magic = HIDDeviceRecord(registryID: 50, vendorID: 0x004C, productID: 0x0269, product: "Magic Mouse", transport: "Bluetooth", vendorIDSource: 1, batteryPercent: 80)
        let device = DeviceAssembler.assemble(records: [magic], directHIDPP: [:], receivers: [:], database: database)[0]
        #expect(device.isUntouched)
        #expect(device.batteryPercent == 80)
    }

    @Test func unknownMouseNeedsSetupAndShowsChipMakerBrand() {
        let device = DeviceAssembler.assemble(records: [cheapUSBMouse], directHIDPP: [:], receivers: [:], database: database)[0]
        #expect(device.identification == .needsSetup)
        #expect(device.brand == "Pixart Imaging")
        #expect(device.name == "USB OPTICAL MOUSE")
        #expect(device.connection == .usb)
    }

    @Test func genericDongleIsRecognizedByName() {
        var dongle = cheapUSBMouse
        dongle.product = "2.4G Wireless Receiver"
        #expect(DeviceAssembler.assemble(records: [dongle], directHIDPP: [:], receivers: [:], database: database)[0].connection == .wirelessDongle)
    }

    @Test func duplicateInterfacesOfOneMouseAreMerged() {
        var second = mxMasterBluetooth
        second.registryID = 11
        let devices = DeviceAssembler.assemble(records: [mxMasterBluetooth, second], directHIDPP: [:], receivers: [:], database: database)
        #expect(devices.count == 1)
    }

    @Test func unlistedLogitechMouseIsIdentifiedOverHIDPP() {
        let unlisted = HIDDeviceRecord(registryID: 60, vendorID: 0x046D, productID: 0xB0FF, product: "Some Mouse", transport: "Bluetooth Low Energy", locationID: 9, maxOutputReportSize: 20)
        let key = DeviceAssembler.groupingKey(unlisted)
        let probing = DeviceAssembler.assemble(records: [unlisted], directHIDPP: [:], directProbing: [key], receivers: [:], database: database)[0]
        #expect(probing.identification == .identifying)
        let answered = DeviceAssembler.assemble(
            records: [unlisted], directHIDPP: [key: HIDPPDetails(name: "Logitech Future Mouse", protocolVersion: "4.5", features: [0x2201])],
            receivers: [:], database: database
        )[0]
        #expect(answered.identification == .hidppOnly)
        #expect(answered.name == "Future Mouse")
    }

    @Test func keyboardsWithAMouseSectionAreNotListed() {
        // EvoFox Ronin TKL-1, seen live on Nov 9, 2026: primary usage keyboard (1:6), with a mouse collection.
        let keyboard = HIDDeviceRecord(registryID: 70, vendorID: 0x3151, productID: 0x4002, product: "EvoFox Ronin TKL-1",
                                       transport: "Bluetooth Low Energy", primaryUsagePage: 0x01, primaryUsage: 0x06)
        let devices = DeviceAssembler.assemble(records: [keyboard, mxMasterBluetooth], directHIDPP: [:], receivers: [:], database: database)
        #expect(devices.map(\.name) == ["MX Master 3S"])
    }

    @Test func senderIDsFollowTheDeviceAndAreSharedOnAReceiver() {
        var mx = mxMasterBluetooth
        mx.senderIDs = [10, 11, 12]
        var receiverMouse = lightspeedMouseInterface
        receiverMouse.senderIDs = [20, 22]
        let key = DeviceAssembler.groupingKey(receiverMouse)
        let info = ReceiverInfo(family: .lightspeed, status: .ready, slots: [
            ReceiverSlotInfo(slot: 1, wirelessPID: 0x4074, kind: .mouse, online: true),
            ReceiverSlotInfo(slot: 2, wirelessPID: 0x4079, kind: .mouse, online: true),
        ])
        let devices = DeviceAssembler.assemble(records: [mx, receiverMouse], directHIDPP: [:], receivers: [key: info], database: database)
        #expect(devices.first { $0.vendorID == 0x046D && $0.productID == 0xB034 }?.senderIDs == [10, 11, 12])
        let slots = devices.filter { $0.receiverSlot != nil }
        #expect(slots.count == 2)
        #expect(slots.allSatisfy { $0.senderIDs == [20, 22] })
    }

    @Test func transportClassification() {
        #expect(DeviceAssembler.transport(of: mxMasterBluetooth) == .bluetooth)
        #expect(DeviceAssembler.transport(of: cheapUSBMouse) == .usb)
        #expect(DeviceAssembler.transport(of: builtInTrackpad) == .builtIn)
    }
}
