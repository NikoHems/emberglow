import Carbon.HIToolbox
import Foundation

/// A system-wide keyboard shortcut. Carbon hot keys need no accessibility permission.
@MainActor
final class HotKey {
    private static var action: (() -> Void)?

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// ⌃⌥⌘D
    static func controlOptionCommandD(_ action: @escaping () -> Void) -> HotKey? {
        HotKey(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(controlKey | optionKey | cmdKey), action: action)
    }

    private init?(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ in
                // Delivered on the main run loop.
                MainActor.assumeIsolated { HotKey.action?() }
                return noErr
            }, 1, &pressed, nil, &handler)
        guard installed == noErr else { return nil }

        let id = EventHotKeyID(signature: OSType(0x454D_4247), id: 1)  // 'EMBG'
        guard RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKey) == noErr else {
            if let handler { RemoveEventHandler(handler) }
            return nil
        }
        HotKey.action = action
    }
}
