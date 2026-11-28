import AppKit
import Carbon.HIToolbox

/// The system-wide shortcut that describes an item. The user can choose it.
public struct KeyShortcut: Equatable {
    public var keyCode: Int
    public var modifiers: NSEvent.ModifierFlags

    /// Control+Command+Shift+1.
    public static let standard = KeyShortcut(keyCode: kVK_ANSI_1, modifiers: [.control, .command, .shift])

    static let keyNames: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E", kVK_ANSI_F: "F",
        kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R",
        kVK_ANSI_S: "S", kVK_ANSI_T: "T", kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
        kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// In the order macOS names them.
    public var name: String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("Control") }
        if modifiers.contains(.option) { parts.append("Option") }
        if modifiers.contains(.command) { parts.append("Command") }
        if modifiers.contains(.shift) { parts.append("Shift") }
        parts.append(Self.keyNames[keyCode] ?? "key \(keyCode)")
        return parts.joined(separator: "+")
    }

    /// Why this cannot be the shortcut, or nil if it can.
    public var problem: String? {
        if Self.keyNames[keyCode] == nil { return "Use a letter, a number or a function key." }
        if !modifiers.contains(.command) { return "Include Command, so screen readers leave the shortcut alone." }
        if modifiers.intersection([.control, .option, .shift]).isEmpty {
            return "Add Control, Option or Shift as well, so other apps keep their own shortcuts."
        }
        return nil
    }

    /// Allowed, but worth knowing.
    public var warning: String? {
        modifiers.isSuperset(of: [.control, .option])
            ? "VoiceOver takes Control with Option, so this only works with VoiceOver off." : nil
    }

    var carbonModifiers: Int {
        var result = 0
        if modifiers.contains(.control) { result |= controlKey }
        if modifiers.contains(.option) { result |= optionKey }
        if modifiers.contains(.command) { result |= cmdKey }
        if modifiers.contains(.shift) { result |= shiftKey }
        return result
    }

    public static func load(from defaults: UserDefaults = .standard) -> KeyShortcut {
        guard let key = defaults.object(forKey: "shortcutKey") as? Int,
              let flags = defaults.object(forKey: "shortcutModifiers") as? Int else { return standard }
        let saved = KeyShortcut(keyCode: key, modifiers: NSEvent.ModifierFlags(rawValue: UInt(flags)))
        return saved.problem == nil ? saved : standard
    }

    public func save(to defaults: UserDefaults = .standard) {
        defaults.set(keyCode, forKey: "shortcutKey")
        defaults.set(Int(modifiers.rawValue), forKey: "shortcutModifiers")
    }
}
