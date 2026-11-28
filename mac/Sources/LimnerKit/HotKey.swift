import AppKit
import Carbon.HIToolbox

/// A system-wide keyboard shortcut. Needs no special permission.
public final class HotKey {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    private let id: UInt32

    /// Returns nil if macOS will not register the shortcut.
    public init?(id: UInt32, keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action
        self.id = id
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            var pressed = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            // Leave other shortcuts to their own handlers.
            guard pressed.id == hotKey.id else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { hotKey.action() }
            return noErr
        }, 1, &eventType, context, &handler)
        guard installed == noErr else { return nil }

        let identifier = EventHotKeyID(signature: OSType(0x4C4D4E52), id: id) // "LMNR"
        guard RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), identifier,
                                  GetApplicationEventTarget(), 0, &hotKey) == noErr else {
            if let handler { RemoveEventHandler(handler) }
            handler = nil
            return nil
        }
    }

    /// Control+Command+Shift+1, the one that works with VoiceOver on.
    public static func summon(action: @escaping () -> Void) -> HotKey? {
        HotKey(id: 1, keyCode: kVK_ANSI_1, modifiers: controlKey | cmdKey | shiftKey, action: action)
    }

    /// Control+Option+Command+Shift+1. VoiceOver keeps Control+Option for itself,
    /// so this one only arrives when VoiceOver is off.
    public static func summonWithOption(action: @escaping () -> Void) -> HotKey? {
        HotKey(id: 2, keyCode: kVK_ANSI_1, modifiers: controlKey | optionKey | cmdKey | shiftKey, action: action)
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}
