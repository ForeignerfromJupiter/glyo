import DeviceKit
import GlyoModel
import Profiles

extension MouseSwitch {
    /// The mice Glyo sees now, with the ones turned off in the menu.
    @MainActor
    init(devices: DeviceMonitor, store: SettingsStore) {
        let mice = devices.configurableDevices.filter { !$0.isEmptyReceiver }.map {
            Mouse(id: $0.id, senderIDs: $0.senderIDs, isAwake: $0.isOnline && $0.identification != .identifying && !$0.isUnreadableReceiver)
        }
        self.init(mice: mice, chosenOff: store.settings.offMice, lent: store.lentMice)
    }
}
