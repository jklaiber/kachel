import AppKit
import KachelCore

/// Where a dragged window would go if you let go now: a translucent box in
/// the accent colour over the window it would swap with, or over the display
/// it would move to. A workspace in the bar lights up instead (Bar.highlightDrop).
final class DropPreview {
    private let panel: NSPanel
    private let box = NSView()
    private var shown: (frame: NSRect, above: WindowID?, below: WindowID)?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .normal
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenNone]
        box.wantsLayer = true
        box.layer?.cornerRadius = 10
        box.layer?.borderWidth = 2
        panel.contentView = box
    }

    /// `frame` in AX coordinates (top-left origin). Just above `above` (the
    /// window it would swap with), or else just below the dragged window, so
    /// the window you hold always stays on top.
    func show(_ frame: CGRect, above: WindowID?, dragged: WindowID) {
        guard let primary = NSScreen.screens.first else { return }
        let cocoa = NSRect(x: frame.minX, y: primary.frame.height - frame.maxY, width: frame.width, height: frame.height)
        if let s = shown, s.frame == cocoa, s.above == above, s.below == dragged, panel.isVisible { return }
        shown = (cocoa, above, dragged)
        let accent = NSColor.controlAccentColor
        box.layer?.backgroundColor = accent.withAlphaComponent(Access.increaseContrast ? 0.35 : 0.2).cgColor
        box.layer?.borderColor = accent.withAlphaComponent(0.8).cgColor
        panel.setFrame(cocoa, display: false)
        if let above { panel.order(.above, relativeTo: Int(above)) } else { panel.order(.below, relativeTo: Int(dragged)) }
    }

    func hide() {
        guard shown != nil else { return }
        panel.orderOut(nil)
        shown = nil
    }
}
