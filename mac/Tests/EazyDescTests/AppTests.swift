import AppKit
import XCTest
@testable import EazyDescCore
@testable import EazyDescKit

@MainActor
final class AppTests: XCTestCase {
    private static func png(width: Int, height: Int) -> Data {
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return image.representation(using: .png, properties: [:])!
    }

    private func item() throws -> FocusedItem {
        FocusedItem(picture: try XCTUnwrap(ItemPicture(imageData: Self.png(width: 20, height: 10))))
    }

    /// Answers in turn from a list; an error in the list is thrown.
    private final class Answers {
        var queue: [Result<String, ClaudeError>]
        var asked: [Conversation] = []
        var spoken: [String] = []
        var copied = ""
        init(_ queue: [Result<String, ClaudeError>]) { self.queue = queue }
    }

    private func windows(_ answers: Answers) -> Windows {
        let session = Session(send: { conversation, onText in
            let next = await MainActor.run { () -> Result<String, ClaudeError> in
                answers.asked.append(conversation)
                return answers.queue.removeFirst()
            }
            let text = try next.get()
            onText(text)
            return Reply(parts: [.text(text)])
        }, announce: { answers.spoken.append($0) })
        let windows = Windows(session: session)
        windows.copy = { answers.copied = $0 }
        addTeardownBlock { @MainActor in
            windows.followUpWindow.orderOut(nil)
            windows.descriptionWindow.orderOut(nil)
        }
        return windows
    }

