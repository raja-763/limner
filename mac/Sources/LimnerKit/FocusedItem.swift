import AppKit
import LimnerCore

/// What the user wants described.
public struct FocusedItem {
    public var picture: ItemPicture
    public var spokenText: String

    public init(picture: ItemPicture, spokenText: String = "") {
        self.picture = picture
        self.spokenText = spokenText
    }
}

public enum ItemError: LocalizedError, Equatable {
    case noPicture
    case notAllowed
    case scriptingOff(String)
    case cannotRead

    public var errorDescription: String? {
        switch self {
        case .noPicture:
            return "Nothing to describe. Turn on VoiceOver and put its cursor on a message or picture, "
                + "or copy a picture first."
        case .notAllowed:
            return "Limner may not ask VoiceOver yet. In System Settings, open Privacy and Security, "
                + "Automation, and turn on VoiceOver under Limner."
        case .scriptingOff(let reason):
            return "VoiceOver did not hand over the item. In VoiceOver Utility, General, turn on "
                + "Allow VoiceOver to be controlled with AppleScript. (\(reason))"
        case .cannotRead:
            return "VoiceOver saved the picture but Limner could not open it. In System Settings, open "
                + "Privacy and Security, Files and Folders, and allow Limner to use the Desktop folder."
        }
    }
}

/// Gets the item under the VoiceOver cursor, or the copied picture when VoiceOver is off.
@MainActor
public enum ItemReader {
    /// VoiceOver takes the picture itself, so Limner needs no screen recording permission.
    private static let script = """
    tell application "VoiceOver"
        set spoken to ""
        try
            set spoken to (text under cursor of vo cursor) as text
        end try
        tell vo cursor to set shot to grab screenshot
    end tell
    return {shot as text, spoken}
    """

    public static func current() throws -> FocusedItem {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return try fromClipboard(.general) }
        var failure: NSDictionary?
        let result = NSAppleScript(source: script)?.executeAndReturnError(&failure)
        guard let result, failure == nil, let path = result.atIndex(1)?.stringValue else {
            let number = failure?[NSAppleScript.errorNumber] as? Int
            if number == -1743 { throw ItemError.notAllowed }
            throw ItemError.scriptingOff(failure?[NSAppleScript.errorMessage] as? String ?? "no answer")
        }
        return try take(screenshot: URL(fileURLWithPath: path), spokenText: result.atIndex(2)?.stringValue ?? "")
    }

    /// Reads VoiceOver's screenshot and removes it, so none pile up.
    static func take(screenshot: URL, spokenText: String) throws -> FocusedItem {
        guard let data = try? Data(contentsOf: screenshot) else { throw ItemError.cannotRead }
        if screenshot.lastPathComponent.hasPrefix("VoiceOverCursorScreenshot") {
            try? FileManager.default.removeItem(at: screenshot)
        }
        guard let picture = ItemPicture(imageData: data) else { throw ItemError.cannotRead }
        return FocusedItem(picture: picture, spokenText: spokenText)
    }

    static func fromClipboard(_ pasteboard: NSPasteboard) throws -> FocusedItem {
        // A copied picture file comes first: its clipboard picture would only be the file's icon.
        let files = pasteboard.readObjects(forClasses: [NSURL.self],
                                           options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if let file = files.first {
            if let data = try? Data(contentsOf: file), let picture = ItemPicture(imageData: data) {
                return FocusedItem(picture: picture)
            }
            throw ItemError.noPicture
        }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type), let picture = ItemPicture(imageData: data) {
                return FocusedItem(picture: picture)
            }
        }
        throw ItemError.noPicture
    }
}
