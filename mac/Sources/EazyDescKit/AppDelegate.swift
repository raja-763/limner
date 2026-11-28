import AppKit
import EazyDescCore
import OSLog
import ServiceManagement

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Events only: never pictures, words or the key.
    private let log = Logger(subsystem: "app.limner.mac", category: "shortcut")
    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    private var shortcut = KeyShortcut.load()
    private var describeEntry: NSMenuItem?
    private lazy var windows: Windows = {
        let session = Session(send: { [weak self] conversation, onText in
            guard let client = self?.client() else { throw KeyMissing() }
            return try await client.send(conversation, onText: onText)
        }, announce: { [weak self] message in self?.windows.announce(message) })
        let windows = Windows(session: session)
        windows.onSetKey = { [weak self] in self?.setKey() }
        windows.onPreferences = { [weak self] in self?.showPreferences() }
        return windows
    }()
    private lazy var preferences = PreferencesWindow(actions: PreferenceActions(
        shortcut: { [unowned self] in shortcut },
        setShortcut: { [unowned self] in change(to: $0) },
        pauseShortcut: { [unowned self] paused in
            if paused { hotKey = nil } else if hotKey == nil { register() }
        },
        permissionStatus: { $0.status() },
        changePermission: { $0.change() },
        hasKey: { KeyStore.load() != nil },
        setKey: { [unowned self] in setKey() },
        opensAtLogin: { SMAppService.mainApp.status == .enabled },
        toggleOpenAtLogin: { [unowned self] in toggleOpenAtLogin() },
        announce: Windows.speak))
    private var hasDescribed = false
    private var isReading = false

    private struct KeyMissing: LocalizedError {
        var errorDescription: String? { "No API key yet. Press Command K to add one, then Command T to try again." }
    }

    public override init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "text.below.photo", accessibilityDescription: "EazyDesc")
        item.button?.setAccessibilityLabel("EazyDesc")

        let menu = NSMenu()
        describeEntry = menu.addItem(withTitle: "Describe Focused Item", action: #selector(describeItem), keyEquivalent: "")
        menu.addItem(withTitle: "Show Last Description", action: #selector(showLast), keyEquivalent: "")
        menu.addItem(withTitle: "Ask a Follow-up", action: #selector(askFollowUp), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Set Claude API Key…", action: #selector(setKey), keyEquivalent: "")
        menu.addItem(withTitle: "Preferences…", action: #selector(showPreferences), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit EazyDesc", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for entry in menu.items where entry.action != #selector(NSApplication.terminate(_:)) { entry.target = self }
        item.menu = menu
        statusItem = item

        register()
        ItemReader.askForPermissions()
        log.notice("started, shortcut registered: \(self.hotKey != nil, privacy: .public)")
        if hotKey == nil {
            windows.fail("Another app is already using \(shortcut.name). Press Command Comma to choose another.")
        }
    }

    @objc private func describeItem() {
        log.notice("describe requested")
        guard !isReading else { return }
        isReading = true
        // Read the item before showing anything, while the screen reader is still on it.
        Task {
            defer { isReading = false }
            do {
                let item = try await ItemReader.current()
                log.notice("item read")
                hasDescribed = true
                windows.describe(item)
            } catch {
                // The kind of problem only: never what was on screen.
                log.notice("item not read: \(String(describing: error), privacy: .public)")
                windows.fail(error.localizedDescription)
            }
        }
    }

    @objc private func showLast() {
        if hasDescribed {
            windows.showDescription()
        } else {
            windows.fail("Nothing described yet. Put VoiceOver on an item and press \(shortcut.name).")
        }
    }

    @objc private func askFollowUp() { windows.showFollowUp() }

    private func register() {
        hotKey = HotKey(shortcut) { [weak self] in self?.describeItem() }
        describeEntry?.title = "Describe Focused Item (\(shortcut.name))"
    }

    /// Takes a new shortcut if no other app has it.
    private func change(to new: KeyShortcut) -> Bool {
        hotKey = nil
        guard HotKey(new, action: {}) != nil else { return false }
        shortcut = new
        new.save()
        describeEntry?.title = "Describe Focused Item (\(new.name))"
        return true
    }

    @objc private func showPreferences() { preferences.show() }

    private func toggleOpenAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
                Windows.speak("EazyDesc will not open at login.")
            } else {
                try SMAppService.mainApp.register()
                Windows.speak("EazyDesc will open at login.")
            }
        } catch {
            windows.fail("Could not change Open at Login. \(error.localizedDescription)")
        }
    }

    /// The client to use, asking for a key the first time. Nil if the user gives none.
    private func client() -> ClaudeClient? {
        // Only a server on this Mac may stand in for Claude, for testing. It never sees the real key.
        if let text = ProcessInfo.processInfo.environment["EAZYDESC_API_URL"], let url = URL(string: text),
           ["127.0.0.1", "localhost"].contains(url.host) {
            return ClaudeClient(key: "test-key", url: url)
        }
        if KeyStore.load() == nil { setKey() }
        return KeyStore.load().map { ClaudeClient(key: $0) }
    }

    @objc private func setKey() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Claude API key"
        alert.informativeText = "Paste a key from console.anthropic.com. It is kept in your keychain. "
            + "Each description sends the focused item to Anthropic and is billed to that key."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.setAccessibilityLabel("Claude API key")
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        Windows.speak(KeyStore.save(key) ? "API key saved." : "Failed. The key could not be saved.")
    }

    /// Menu bar apps show no menus of their own, but these make Command shortcuts work in the window.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let item = NSMenuItem()
        item.submenu = edit
        main.addItem(item)
        return main
    }
}
