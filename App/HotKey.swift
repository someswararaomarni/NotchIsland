import AppKit
import Carbon.HIToolbox

/// System-wide shortcut (⌥⌘N) to open/close the island on the screen under the pointer.
/// Uses Carbon's RegisterEventHotKey, which needs no Accessibility permission.
final class HotKey {
    static let shared = HotKey()
    var onPress: (() -> Void)?
    private var ref: EventHotKeyRef?

    func register() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.shared.onPress?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x4E49534C), id: 1)   // 'NISL'
        RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(optionKey | cmdKey), id, GetApplicationEventTarget(), 0, &ref)
    }
}
