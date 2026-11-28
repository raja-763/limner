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
    case noScreenAccess
    case notOnScreen
    case cannotRead
    case blank

    public var errorDescription: String? {
        switch self {
        case .noPicture:
            return "Nothing to describe. Turn on VoiceOver and put its cursor on a message or picture, "
                + "or copy a picture first."
        case .notAllowed:
            return "Limner may not ask VoiceOver yet. In System Settings, open Privacy and Security, "
                + "Automation, and turn on VoiceOver under Limner."
        case .scriptingOff(let reason):
            return "VoiceOver did not say where the item is. In VoiceOver Utility, General, turn on "
                + "Allow VoiceOver to be controlled with AppleScript. (\(reason))"
        case .noScreenAccess:
            return "Limner may not see the screen yet. In System Settings, open Privacy and Security, "
                + "Screen and System Audio Recording, turn on Limner, then quit and reopen Limner."
        case .notOnScreen:
            return "That item is not visible on screen. Scroll it into view and try again."
        case .cannotRead:
            return "The picture of the item could not be taken."
        case .blank:
            return "The picture came out black. If macOS is asking to let Limner see your screen, "
                + "choose Allow, then try again."
        }
    }
}

/// Gets the item under the VoiceOver cursor, or the copied picture when VoiceOver is off.
@MainActor
public enum ItemReader {
    /// VoiceOver says where its cursor is. Its own screenshot command is not used: with two
    /// displays it can return every screen instead of the one item.
    private static let script = """
    tell application "VoiceOver"
        set spoken to ""
        try
            set spoken to (text under cursor of vo cursor) as text
        end try
        set area to bounds of vo cursor
    end tell
    return {area, spoken}
    """

    private static let smallestSide: CGFloat = 8

    public static func current() throws -> FocusedItem {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return try fromClipboard(.general) }
        var failure: NSDictionary?
        let result = NSAppleScript(source: script)?.executeAndReturnError(&failure)
        guard let result, failure == nil, let bounds = result.atIndex(1) else {
            let number = failure?[NSAppleScript.errorNumber] as? Int
            if number == -1743 { throw ItemError.notAllowed }
            throw ItemError.scriptingOff(failure?[NSAppleScript.errorMessage] as? String ?? "no answer")
        }
        let edges = (0..<bounds.numberOfItems).compactMap { bounds.atIndex($0 + 1)?.doubleValue }
        guard let area = area(fromEdges: edges) else { throw ItemError.notOnScreen }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            throw ItemError.noScreenAccess
        }
        return FocusedItem(picture: try capture(area), spokenText: result.atIndex(2)?.stringValue ?? "")
    }

    /// Asks for both permissions at startup, so their questions do not move the
    /// VoiceOver cursor away from the first item described.
    public static func askForPermissions() {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        DispatchQueue.global().async {
            let voiceOver = NSAppleEventDescriptor(bundleIdentifier: "com.apple.VoiceOver")
            if let address = voiceOver.aeDesc {
                _ = AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, true)
            }
        }
    }

    /// The rectangle VoiceOver reports as left, top, right and bottom, or nil if there is
    /// nothing there to see.
    static func area(fromEdges edges: [Double]) -> CGRect? {
        guard edges.count == 4 else { return nil }
        let width = edges[2] - edges[0], height = edges[3] - edges[1]
        guard width >= smallestSide, height >= smallestSide else { return nil }
        return CGRect(x: edges[0], y: edges[1], width: width, height: height)
    }

    /// The arguments that make the system's screenshot tool silently save only this area.
    static func captureArguments(_ area: CGRect, to file: URL) -> [String] {
        ["-x", "-t", "png",
         "-R\(Int(area.minX)),\(Int(area.minY)),\(Int(area.width)),\(Int(area.height))", file.path]
    }

    private static func capture(_ area: CGRect) throws -> ItemPicture {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("limner-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        tool.arguments = captureArguments(area, to: file)
        try tool.run()
        tool.waitUntilExit()
        guard tool.terminationStatus == 0, let data = try? Data(contentsOf: file),
              let picture = ItemPicture(imageData: data) else { throw ItemError.cannotRead }
        if isBlack(data) { throw ItemError.blank }
        return picture
    }

    /// macOS gives a black picture while it is still asking whether Limner may see the screen.
    static func isBlack(_ data: Data) -> Bool {
        guard let bitmap = NSBitmapImageRep(data: data)?.cgImage else { return false }
        // Shrunk to a small grid, anything visible still leaves a lighter square.
        let side = 64
        var pixels = [UInt8](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(bitmap, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn && pixels.allSatisfy { $0 < 3 }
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
