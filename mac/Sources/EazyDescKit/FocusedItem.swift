import AppKit
import EazyDescCore
import ScreenCaptureKit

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
            return "EazyDesc may not ask VoiceOver yet. In System Settings, open Privacy and Security, "
                + "Automation, and turn on VoiceOver under EazyDesc."
        case .scriptingOff(let reason):
            return "VoiceOver did not say where the item is. In VoiceOver Utility, General, turn on "
                + "Allow VoiceOver to be controlled with AppleScript. (\(reason))"
        case .noScreenAccess:
            return "EazyDesc may not see the screen yet. In System Settings, open Privacy and Security, "
                + "Screen and System Audio Recording, turn on EazyDesc, then quit and reopen EazyDesc."
        case .notOnScreen:
            return "That item is not visible on screen. Scroll it into view and try again."
        case .cannotRead:
            return "The picture of the item could not be taken."
        case .blank:
            return "The picture of that item came out black. If macOS is asking to let EazyDesc see "
                + "your screen, choose Allow, then try again."
        }
    }
}

/// A window on screen, as macOS lists it.
struct ScreenWindow: Equatable {
    var id: CGWindowID
    var owner: pid_t
    var ownerName: String
    /// Measured from the top left of the main display, as VoiceOver measures.
    var frame: CGRect
    var layer: Int = 0
    var isVisible: Bool = true

    /// Front to back.
    static func onScreen() -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard let id = entry[kCGWindowNumber as String] as? CGWindowID,
                  let owner = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            // A window that may not be shared is an overlay such as VoiceOver's.
            let visible = (entry[kCGWindowAlpha as String] as? Double ?? 1) > 0
                && (entry[kCGWindowSharingState as String] as? Int ?? 1) != 0
            return ScreenWindow(id: id, owner: owner,
                                ownerName: entry[kCGWindowOwnerName as String] as? String ?? "",
                                frame: frame, layer: entry[kCGWindowLayer as String] as? Int ?? 0, isVisible: visible)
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

    public static func current() async throws -> FocusedItem {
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
        let spoken = result.atIndex(2)?.stringValue ?? ""
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            throw ItemError.noScreenAccess
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let holder = window(holding: area, in: ScreenWindow.onScreen(), front: front) else {
            throw ItemError.notOnScreen
        }
        return FocusedItem(picture: try await capture(area, from: holder.id), spokenText: spoken)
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

    /// The window the item is in: the front app's window under its middle, or failing that the
    /// topmost one there. Screen curtains and VoiceOver's own overlays are passed over.
    static func window(holding area: CGRect, in windows: [ScreenWindow], front: pid_t?,
                       own: pid_t = ProcessInfo.processInfo.processIdentifier) -> ScreenWindow? {
        let middle = CGPoint(x: area.midX, y: area.midY)
        let candidates = windows.filter { window in
            window.frame.contains(middle) && window.isVisible && window.owner != own
                && !["VoiceOver", "Window Server"].contains(window.ownerName)
                && !(window.ownerName.hasPrefix("TurnOver") && window.layer > 0)
        }
        return candidates.first { $0.owner == front } ?? candidates.first
    }

    /// Where the item is in a picture of its window, or nil if hardly any of it is inside.
    static func crop(_ area: CGRect, window: CGRect, picture: CGSize) -> CGRect? {
        guard window.width > 0, window.height > 0 else { return nil }
        let across = picture.width / window.width, down = picture.height / window.height
        let part = CGRect(x: (area.minX - window.minX) * across, y: (area.minY - window.minY) * down,
                          width: area.width * across, height: area.height * down)
            .integral.intersection(CGRect(origin: .zero, size: picture))
        return part.width >= smallestSide && part.height >= smallestSide ? part : nil
    }

    /// Takes a picture of the item's own window, not of the screen, so a screen curtain or
    /// anything else lying on top does not end up in the picture.
    nonisolated private static func capture(_ area: CGRect, from id: CGWindowID) async throws -> ItemPicture {
        let image: CGImage
        let frame: CGRect
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let window = content.windows.first(where: { $0.windowID == id }) else { throw ItemError.cannotRead }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let settings = SCStreamConfiguration()
            settings.width = Int(window.frame.width * CGFloat(filter.pointPixelScale))
            settings.height = Int(window.frame.height * CGFloat(filter.pointPixelScale))
            settings.showsCursor = false
            settings.ignoreShadowsSingleWindow = true
            image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
            frame = window.frame
        } catch let error as SCStreamError where error.code == .userDeclined {
            throw ItemError.noScreenAccess
        } catch let error as ItemError {
            throw error
        } catch {
            throw ItemError.cannotRead
        }
        return try await picture(of: area, in: image, window: frame)
    }

    private static func picture(of area: CGRect, in image: CGImage, window: CGRect) throws -> ItemPicture {
        let size = CGSize(width: image.width, height: image.height)
        guard let part = crop(area, window: window, picture: size) else { throw ItemError.notOnScreen }
        guard let cut = image.cropping(to: part),
              let data = NSBitmapImageRep(cgImage: cut).representation(using: .png, properties: [:]),
              let picture = ItemPicture(imageData: data) else { throw ItemError.cannotRead }
        if isBlack(data) { throw ItemError.blank }
        return picture
    }

    /// macOS gives a black picture while it is still asking whether EazyDesc may see the screen.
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
