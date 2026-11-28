import AppKit
import Carbon.HIToolbox

/// A system-wide keyboard shortcut. Needs no special permission.
public final class HotKey {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    /// Returns nil if macOS will not register the shortcut.
    public init?(_ shortcut: KeyShortcut, action: @escaping () -> Void) {
        self.action = action
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { hotKey.action() }
            return noErr
        }, 1, &eventType, context, &handler)
        guard installed == noErr else { return nil }

        let identifier = EventHotKeyID(signature: OSType(0x4C4D4E52), id: 1) // "LMNR"
        guard RegisterEventHotKey(UInt32(shortcut.keyCode), UInt32(shortcut.carbonModifiers), identifier,
                                  GetApplicationEventTarget(), 0, &hotKey) == noErr else {
            if let handler { RemoveEventHandler(handler) }
            handler = nil
            return nil
        }
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}
