import AppKit

/// macOS's accessibility settings, in one place: System Settings →
/// Accessibility → Display (Reduce Motion, Reduce Transparency, Increase
/// Contrast) and VoiceOver.
enum Access {
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var reduceTransparency: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    static var increaseContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    static var voiceOver: Bool { NSWorkspace.shared.isVoiceOverEnabled }

    /// Says something with VoiceOver, if it's on: what changed that VoiceOver
    /// can't see by itself (a workspace switch moves windows, not focus).
    static func announce(_ text: String) {
        guard voiceOver, !text.isEmpty else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
