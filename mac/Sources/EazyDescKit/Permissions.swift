import AppKit

/// Something macOS, VoiceOver or the user must allow. Only the user can change these,
/// so EazyDesc reports each one and opens the place where it is changed.
public enum Permission: CaseIterable {
    case controlVoiceOver, screenRecording, voiceOverScripting

    public var title: String {
        switch self {
        case .controlVoiceOver: return "Control VoiceOver"
        case .screenRecording: return "Screen and System Audio Recording"
        case .voiceOverScripting: return "AppleScript control of VoiceOver"
        }
    }

    @MainActor
    public func status() -> String {
        switch self {
        case .controlVoiceOver:
            switch Self.automationStatus(ask: false) {
            case noErr: return "Allowed"
            case OSStatus(errAEEventNotPermitted): return "Not allowed"
            case -1744: return "Not asked yet"
            default: return "Turn VoiceOver on to check"
            }
        case .screenRecording:
            return CGPreflightScreenCaptureAccess() ? "Allowed" : "Not allowed"
        case .voiceOverScripting:
            return FileManager.default.fileExists(atPath: "/private/var/db/Accessibility/.VoiceOverAppleScriptEnabled")
                ? "On" : "Off"
        }
    }

    /// Asks macOS where it can, then opens the settings so the user can change it.
    @MainActor
    public func change() {
        switch self {
        case .controlVoiceOver:
            if Self.automationStatus(ask: false) == -1744 {
                DispatchQueue.global().async { _ = Self.automationStatus(ask: true) }
            } else {
                Self.open("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
            }
        case .screenRecording:
            if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
            Self.open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        case .voiceOverScripting:
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: "/System/Library/CoreServices/VoiceOver.app/Contents/Resources/VoiceOver Utility.app"),
                configuration: NSWorkspace.OpenConfiguration())
        }
    }

    static func automationStatus(ask: Bool) -> OSStatus {
        let voiceOver = NSAppleEventDescriptor(bundleIdentifier: "com.apple.VoiceOver")
        guard let address = voiceOver.aeDesc else { return -1 }
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, ask)
    }

    private static func open(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }
}
