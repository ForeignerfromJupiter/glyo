import Carbon.HIToolbox

/// The emergency off shortcut, ⌃⌥⌘G by default (PRD F10).
///
/// It uses a Carbon system hot key, not the event tap, so it keeps working even if the tap or a
/// profile is broken. Hot keys need no permissions.
@MainActor
final class EmergencyHotKey {
    private static var current: EmergencyHotKey?

    private let action: () -> Void
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    /// Shown in menus and the HUD.
    static let displayString = "⌃⌥⌘G"

    init(action: @escaping () -> Void) {
        self.action = action
    }

    @discardableResult
    func register() -> Bool {
        EmergencyHotKey.current = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ in
                // Carbon delivers hot keys on the main thread.
                MainActor.assumeIsolated { EmergencyHotKey.current?.action() }
                return noErr
            },
            1, &spec, nil, &handlerRef
        )
        let hotKeyID = EventHotKeyID(signature: OSType(0x474C_4944), id: 1)  // 'GLID'
        let registerStatus = RegisterEventHotKey(
            UInt32(kVK_ANSI_G),
            UInt32(controlKey | optionKey | cmdKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        return installStatus == noErr && registerStatus == noErr
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        hotKeyRef = nil
        handlerRef = nil
        if EmergencyHotKey.current === self { EmergencyHotKey.current = nil }
    }
}
