import AppKit

/// A window worked entirely from the keyboard.
///
/// Every shortcut uses Command. VoiceOver's commands need Control with Option, or Caps Lock,
/// and TurnOver lets Command shortcuts through, so neither screen reader takes these.
final class KeyboardWindow: NSWindow {
    struct Shortcut {
        var key: String
        var modifiers: NSEvent.ModifierFlags = .command
        var run: () -> Void
    }

    var shortcuts: [Shortcut] = []

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let pressed = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if let match = shortcuts.first(where: { $0.key == key && $0.modifiers == pressed }) {
            match.run()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Text that can be read and selected but not changed. Tab leaves it.
final class ReadingView: NSTextView {
    override func insertTab(_ sender: Any?) { window?.selectNextKeyView(sender) }
    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(sender) }

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "\t" { return insertTab(nil) }
        if event.charactersIgnoringModifiers == "\u{19}" { return insertBacktab(nil) } // Shift Tab
        super.keyDown(with: event)
    }

    static func make(label: String) -> (scroll: NSScrollView, text: ReadingView) {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let text = ReadingView(frame: NSRect(x: 0, y: 0, width: 500, height: 200))
        text.isEditable = false
        text.isRichText = false
        text.font = .preferredFont(forTextStyle: .body)
        text.textColor = .textColor
        text.textContainerInset = NSSize(width: 4, height: 6)
        text.autoresizingMask = .width
        text.isVerticallyResizable = true
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = true
        text.setAccessibilityLabel(label)
        scroll.documentView = text
        return (scroll, text)
    }

    /// Replaces the text, leaving it alone when nothing changed so the reader keeps its place.
    func show(_ value: String) {
        if string != value { string = value }
    }
}

@MainActor
enum Layout {
    static func window(title: String, views: [NSView], stretching scroll: NSScrollView) -> KeyboardWindow {
        let window = KeyboardWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 400),
                                    styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 300)

        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        window.contentView = content
        var constraints = [
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 160),
        ]
        constraints += views.map { $0.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32) }
        NSLayoutConstraint.activate(constraints)
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        window.center()
        return window
    }
}
