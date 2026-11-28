import AppKit

/// What the preferences window shows and changes.
@MainActor
public struct PreferenceActions {
    var shortcut: () -> KeyShortcut
    /// Returns false if another app already uses the shortcut.
    var setShortcut: (KeyShortcut) -> Bool
    /// Stops the shortcut while a new one is being typed.
    var pauseShortcut: (Bool) -> Void
    var permissionStatus: (Permission) -> String
    var changePermission: (Permission) -> Void
    var hasKey: () -> Bool
    var setKey: () -> Void
    var opensAtLogin: () -> Bool
    var toggleOpenAtLogin: () -> Void
    var announce: (String) -> Void
}

/// Reads the keys typed while it has the focus. Tab, Escape and single-modifier
/// shortcuts pass through, so the window can still be worked and left.
final class ShortcutField: NSTextField {
    var onType: (KeyShortcut) -> Void = { _ in }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    private var isFocused: Bool { window?.firstResponder === self }

    private func take(_ event: NSEvent) -> Bool {
        let held = event.modifierFlags.intersection([.control, .option, .command, .shift])
        let count = [NSEvent.ModifierFlags.control, .option, .command, .shift].filter { held.contains($0) }.count
        guard isFocused, count >= 2 else { return false }
        onType(KeyShortcut(keyCode: Int(event.keyCode), modifiers: held))
        return true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        take(event) || super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if take(event) { return }
        switch event.charactersIgnoringModifiers {
        case "\t": window?.selectNextKeyView(self)
        case "\u{19}": window?.selectPreviousKeyView(self)
        case "\u{1b}": window?.performClose(self)
        default: super.keyDown(with: event)
        }
    }
}

@MainActor
final class PreferencesWindow: NSObject, NSWindowDelegate {
    let window: KeyboardWindow
    let text: ReadingView
    let field = ShortcutField(labelWithString: "")
    private let actions: PreferenceActions
    private var message = ""

    init(actions: PreferenceActions) {
        self.actions = actions
        let box = ReadingView.make(label: "Preferences")
        text = box.text
        field.isBezeled = true
        field.drawsBackground = true
        field.setAccessibilityLabel("Shortcut. Type new keys to change it")
        window = Layout.window(title: "EazyDesc Preferences", views: [box.scroll, field], stretching: box.scroll)
        super.init()
        window.delegate = self
        window.setContentSize(NSSize(width: 560, height: 440))
        window.initialFirstResponder = text
        text.nextKeyView = field
        field.nextKeyView = text
        field.onType = { [weak self] in self?.choose($0) }

        var shortcuts = Permission.allCases.enumerated().map { index, permission in
            KeyboardWindow.Shortcut(key: "\(index + 1)") { [weak self] in self?.change(permission) }
        }
        shortcuts += [
            .init(key: "d") { [weak self] in self?.choose(.standard) },
            .init(key: "k") { [weak self] in self?.actions.setKey(); self?.refresh() },
            .init(key: "l") { [weak self] in self?.toggleLogin() },
            .init(key: "w") { [weak self] in self?.window.performClose(nil) },
            .init(key: "\u{1b}", modifiers: []) { [weak self] in self?.window.performClose(nil) },
        ]
        window.shortcuts = shortcuts
    }

    func show() {
        message = ""
        refresh()
        NSApp?.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(text)
    }

    func choose(_ shortcut: KeyShortcut) {
        if let problem = shortcut.problem {
            say("Not changed. \(problem)")
        } else if actions.setShortcut(shortcut) {
            say(["Shortcut is now \(shortcut.name).", shortcut.warning].compactMap { $0 }.joined(separator: " "))
        } else {
            say("Not changed. Another app already uses \(shortcut.name).")
        }
    }

    private func change(_ permission: Permission) {
        actions.changePermission(permission)
        say("Opening the setting for \(permission.title).")
    }

    private func toggleLogin() {
        actions.toggleOpenAtLogin()
        say("Open at login is \(actions.opensAtLogin() ? "on" : "off").")
    }

    private func say(_ words: String) {
        message = words
        refresh()
        actions.announce(words)
    }

    func refresh() {
        let shortcut = actions.shortcut()
        field.stringValue = shortcut.name
        let permissions = Permission.allCases.enumerated().map { index, permission in
            "Command \(index + 1). \(permission.title): \(actions.permissionStatus(permission))."
        }
        var lines = message.isEmpty ? [] : [message, ""]
        lines += [
            "Shortcut to describe an item: \(shortcut.name).",
            "To change it, press Tab to reach the shortcut box and type the new keys.",
            "Command D goes back to \(KeyShortcut.standard.name).",
            "",
            "Permissions. Press the number to open that setting.",
        ]
        lines += permissions
        lines += [
            "",
            "Command K. Claude API key: \(actions.hasKey() ? "saved" : "not set").",
            "Command L. Open at login: \(actions.opensAtLogin() ? "on" : "off").",
            "Escape closes.",
        ]
        text.show(lines.joined(separator: "\n"))
    }

    // Coming back from System Settings shows the new state.
    func windowDidBecomeKey(_ notification: Notification) {
        actions.pauseShortcut(true)
        refresh()
    }

    func windowDidResignKey(_ notification: Notification) { actions.pauseShortcut(false) }

    func windowWillClose(_ notification: Notification) { actions.pauseShortcut(false) }
}
