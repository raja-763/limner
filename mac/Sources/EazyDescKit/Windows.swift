import AppKit

/// The description window and the follow-up window.
@MainActor
public final class Windows: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    static let descriptionHelp = "Command R asks a follow-up. Command Shift C copies the description. "
        + "Command T tries again. Command K sets the API key. Command Comma opens Preferences. Escape closes."
    static let followUpHelp = "Return sends your question. Command D goes back to the description. "
        + "Command Shift C copies the answers. Escape closes this window."

    let session: Session
    let descriptionWindow: KeyboardWindow
    let followUpWindow: KeyboardWindow
    let descriptionStatus = NSTextField(wrappingLabelWithString: "")
    let descriptionText: ReadingView
    let followUpStatus = NSTextField(wrappingLabelWithString: "")
    let answers: ReadingView
    let question = NSTextField()

    /// Asks the app to set the API key.
    public var onSetKey: () -> Void = {}
    public var onPreferences: () -> Void = {}
    /// When a window last came forward. The screen reader is busy announcing it for a moment.
    private var shownAt = Date.distantPast
    private var waitingToSpeak: DispatchWorkItem?
    /// Puts text on the clipboard.
    var copy: (String) -> Void = { text in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    public init(session: Session) {
        self.session = session
        let top = ReadingView.make(label: "Description")
        descriptionText = top.text
        let bottom = ReadingView.make(label: "Questions and answers")
        answers = bottom.text

        question.placeholderString = "Ask a follow-up question"
        question.setAccessibilityLabel("Follow-up question")

        descriptionWindow = Layout.window(
            title: "EazyDesc Description",
            views: [descriptionStatus, top.scroll, Self.help(Self.descriptionHelp)], stretching: top.scroll)
        followUpWindow = Layout.window(
            title: "EazyDesc Follow-up",
            views: [followUpStatus, bottom.scroll, question, Self.help(Self.followUpHelp)], stretching: bottom.scroll)
        super.init()

        descriptionWindow.delegate = self
        followUpWindow.delegate = self
        question.delegate = self
        followUpWindow.setFrameOrigin(NSPoint(x: followUpWindow.frame.origin.x + 40,
                                              y: followUpWindow.frame.origin.y - 40))

        descriptionWindow.initialFirstResponder = descriptionText
        descriptionText.nextKeyView = descriptionText
        question.nextKeyView = answers
        answers.nextKeyView = question
        followUpWindow.initialFirstResponder = question

        descriptionWindow.shortcuts = [
            .init(key: "r") { [weak self] in self?.showFollowUp() },
            .init(key: "c", modifiers: [.command, .shift]) { [weak self] in self?.copyDescription() },
            .init(key: "t") { [weak self] in self?.session.tryAgain() },
            .init(key: "k") { [weak self] in self?.onSetKey() },
            .init(key: ",") { [weak self] in self?.onPreferences() },
            .init(key: "w") { [weak self] in self?.descriptionWindow.performClose(nil) },
            .init(key: "\u{1b}", modifiers: []) { [weak self] in self?.descriptionWindow.performClose(nil) },
        ]
        followUpWindow.shortcuts = [
            .init(key: "\r") { [weak self] in self?.sendQuestion() },
            .init(key: "d") { [weak self] in self?.showDescription() },
            .init(key: "c", modifiers: [.command, .shift]) { [weak self] in self?.copyAnswers() },
            .init(key: "k") { [weak self] in self?.onSetKey() },
            .init(key: ",") { [weak self] in self?.onPreferences() },
            .init(key: "w") { [weak self] in self?.followUpWindow.performClose(nil) },
            .init(key: "\u{1b}", modifiers: []) { [weak self] in self?.followUpWindow.performClose(nil) },
        ]
        session.onChange = { [weak self] in self?.refresh() }
    }

    private static func help(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.textColor = .secondaryLabelColor
        return label
    }

    /// Says it once the window has been announced, so neither cuts the other off.
    /// Only the newest waiting message is said.
    public func announce(_ message: String) {
        waitingToSpeak?.cancel()
        let next = DispatchWorkItem { Self.speak(message) }
        waitingToSpeak = next
        let wait = max(0, shownAt.addingTimeInterval(0.9).timeIntervalSinceNow)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: next)
    }

    public static func speak(_ message: String) {
        let source: Any = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp as Any
        NSAccessibility.post(element: source, notification: .announcementRequested, userInfo: [
            .announcement: message,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    public func describe(_ item: FocusedItem) {
        followUpWindow.orderOut(nil)
        question.stringValue = ""
        showDescription()
        session.describe(item)
    }

    public func fail(_ message: String) {
        followUpWindow.orderOut(nil)
        showDescription()
        session.fail(message)
    }

    public func showDescription() {
        if !descriptionWindow.isKeyWindow { shownAt = Date() }
        NSApp?.activate(ignoringOtherApps: true)
        descriptionWindow.makeKeyAndOrderFront(nil)
        descriptionWindow.makeFirstResponder(descriptionText)
    }

    public func showFollowUp() {
        guard session.hasDescription else { return session.report("There is no description to ask about yet.") }
        shownAt = Date()
        NSApp?.activate(ignoringOtherApps: true)
        followUpWindow.makeKeyAndOrderFront(nil)
        followUpWindow.makeFirstResponder(question)
    }

    func sendQuestion() {
        if session.ask(question.stringValue) { question.stringValue = "" }
    }

    private func copyDescription() {
        guard session.hasDescription else { return session.report("Nothing to copy yet.") }
        copy(session.description)
        session.report("Description copied.")
    }

    private func copyAnswers() {
        guard !answers.string.isEmpty else { return session.report("Nothing to copy yet.") }
        copy(answers.string)
        session.report("Answers copied.")
    }

    private func refresh() {
        descriptionStatus.stringValue = session.status
        followUpStatus.stringValue = session.status
        // Until there is a description, the box holds the status, so it is read on arrival.
        descriptionText.show(session.hasDescription ? session.description : session.status)
        answers.show(session.followUps
            .map { "You asked: \($0.question)\n\($0.answer)" }
            .joined(separator: "\n\n"))
        if question.stringValue.isEmpty, let unanswered = session.unanswered { question.stringValue = unanswered }
    }

    // Return in the question box sends it.
    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            sendQuestion()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            followUpWindow.performClose(nil)
            return true
        default:
            return false
        }
    }

    public func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === followUpWindow {
            // Back to the description, unless that is already closed.
            if descriptionWindow.isVisible {
                descriptionWindow.makeKeyAndOrderFront(nil)
                descriptionWindow.makeFirstResponder(descriptionText)
            } else {
                finish()
            }
        } else {
            followUpWindow.orderOut(nil)
            finish()
        }
    }

    private func finish() {
        session.stop()
        // Give the keyboard back to the app the user came from.
        NSApp?.hide(nil)
    }
}
