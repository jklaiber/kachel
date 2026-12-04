import AppKit
import KachelCore

/// Kachel's icon in the top menu bar: restart, reload, quit and friends.
/// `menubar-icon: workspace` shows the workspace you're in instead of the
/// stove, and its menu starts with every workspace and a Pause Tiling switch.
final class MenuBarItem: NSObject, NSMenuDelegate {
    struct Entry {
        var title: String
        /// Grey second line (macOS draws it under the title).
        var subtitle: String? = nil
        var checked = false
        var action: () -> Void = {}
        static let separator = Entry(title: "-")
    }

    /// What the icon says in the workspace style.
    struct Badge: Equatable {
        var workspace: String
        var paused = false
    }

    private var item: NSStatusItem?
    private var actions: [() -> Void] = []
    private(set) var style = KSettings.MenubarIconStyle.kachel
    private var badge = Badge(workspace: "1")
    /// Built fresh each time the menu opens.
    var entries: () -> [(title: String, action: () -> Void)] = { [] }
    /// Above `entries`, in the workspace style: the workspaces and Pause Tiling.
    var workspaceEntries: () -> [Entry] = { [] }

    func setVisible(_ visible: Bool, style: KSettings.MenubarIconStyle = .kachel) {
        if visible, item == nil {
            let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            it.button?.toolTip = "Kachel"
            let menu = NSMenu()
            menu.delegate = self
            it.menu = menu
            item = it
        } else if !visible, let it = item {
            NSStatusBar.system.removeStatusItem(it)
            item = nil
        }
        self.style = style
        drawIcon()
    }

    /// The workspace you're in, after every change; draws only when it's different.
    func show(_ b: Badge) {
        guard b != badge else { return }
        badge = b
        if style == .workspace { drawIcon() }
    }

    private func drawIcon() {
        guard let button = item?.button else { return }
        switch style {
        case .kachel:
            button.image = Self.stoveGlyph()
            button.setAccessibilityLabel("Kachel")
        case .workspace:
            button.image = Self.workspaceGlyph(badge.workspace, paused: badge.paused)
            button.setAccessibilityLabel("Kachel, workspace \(badge.workspace)\(badge.paused ? ", tiling paused" : "")")
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        actions = []
        var all: [Entry] = []
        if style == .workspace {
            let top = workspaceEntries()
            all += top
            if !top.isEmpty { all.append(.separator) }
        }
        all += entries().map { Entry(title: $0.title, action: $0.action) }
        for e in all {
            if e.title == "-" { menu.addItem(.separator()); continue }
            let mi = NSMenuItem(title: e.title, action: #selector(fire(_:)), keyEquivalent: "")
            mi.target = self
            mi.tag = actions.count
            mi.subtitle = e.subtitle
            mi.state = e.checked ? .on : .off
            actions.append(e.action)
            menu.addItem(mi)
        }
    }

    @objc private func fire(_ sender: NSMenuItem) {
        if actions.indices.contains(sender.tag) { actions[sender.tag]() }
    }
}

extension MenuBarItem {
    /// The app icon's tiled stove as a monochrome template image, so the menu
    /// bar tints it like its own icons (white on dark, black on light).
    static func stoveGlyph() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            // Cornice: a cap and a wider ledge.
            NSBezierPath(roundedRect: NSRect(x: 4.5, y: 1.5, width: 9, height: 1.5), xRadius: 0.75, yRadius: 0.75).fill()
            NSBezierPath(roundedRect: NSRect(x: 2.5, y: 2.75, width: 13, height: 2), xRadius: 0.8, yRadius: 0.8).fill()

            // Nine glazed tiles with thin joints, like the app icon. The
            // bottom-middle tile holds the fire door (cut out).
            let tile: CGFloat = 2.8, joint: CGFloat = 0.65
            let x0: CGFloat = 4.15, y0: CGFloat = 5.25
            let tiles = NSBezierPath()
            for row in 0..<3 {
                for col in 0..<3 {
                    let r = NSRect(x: x0 + CGFloat(col) * (tile + joint), y: y0 + CGFloat(row) * (tile + joint),
                                   width: tile, height: tile)
                    tiles.append(NSBezierPath(roundedRect: r, xRadius: 0.6, yRadius: 0.6))
                    if row == 2 && col == 1 {
                        let door = NSBezierPath()
                        let w: CGFloat = 1.5, cx = r.midX, bottom = r.maxY - 0.45
                        door.move(to: NSPoint(x: cx - w / 2, y: bottom))
                        door.line(to: NSPoint(x: cx - w / 2, y: r.minY + 0.5 + w / 2))
                        door.appendArc(withCenter: NSPoint(x: cx, y: r.minY + 0.5 + w / 2), radius: w / 2,
                                       startAngle: 180, endAngle: 0, clockwise: false)
                        door.line(to: NSPoint(x: cx + w / 2, y: bottom))
                        door.close()
                        tiles.append(door)
                    }
                }
            }
            tiles.windingRule = .evenOdd
            tiles.fill()

            // Plinth and feet.
            NSBezierPath(roundedRect: NSRect(x: 3, y: 15.2, width: 12, height: 1.3), xRadius: 0.65, yRadius: 0.65).fill()
            NSBezierPath(rect: NSRect(x: 4.5, y: 16.5, width: 1.8, height: 1)).fill()
            NSBezierPath(rect: NSRect(x: 11.7, y: 16.5, width: 1.8, height: 1)).fill()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Kachel"
        return img
    }

    /// The workspace's name in a rounded box, cut out like the bar's current
    /// workspace; just the outline while tiling is paused. A template image,
    /// so the menu bar tints it.
    static func workspaceGlyph(_ name: String, paused: Bool) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        let text = name as NSString
        let size = text.size(withAttributes: [.font: font])
        let h: CGFloat = 16
        let w = max(h + 2, ceil(size.width) + 10)
        let img = NSImage(size: NSSize(width: w, height: h), flipped: false) { rect in
            let box = rect.insetBy(dx: 0.75, dy: 0.75)
            let path = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
            let at = NSPoint(x: (w - size.width) / 2, y: (h - size.height) / 2 + 0.5)
            if paused {
                path.lineWidth = 1.5
                NSColor.black.setStroke(); path.stroke()
                text.draw(at: at, withAttributes: [.font: font, .foregroundColor: NSColor.black])
            } else {
                NSColor.black.setFill(); path.fill()
                // The text is a hole: the menu bar shows through it.
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                text.draw(at: at, withAttributes: [.font: font, .foregroundColor: NSColor.black])
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Workspace \(name)"
        return img
    }
}
