import Carbon.HIToolbox

/// A key that works in every app, without any permission. macOS hands over only this one, and no app gets it then.
@MainActor
final class HotKey {
    private static var all: [UInt32: HotKey] = [:]
    private static var handler: EventHandlerRef?

    private let key: Int, modifiers: Int, id: UInt32
    private let action: () -> Void
    private var ref: EventHotKeyRef?

    init(key: Int, modifiers: Int, id: UInt32, action: @escaping () -> Void) {
        (self.key, self.modifiers, self.id, self.action) = (key, modifiers, id, action)
    }

    @discardableResult
    func register() -> Bool {
        guard ref == nil else { return true }
        if Self.handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                let read = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                // Carbon delivers hot keys on the main thread. One that can't be read counts as the emergency one: that must always work.
                let wanted = read == noErr ? id.id : EmergencyHotKey.id
                MainActor.assumeIsolated { HotKey.all[wanted]?.action() }
                return noErr
            }, 1, &spec, nil, &Self.handler)
            guard status == noErr else { return false }
        }
        Self.all[id] = self
        // 'GLID'
        return RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: OSType(0x474C_4944), id: id), GetApplicationEventTarget(), 0, &ref) == noErr
    }

    func unregister() {
        guard let ref else { return }
        UnregisterEventHotKey(ref)
        self.ref = nil
        Self.all[id] = nil
    }
}

/// The emergency off shortcut, ⌃⌥⌘G by default (PRD F10).
///
/// It uses a Carbon system hot key, not the event tap, so it keeps working even if the tap or a
/// profile is broken. Hot keys need no permissions.
@MainActor
final class EmergencyHotKey {
    /// Shown in menus and the HUD.
    static let displayString = "⌃⌥⌘G"
    nonisolated static let id: UInt32 = 1

    private let key: HotKey

    init(action: @escaping () -> Void) {
        key = HotKey(key: kVK_ANSI_G, modifiers: controlKey | optionKey | cmdKey, id: Self.id, action: action)
    }

    @discardableResult
    func register() -> Bool { key.register() }
    func unregister() { key.unregister() }
}