    private func press(_ key: String, _ modifiers: NSEvent.ModifierFlags = .command, in window: NSWindow,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: key,
            charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0))
        XCTAssertTrue(window.performKeyEquivalent(with: event), "shortcut not handled", file: file, line: line)
    }

    func testDescriptionThenFollowUpInItsOwnWindow() async throws {
        let answers = Answers([.success("A dog on grass."), .success("It is brown.")])
        let windows = windows(answers)
        windows.describe(try item())
        await windows.session.settle()
        XCTAssertEqual(answers.spoken, ["Processing the picture.", "A dog on grass."])
        XCTAssertEqual(windows.descriptionStatus.stringValue, "Description ready.")
        XCTAssertEqual(windows.descriptionText.string, "A dog on grass.")
        XCTAssertFalse(windows.followUpWindow.isVisible)

        try press("r", in: windows.descriptionWindow)
        XCTAssertTrue(windows.followUpWindow.isVisible)
        windows.question.stringValue = "What colour?"
        try press("\r", in: windows.followUpWindow)
        XCTAssertEqual(windows.question.stringValue, "")
        await windows.session.settle()
        XCTAssertEqual(windows.answers.string, "You asked: What colour?\nIt is brown.")
        XCTAssertEqual(windows.descriptionText.string, "A dog on grass.")
        XCTAssertEqual(answers.spoken.suffix(2), ["Processing your question.", "It is brown."])
        XCTAssertEqual(answers.asked.last?.messages.count, 3)

        try press("c", [.command, .shift], in: windows.followUpWindow)
        XCTAssertEqual(answers.copied, "You asked: What colour?\nIt is brown.")
        try press("d", in: windows.followUpWindow)
        try press("c", [.command, .shift], in: windows.descriptionWindow)
        XCTAssertEqual(answers.copied, "A dog on grass.")
        try press("\u{1b}", [], in: windows.followUpWindow)
        XCTAssertFalse(windows.followUpWindow.isVisible)
        XCTAssertTrue(windows.descriptionWindow.isVisible)
        try press("\u{1b}", [], in: windows.descriptionWindow)
        XCTAssertFalse(windows.descriptionWindow.isVisible)
    }

    func testFailureIsSpokenAndCanBeTriedAgain() async throws {
        let answers = Answers([.failure(.busy), .success("A cat.")])
        let windows = windows(answers)
        windows.describe(try item())
        await windows.session.settle()
        XCTAssertEqual(answers.spoken.last, "Failed. Claude is busy. Wait a moment and try again.")
        XCTAssertEqual(windows.descriptionText.string, "Failed. Claude is busy. Wait a moment and try again.")

        try press("r", in: windows.descriptionWindow)
        XCTAssertFalse(windows.followUpWindow.isVisible)
        XCTAssertEqual(answers.spoken.last, "There is no description to ask about yet.")

        try press("t", in: windows.descriptionWindow)
        await windows.session.settle()
        XCTAssertEqual(windows.descriptionText.string, "A cat.")
        try press("t", in: windows.descriptionWindow)
        XCTAssertEqual(answers.spoken.last, "There is nothing to try again.")
    }

    func testAFailedFollowUpGoesBackInTheBox() async throws {
        let answers = Answers([.success("A cat."), .failure(.busy), .success("Two.")])
        let windows = windows(answers)
        windows.describe(try item())
        await windows.session.settle()
        windows.showFollowUp()
        windows.question.stringValue = "How many?"
        windows.sendQuestion()
        await windows.session.settle()
        XCTAssertEqual(windows.question.stringValue, "How many?")
        XCTAssertEqual(windows.answers.string, "")
        windows.sendQuestion()
        await windows.session.settle()
        XCTAssertEqual(answers.asked.last?.messages.count, 3)
        XCTAssertEqual(windows.answers.string, "You asked: How many?\nTwo.")
    }

    func testANewPictureStartsOver() async throws {
        let answers = Answers([.success("A cat."), .success("Black."), .success("A dog.")])
        let windows = windows(answers)
        windows.describe(try item())
        await windows.session.settle()
        windows.showFollowUp()
        windows.question.stringValue = "Colour?"
        windows.sendQuestion()
        await windows.session.settle()
        windows.describe(try item())
        await windows.session.settle()
        XCTAssertFalse(windows.followUpWindow.isVisible)
        XCTAssertEqual(windows.answers.string, "")
        XCTAssertEqual(answers.asked.last?.messages.count, 1)
    }

    func testUnclearPicture() async throws {
        let windows = windows(Answers([.success("Couldn't make this out: it is blank.")]))
        windows.describe(try item())
        await windows.session.settle()
        XCTAssertEqual(windows.descriptionStatus.stringValue, "Couldn't recognize the picture.")
    }

    /// VoiceOver's commands use Control with Option, so no window shortcut may use either.
    func testShortcutsStayClearOfScreenReaders() {
        let windows = windows(Answers([]))
        for shortcut in windows.descriptionWindow.shortcuts + windows.followUpWindow.shortcuts {
            XCTAssertTrue(shortcut.modifiers.isDisjoint(with: [.control, .option]))
            XCTAssertTrue(shortcut.modifiers.contains(.command) || shortcut.key == "\u{1b}")
        }
    }

    func testEveryTextAreaHasANameAndThereAreNoButtonsToClick() {
        let windows = windows(Answers([]))
        XCTAssertEqual(windows.question.accessibilityLabel(), "Follow-up question")
        XCTAssertEqual(windows.descriptionText.accessibilityLabel(), "Description")
        XCTAssertEqual(windows.answers.accessibilityLabel(), "Questions and answers")
        XCTAssertTrue(windows.question.nextKeyView === windows.answers)
        XCTAssertTrue(windows.answers.nextKeyView === windows.question)
    }

    func testLargePicturesAreShrunk() throws {
        let picture = try XCTUnwrap(ItemPicture(imageData: Self.png(width: 4000, height: 1000)))
        let image = try XCTUnwrap(NSBitmapImageRep(data: picture.data))
        XCTAssertEqual(image.pixelsWide, 1568)
        XCTAssertNil(ItemPicture(imageData: Data("not a picture".utf8)))
    }

    func testTheItemsOutline() throws {
        let area = try XCTUnwrap(ItemReader.area(fromEdges: [606, 279, 906, 439]))
        XCTAssertEqual(area, CGRect(x: 606, y: 279, width: 300, height: 160))
        // A display to the left has negative positions.
        XCTAssertEqual(ItemReader.area(fromEdges: [-1900, -90, -1800, -40])?.origin, CGPoint(x: -1900, y: -90))
    }

    func testTheItemsWindowIsFoundUnderACurtain() {
        let screen = CGRect(x: 0, y: 0, width: 1500, height: 900)
        let curtain = ScreenWindow(id: 1, owner: 10, ownerName: "VoiceOver", frame: screen, layer: 2997)
        let hidden = ScreenWindow(id: 2, owner: 11, ownerName: "Overlay", frame: screen, isVisible: false)
        let other = ScreenWindow(id: 3, owner: 12, ownerName: "TurnOver", frame: screen, layer: 1000)
        let ours = ScreenWindow(id: 4, owner: 99, ownerName: "EazyDesc", frame: screen)
        let floating = ScreenWindow(id: 5, owner: 13, ownerName: "Chat", frame: screen)
        let mail = ScreenWindow(id: 6, owner: 20, ownerName: "Mail", frame: CGRect(x: 100, y: 100, width: 800, height: 600))
        let all = [curtain, hidden, other, ours, floating, mail]
        let area = CGRect(x: 200, y: 200, width: 100, height: 50)
        XCTAssertEqual(ItemReader.window(holding: area, in: all, front: 20, own: 99), mail)
        XCTAssertEqual(ItemReader.window(holding: area, in: all, front: nil, own: 99), floating)
        XCTAssertNil(ItemReader.window(holding: CGRect(x: 3000, y: 0, width: 50, height: 50), in: all, front: 20, own: 99))
    }

    func testTheItemIsCutOutOfItsWindow() {
        let window = CGRect(x: 100, y: 100, width: 800, height: 600)
        let picture = CGSize(width: 1600, height: 1200)
        XCTAssertEqual(ItemReader.crop(CGRect(x: 200, y: 150, width: 300, height: 160), window: window, picture: picture),
                       CGRect(x: 200, y: 100, width: 600, height: 320))
        // Only what is inside the window is kept.
        XCTAssertEqual(ItemReader.crop(CGRect(x: 850, y: 650, width: 300, height: 160), window: window, picture: picture),
                       CGRect(x: 1500, y: 1100, width: 100, height: 100))
        XCTAssertNil(ItemReader.crop(CGRect(x: 2000, y: 0, width: 50, height: 50), window: window, picture: picture))
    }

    func testAnEmptyOutlineIsNotCaptured() {
        XCTAssertNil(ItemReader.area(fromEdges: [10, 10, 10, 10]))
        XCTAssertNil(ItemReader.area(fromEdges: [10, 10, 12, 200]))
        XCTAssertNil(ItemReader.area(fromEdges: [1, 2]))
    }

    func testABlackPictureIsRecognisedAsBlocked() throws {
        let black = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 320,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for x in 0..<600 { for y in 0..<320 { black.setColor(NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 1), atX: x, y: y) } }
        XCTAssertTrue(ItemReader.isBlack(try XCTUnwrap(black.representation(using: .png, properties: [:]))))
        // White words on black are not blank.
        for x in 200..<320 { for y in 100..<140 { black.setColor(NSColor(deviceRed: 1, green: 1, blue: 1, alpha: 1), atX: x, y: y) } }
        XCTAssertFalse(ItemReader.isBlack(try XCTUnwrap(black.representation(using: .png, properties: [:]))))
    }

    func testCopiedPictureIsUsedWithoutVoiceOver() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        XCTAssertThrowsError(try ItemReader.fromClipboard(pasteboard))
        pasteboard.setData(Self.png(width: 8, height: 8), forType: .png)
        XCTAssertEqual(try ItemReader.fromClipboard(pasteboard).picture.mediaType, "image/png")
    }
}
