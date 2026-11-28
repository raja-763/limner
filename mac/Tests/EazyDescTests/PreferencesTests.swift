import AppKit
import Carbon.HIToolbox
import XCTest
@testable import EazyDescKit

@MainActor
final class PreferencesTests: XCTestCase {
    private final class Saved {
        var shortcut = KeyShortcut.standard
        var taken: KeyShortcut?
        var changed: [Permission] = []
        var spoken: [String] = []
        var keyAsked = 0
        var login = false
    }

    private func window(_ saved: Saved) -> PreferencesWindow {
        let window = PreferencesWindow(actions: PreferenceActions(
            shortcut: { saved.shortcut },
            setShortcut: { if $0 == saved.taken { return false }; saved.shortcut = $0; return true },
            pauseShortcut: { _ in },
            permissionStatus: { $0 == .screenRecording ? "Not allowed" : "Allowed" },
            changePermission: { saved.changed.append($0) },
            hasKey: { false },
            setKey: { saved.keyAsked += 1 },
            opensAtLogin: { saved.login },
            toggleOpenAtLogin: { saved.login.toggle() },
            announce: { saved.spoken.append($0) }))
        window.refresh()
        return window
    }

    private func press(_ key: String, in window: PreferencesWindow, modifiers: NSEvent.ModifierFlags = .command,
                       code: Int = 0) throws -> Bool {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.window.windowNumber, context: nil, characters: key,
            charactersIgnoringModifiers: key, isARepeat: false, keyCode: UInt16(code)))
        return window.window.performKeyEquivalent(with: event)
    }

    func testShortcutNamesAndRules() {
        XCTAssertEqual(KeyShortcut.standard.name, "Control+Command+Shift+1")
        XCTAssertNil(KeyShortcut.standard.problem)
        XCTAssertNil(KeyShortcut.standard.warning)
        XCTAssertNotNil(KeyShortcut(keyCode: kVK_ANSI_D, modifiers: [.control, .shift]).problem)
        XCTAssertNotNil(KeyShortcut(keyCode: kVK_ANSI_D, modifiers: .command).problem)
        XCTAssertNotNil(KeyShortcut(keyCode: kVK_Tab, modifiers: [.command, .shift]).problem)
        let original = KeyShortcut(keyCode: kVK_ANSI_1, modifiers: [.control, .option, .command, .shift])
        XCTAssertNil(original.problem)
        XCTAssertNotNil(original.warning)
    }

    func testTheShortcutIsRemembered() throws {
        let name = "eazydesc-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(KeyShortcut.load(from: defaults), .standard)
        let chosen = KeyShortcut(keyCode: kVK_ANSI_D, modifiers: [.command, .shift])
        chosen.save(to: defaults)
        XCTAssertEqual(KeyShortcut.load(from: defaults), chosen)
    }

    func testTypingInTheBoxChangesTheShortcut() throws {
        let saved = Saved()
        let window = window(saved)
        XCTAssertTrue(window.window.makeFirstResponder(window.field))
        XCTAssertTrue(try press("d", in: window, modifiers: [.control, .command], code: kVK_ANSI_D))
        XCTAssertEqual(saved.shortcut.name, "Control+Command+D")
        XCTAssertEqual(window.field.stringValue, "Control+Command+D")
        XCTAssertEqual(saved.spoken.last, "Shortcut is now Control+Command+D.")

        _ = try press("x", in: window, modifiers: [.control, .shift], code: kVK_ANSI_X)
        XCTAssertEqual(saved.shortcut.name, "Control+Command+D")
        XCTAssertTrue(try XCTUnwrap(saved.spoken.last).hasPrefix("Not changed. Include Command"))

        saved.taken = KeyShortcut(keyCode: kVK_ANSI_Z, modifiers: [.command, .shift])
        _ = try press("z", in: window, modifiers: [.command, .shift], code: kVK_ANSI_Z)
        XCTAssertEqual(saved.spoken.last, "Not changed. Another app already uses Command+Shift+Z.")

        XCTAssertTrue(try press("d", in: window))
        XCTAssertEqual(saved.shortcut, .standard)
    }

    func testNumbersOpenPermissionsFromTheKeyboard() throws {
        let saved = Saved()
        let window = window(saved)
        XCTAssertTrue(window.text.string.contains("Command 2. Screen and System Audio Recording: Not allowed."))
        for number in ["1", "2", "3"] { XCTAssertTrue(try press(number, in: window)) }
        XCTAssertEqual(saved.changed, Permission.allCases)
        XCTAssertTrue(try press("k", in: window))
        XCTAssertEqual(saved.keyAsked, 1)
        XCTAssertTrue(try press("l", in: window))
        XCTAssertTrue(window.text.string.contains("Command L. Open at login: on."))
    }
}
