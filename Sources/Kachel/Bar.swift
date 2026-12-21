import AppKit
import KachelCore

/// A second menu bar along the bottom of every screen, just above the Dock.
/// Same height, font and translucency as the real one at the top.
///
///   1  2  3  5   Tall   Safari — Apple           ↓1.2 MB/s ↑40 KB/s  ▣ 12%  ▤ 9.1 GB  Sat 14 Nov  16:43
///
/// Which widgets appear, and in what order, comes from `bar.left` / `bar.right`.
/// Click a workspace to show it on that screen; right-click for the menu.
final class Bar {
    /// The three things you want to know about a workspace, independently.
    struct Tag: Hashable {
        var name: String
        var active = false        // the workspace you're in (focused screen)
        var visible = false       // shown on some screen
        var hasWindows = false
        var count = 0
        /// Its apps, once each, in the order of their windows (bar.workspaces.app-icons).
        var apps: [App] = []

        struct App: Hashable {
            var name: String
            /// Where the app is, for its icon; "demo:…" in pictures and tests.
            var path: String
        }
    }

    /// A window of the workspace on this screen, for the position, dots and tabs.
    struct Window {
        var id: UInt32
        var title: String
        var focused = false
    }

    struct Content {
        var tags: [Tag] = []
        var layout = ""
        /// For the layout's picture; nil while tiling is paused (the name says so).
        var layoutKind: LayoutKind?
        /// The display is taller than wide (two-pane's picture turns).
        var portrait = false
        var title = ""
        var isCurrentScreen = false
        var windows: [Window] = []
        var isFullLayout = false
    }

    var onClickWorkspace: ((_ screen: Int, _ workspace: Int) -> Void)?
    var onClickWindow: ((_ screen: Int, _ window: UInt32) -> Void)?
    var onToggleWidget: ((BarWidget) -> Void)?
    var onToggleMenuBarIcon: (() -> Void)?
    var menuBarIconShown = false
    /// Kachel's menu, asked for each time it opens.
    var menuActions: () -> [MenuBarItem.Entry] = { [] }

    let stats = Stats()
    let battery: Battery
    /// Dock badges, read every few seconds while the badges widget is shown.
    var badges: [DockBadges.Badge] = []
    private var badgeTimer: Timer?
    private var appIcons: [String: NSImage] = [:]
    /// Your own widgets (bar.widgets).
    let custom = CustomWidgetRunner()
    /// Screenshots use a fixed time; nil = now.
    var fixedNow: Date?
    private var panels: [BarPanel] = []
    private var screens: [Screen] = []
    private var appearanceTimer: Timer?
    private var clockTimer: Timer?
    private var statsTimer: Timer?
    private(set) var settings = BarSettings()
    private var dock: DockWatch?
    /// Your keyboard layouts and the one in use, for the keyboard widget.
    private(set) var keyboardLayouts: [InputSources.Source] = []
    private(set) var keyboardLayout: InputSources.Source?
    private var keyboardObservers: [NSObjectProtocol] = []
    /// Sound out and the microphone, for their widgets.
    private(set) var volume: Double?
    private(set) var soundMuted = false
    private(set) var micInUse = false
    private(set) var micMuted = false
    private var stopAudio: (() -> Void)?
    /// Free space on the startup disk, for the disk widget.
    private(set) var diskFree: Int64?
    private var diskTimer: Timer?
    private var diskObservers: [NSObjectProtocol] = []
    /// What a click on a widget opens.
    private(set) lazy var details = BarDetails(bar: self)

    /// - demo: a sample bar (settings preview, screenshots). It's redrawn and
    ///   thrown away all the time, so it watches nothing: no battery, timers or
    ///   notifications that would outlive it.
    private let isDemo: Bool

    init(demo: Bool = false) {
        isDemo = demo
        battery = Battery(watch: !demo)
        if demo { return }
        battery.onChange = { [weak self] in self?.redraw() }
        custom.onChange = { [weak self] in self?.redraw() }
        // Follow wallpaper, Space and light/dark changes, like the menu bar does.
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.desktop"), object: "BackgroundChanged",
                                                            queue: .main) { [weak self] _ in self?.updateAppearance() }
        DistributedNotificationCenter.default().addObserver(forName: .init("AppleInterfaceThemeChangedNotification"),
                                                            object: nil, queue: .main) { [weak self] _ in self?.updateAppearance() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.updateAppearance() }
        // Reduce Transparency, Increase Contrast (System Settings → Accessibility → Display).
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.updateAppearance() }
        // Dynamic wallpapers change over the day.
        appearanceTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            self?.updateAppearance()
        }
        // After sleep the clock is behind until its timer comes round.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.redraw() }
        // Time set by hand, or a new time zone: on the minute again.
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleClock()
                self?.redraw()
            }
        }
    }

    /// Whether a date pattern shows seconds ("HH:mm:ss"); quoted text aside.
    static func showsSeconds(_ pattern: String) -> Bool {
        pattern.split(separator: "'", omittingEmptySubsequences: false).enumerated()
            .contains { i, part in i % 2 == 0 && part.contains { $0 == "s" || $0 == "S" } }
    }

    /// The clock and date: once a minute, on the minute, unless they show
    /// seconds. Some slack lets macOS run timers together with other work
    /// instead of waking up just for them (here and for the other timers).
    private func scheduleClock() {
        clockTimer?.invalidate()
        clockTimer = nil
        guard settings.enabled, !isDemo, settings.shows(.clock) || settings.shows(.date) else { return }
        let seconds = (settings.shows(.clock) && Self.showsSeconds(settings.clockFormat))
            || (settings.shows(.date) && Self.showsSeconds(settings.dateFormat))
        let now = Date()
        let start = seconds ? now.addingTimeInterval(1)
            : Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60.05)
        let t = Timer(fire: start, interval: seconds ? 1 : 60, repeats: true) { [weak self] _ in self?.redraw() }
        t.tolerance = seconds ? 0.1 : 0.3
        RunLoop.main.add(t, forMode: .common)
        clockTimer = t
    }

    /// The bar's height: the configured one, or the top menu bar's.
    static func height(for s: BarSettings) -> CGFloat {
        if let h = s.height { return CGFloat(h) }
        if let p = NSScreen.screens.first {
            let menu = p.frame.maxY - p.visibleFrame.maxY      // 0 when the menu bar auto-hides
            if menu >= 20 { return menu }
        }
        return NSStatusBar.system.thickness
    }

    /// Create / move one panel per screen.
    func place(on screens: [Screen], settings: BarSettings) {
        self.settings = settings
        guard settings.enabled else {
            panels.forEach { $0.orderOut(nil) }
            panels.removeAll()
            statsTimer?.invalidate()
            clockTimer?.invalidate()
            dock = nil
            return
        }
        if settings.makeWayForDock, !isDemo {
            if dock == nil {
                let d = DockWatch()
                d.onChange = { [weak self] r in self?.makeWay(for: r) }
                d.start()
                dock = d
            }
        } else {
            dock = nil
        }
        while panels.count > screens.count { panels.removeLast().orderOut(nil) }
        while panels.count < screens.count { panels.append(BarPanel(bar: self, index: panels.count)) }
        let h = Bar.height(for: settings)
        self.screens = screens
        for (p, s) in zip(panels, screens) {
            let v = s.nsVisible
            p.setFrame(NSRect(x: v.minX, y: v.minY, width: v.width, height: h), display: true)
            p.orderFrontRegardless()
        }
        makeWay(for: dock?.shownOn)
        updateAppearance()

        // Dock badges and your widgets: only while they're in the bar.
        badgeTimer?.invalidate()
        badgeTimer = nil
        if settings.shows(.badges), !isDemo {
            readBadges()
            badgeTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.readBadges() }
            badgeTimer?.tolerance = 1
        }
        if !isDemo { custom.apply(settings.custom, shown: Set((settings.left + settings.right).map(\.rawValue))) }

        // Volume and the microphone: read now and whenever they change.
        if settings.shows(.sound) || settings.shows(.microphone), !isDemo {
            if stopAudio == nil { stopAudio = Audio.observe { [weak self] in self?.readAudio() } }
            readAudio()
        } else {
            stopAudio?()
            stopAudio = nil
        }
        // Disk space: every minute, and when a disk comes or goes.
        diskTimer?.invalidate()
        diskTimer = nil
        if settings.shows(.disk), !isDemo {
            readDisk()
            diskTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.readDisk() }
            diskTimer?.tolerance = 10
            if diskObservers.isEmpty {
                let nc = NSWorkspace.shared.notificationCenter
                diskObservers = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification].map {
                    nc.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in self?.readDisk(); self?.details.refresh() }
                }
            }
        }
        if !isDemo { KeepAwake.shared.onChange = { [weak self] in self?.redraw() } }

        // Keyboard layouts: read now and whenever you switch or add one.
        if settings.shows(.keyboard), !isDemo {
            if keyboardObservers.isEmpty {
                keyboardObservers = InputSources.observe { [weak self] in self?.readKeyboard() }
            }
            readKeyboard()
        } else if !keyboardObservers.isEmpty {
            keyboardObservers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
            keyboardObservers = []
        }

        statsTimer?.invalidate()
        let needStats = settings.shows(.cpu) || settings.shows(.memory) || settings.shows(.network)
        if needStats {
            sampleStats()
            statsTimer = Timer.scheduledTimer(withTimeInterval: settings.interval, repeats: true) { [weak self] _ in
                self?.sampleStats()
                self?.redraw()
            }
            statsTimer?.tolerance = settings.interval / 10
        }
        scheduleClock()
        redraw(force: true)
    }

    private func readBadges() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = DockBadges.read()
            DispatchQueue.main.async {
                guard let self, found != self.badges else { return }
                self.badges = found
                self.redraw()
            }
        }
    }

    /// An app's icon for the badges widget (cached).
    /// The app's icon as a small bitmap, made once. Drawing the icon macOS
    /// hands out renders it again from its full-size layers every time (on
    /// macOS 26 with the glass effect), ~100 MB of graphics memory for a
    /// moment on every redraw of the bar.
    func appIcon(_ b: DockBadges.Badge) -> NSImage? {
        guard let url = b.appURL else { return nil }
        if let i = appIcons[url.path] { return i }
        let i = Self.bitmap(NSWorkspace.shared.icon(forFile: url.path), points: 32)
        appIcons[url.path] = i
        return i
    }

    /// An app's icon by where it is, for the workspaces widget (cached, as above).
    func appIcon(path: String) -> NSImage? {
        if let i = appIcons[path] { return i }
        let source = path.hasPrefix("demo:") ? Screenshots.demoAppIcon(path) : NSWorkspace.shared.icon(forFile: path)
        guard let source else { return nil }
        let i = Self.bitmap(source, points: 32)
        appIcons[path] = i
        return i
    }

    static func bitmap(_ image: NSImage, points: CGFloat) -> NSImage {
        let px = Int(points * 2)                       // sharp on Retina
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return image }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))      // the context counts in pixels
        NSGraphicsContext.restoreGraphicsState()
        rep.size = NSSize(width: points, height: points)
        let out = NSImage(size: rep.size)
        out.addRepresentation(rep)
        return out
    }

    /// Fade out the bar on the screen the Dock slid up on, back in once it's gone.
    private func makeWay(for dockScreen: CGRect?) {
        for p in panels {
            let away = dockScreen.map { $0.contains(CGPoint(x: p.frame.midX, y: p.frame.midY)) } ?? false
            p.ignoresMouseEvents = away
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = Access.reduceMotion ? 0 : away ? 0.12 : 0.2
                p.animator().alphaValue = away ? 0 : 1
            }
        }
    }

    /// White text on dark wallpapers, black on light ones (per screen), unless
    /// the config forces one.
    func updateAppearance() {
        for (p, s) in zip(panels, screens) {
            let dark: Bool
            switch settings.appearance {
            case .light: dark = false
            case .dark: dark = true
            case .auto:
                // A frosted or solid bar follows light and dark mode, like the menu bar.
                if settings.background == .blur || Access.reduceTransparency {
                    dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                } else {
                    // The wallpaper behind the bar; if we can't read it (a
                    // protected folder), the colour macOS gives the menu bar,
                    // which follows the wallpaper too.
                    dark = s.ns.flatMap { Wallpaper.isDark(behind: p.frame, on: $0) }
                        ?? MenuBarLook.shared.isDark { [weak self] in self?.updateAppearance() }
                        ?? (NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
                }
            }
            let look = Bar.look(background: settings.background, dark: dark,
                                reduceTransparency: Access.reduceTransparency, increaseContrast: Access.increaseContrast)
            p.appearance = NSAppearance(named: look.appearance)
            p.setFill(look.fill)
            p.view.transparent = look.fill == .none
            p.view.needsDisplay = true
        }
    }

    /// What VoiceOver says for a workspace in the bar.
    static func spoken(_ t: Tag) -> String {
        var s = "Workspace \(t.name)"
        if t.active { s += ", current" } else if t.visible { s += ", on another display" }
        if t.count > 0 { s += t.count == 1 ? ", 1 window" : ", \(t.count) windows" }
        else { s += t.hasWindows ? ", has windows" : ", empty" }
        if !t.apps.isEmpty { s += ": " + t.apps.map(\.name).joined(separator: ", ") }
        return s
    }

    /// How the bar looks, given your settings and macOS's accessibility settings.
    struct Look: Equatable {
        enum Fill { case none, blur, solid }
        var appearance: NSAppearance.Name
        var fill: Fill
    }

    /// Reduce Transparency makes the bar solid, as it does the menu bar;
    /// Increase Contrast uses macOS's high-contrast colours (darker text,
    /// stronger separators).
    static func look(background: BarSettings.Background, dark: Bool,
                     reduceTransparency: Bool, increaseContrast: Bool) -> Look {
        let name: NSAppearance.Name = increaseContrast
            ? (dark ? .accessibilityHighContrastDarkAqua : .accessibilityHighContrastAqua)
            : (dark ? .darkAqua : .aqua)
        let fill: Look.Fill = reduceTransparency ? .solid : background == .blur ? .blur : .none
        return Look(appearance: name, fill: fill)
    }

    private func sampleStats() {
        stats.sample(cpu: settings.shows(.cpu), memory: settings.shows(.memory), network: settings.shows(.network))
    }

    /// The workspace whose pill is under `p` (top-left origin, like the
    /// pointer), in whichever display's bar it is.
    func workspace(at p: CGPoint) -> Int? {
        guard let primary = NSScreen.screens.first else { return nil }
        let cocoa = NSPoint(x: p.x, y: primary.frame.height - p.y)
        for panel in panels where panel.isVisible && panel.frame.contains(cocoa) {
            let local = NSPoint(x: cocoa.x - panel.frame.minX, y: cocoa.y - panel.frame.minY)
            return panel.view.workspace(at: local)
        }
        return nil
    }

    /// While a window is dragged over a workspace in the bar: that workspace
    /// lights up, in the bar under the pointer. nil when it's gone.
    /// `dragging`: a window is held, so every workspace shows as a place to drop it.
    func highlightDrop(_ workspace: Int?, at p: CGPoint, dragging: Bool) {
        let cocoa = NSPoint(x: p.x, y: (NSScreen.screens.first?.frame.height ?? 0) - p.y)
        for panel in panels {
            panel.view.dragging = dragging
            panel.view.dropWorkspace = workspace != nil && panel.frame.contains(cocoa) ? workspace : nil
        }
    }

    func update(_ contents: [Content], warning: String?) {
        for (p, c) in zip(panels, contents) {
            p.view.content = c
            p.view.warning = warning
        }
        redraw()
    }

    /// For the bar menu: where display `i`'s bar is and how it looks; nil
    /// when it has none.
    func menuHost(_ i: Int) -> BarMenu.Host? {
        guard i < panels.count, panels[i].isVisible else { return nil }
        let p = panels[i]
        return BarMenu.Host(frame: p.frame, appearance: p.appearance, fill: p.fill,
                            fontSize: CGFloat(settings.fontSize)) { [weak p] hide in p?.view.isHidden = hide }
    }

    /// Draw again, but only the bars whose text, icons or colours changed:
    /// the clock and the stats ask every second, and drawing is most of what
    /// Kachel does while you work. `force` after settings or position changes.
    private func redraw(force: Bool = false) { panels.forEach { $0.view.redrawIfChanged(force: force) } }

    fileprivate func showMenu(for event: NSEvent, in view: NSView) {
        let target = MenuTarget.shared
        target.actions = []
        let menu = NSMenu()
        menu.appearance = NSApp.effectiveAppearance           // the system's, not the bar's

        let show = NSMenu()
        for w in BarWidget.allCases {
            let mi = NSMenuItem(title: w.menuTitle, action: #selector(MenuTarget.fire(_:)), keyEquivalent: "")
            mi.state = settings.shows(w) ? .on : .off
            mi.tag = target.add { [weak self] in self?.onToggleWidget?(w) }
            mi.target = target
            show.addItem(mi)
        }
        show.addItem(.separator())
        let icon = NSMenuItem(title: "Icon in Top Menu Bar", action: #selector(MenuTarget.fire(_:)), keyEquivalent: "")
        icon.state = menuBarIconShown ? .on : .off
        icon.tag = target.add { [weak self] in self?.onToggleMenuBarIcon?() }
        icon.target = target
        show.addItem(icon)
        let showItem = NSMenuItem(title: "Show in Bar", action: nil, keyEquivalent: "")
        showItem.submenu = show
        menu.addItem(showItem)
        menu.addItem(.separator())

        for item in menuActions() {
            if item.title == "-" { menu.addItem(.separator()); continue }
            let mi = NSMenuItem(title: item.title, action: #selector(MenuTarget.fire(_:)), keyEquivalent: "")
            mi.state = item.checked ? .on : .off
            mi.tag = target.add(item.action)
            mi.target = target
            menu.addItem(mi)
        }
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }
}

extension BarWidget {
    var menuTitle: String {
        switch self {
        case .workspaces: return "Workspaces"
        case .layout: return "Layout"
        case .title: return "Window Title"
        case .cpu: return "CPU"
        case .memory: return "Memory"
        case .network: return "Network"
        case .date: return "Date"
        case .clock: return "Clock"
        case .battery: return "Battery"
        case .badges: return "App Badges"
        case .keyboard: return "Keyboard Layout"
        case .sound: return "Sound"
        case .disk: return "Disk"
        case .keepAwake: return "Keep Awake"
        case .microphone: return "Microphone"
        default: return rawValue          // one of yours (bar.widgets)
        }
    }
}

private final class MenuTarget: NSObject {
    static let shared = MenuTarget()
    var actions: [() -> Void] = []
    func add(_ a: @escaping () -> Void) -> Int { actions.append(a); return actions.count - 1 }
    @objc func fire(_ sender: NSMenuItem) {
        if actions.indices.contains(sender.tag) { actions[sender.tag]() }
    }
}

private final class BarPanel: NSPanel {
    let view: BarView

    init(bar: Bar, index: Int) {
        view = BarView(bar: bar, index: index)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        isMovable = false
        acceptsMouseMovedEvents = true
        // On every Space, but like the menu bar not in Mission Control
        // (transient: Mission Control hides it) and not on a fullscreen
        // app's Space (no fullScreenAuxiliary).
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenNone]

        effect.material = .menu
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.autoresizingMask = [.width, .height]
        solid.autoresizingMask = [.width, .height]
        solid.isHidden = true
        view.autoresizingMask = [.width, .height]
        let root = NSView()
        root.addSubview(effect)
        root.addSubview(solid)
        root.addSubview(view)
        contentView = root
    }

    private let effect = NSVisualEffectView()
    private let solid = SolidView()

    private(set) var fill: Bar.Look.Fill = .none

    func setFill(_ fill: Bar.Look.Fill) {
        self.fill = fill
        effect.isHidden = fill != .blur
        solid.isHidden = fill != .solid
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        view.frame = contentView?.bounds ?? .zero
        effect.frame = contentView?.bounds ?? .zero
        solid.frame = contentView?.bounds ?? .zero
    }
}

/// The bar's background with Reduce Transparency: the colour of a window,
/// in light or dark as the panel's appearance says.
private final class SolidView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }
}

/// One clickable thing in the bar.
private struct Segment {
    enum Action { case workspace(Int), open(String), window(UInt32), url(String), shell(String), widget(BarWidget) }
    var parts: [(icon: String?, text: String)]
    var dots: (count: Int, focused: Int)? = nil  // one dot per window
    var tab: Bool? = nil                // a window tab; true = the focused one
    var tag: Bar.Tag? = nil             // workspaces only
    var color: NSColor = .labelColor
    /// An app's icon in front (badges).
    var appIcon: NSImage? = nil
    /// A workspace's app icons after its number, and how many more there are.
    var tagIcons: [NSImage] = []
    var moreApps = 0
    /// A layout's picture in front (the layout widget).
    var layoutIcon: (kind: LayoutKind, portrait: Bool)? = nil
    var bold = false
    /// In a thin rounded box, like the menu bar's keyboard layout ("CH").
    var boxed = false
    var flexible = false                // takes the leftover width (title, warnings)
    var action: Action? = nil
    /// What VoiceOver says for it, when the text alone doesn't say enough.
    var spoken: String? = nil
}

private final class BarView: NSView {
    unowned let bar: Bar
    let index: Int
    var content = Bar.Content()
    var warning: String?
    /// No background: give text a soft shadow so it reads on busy wallpapers.
    var transparent = true
    private var hits: [(rect: CGRect, action: Segment.Action)] = []
    var widgetRects: [(BarWidget, CGRect)] {
        hits.compactMap { if case .widget(let w) = $0.action { return (w, $0.rect) }; return nil }
    }
    private var hover: CGPoint?
    /// A dragged window would go here if you let go (see Bar.highlightDrop).
    var dropWorkspace: Int? {
        didSet { if dropWorkspace != oldValue { needsDisplay = true } }
    }
    /// A window is held: every workspace stands out, empty ones too.
    var dragging = false {
        didSet { if dragging != oldValue { needsDisplay = true } }
    }

    func workspace(at p: CGPoint) -> Int? {
        for h in hits where h.rect.contains(p) {
            if case .workspace(let i) = h.action { return i }
        }
        return nil
    }
    private let dateFmt = DateFormatter()
    /// What the last drawing showed (see redrawIfChanged).
    private var drawn: Int?

    init(bar: Bar, index: Int) {
        self.bar = bar
        self.index = index
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
                                       owner: self))
    }
    /// Everything that ends up on screen, as one number: equal means the same picture.
    private func shows(_ left: [Segment], _ right: [Segment]) -> Int {
        var h = Hasher()
        for (side, segs) in [left, right].enumerated() {
            h.combine(side)
            for seg in segs {
                h.combine(seg.parts.count)
                for p in seg.parts { h.combine(p.icon); h.combine(p.text) }
                h.combine(seg.dots?.count); h.combine(seg.dots?.focused)
                h.combine(seg.tab); h.combine(seg.tag)
                h.combine(seg.color)
                h.combine(seg.appIcon.map(ObjectIdentifier.init))
                for i in seg.tagIcons { h.combine(ObjectIdentifier(i)) }
                h.combine(seg.moreApps)
                h.combine(seg.layoutIcon?.kind); h.combine(seg.layoutIcon?.portrait)
                h.combine(seg.bold); h.combine(seg.boxed); h.combine(seg.flexible)
            }
        }
        h.combine(warning); h.combine(transparent)
        h.combine(bounds.width); h.combine(bounds.height)
        return h.finalize()
    }

    func redrawIfChanged(force: Bool) {
        if force || drawn == nil {
            needsDisplay = true
            return
        }
        let s = bar.settings
        if shows(segments(s.left), segments(s.right)) != drawn { needsDisplay = true }
    }

    override func mouseMoved(with event: NSEvent) { hover = convert(event.locationInWindow, from: nil); needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true }

    // MARK: building segments

    private func segments(_ widgets: [BarWidget]) -> [Segment] {
        let s = bar.settings
        var out: [Segment] = []
        let wins = content.windows
        let focusedAt = wins.firstIndex(where: \.focused)
        // Position, dots or tabs: on, with more than one window, and in Full if asked.
        let style: BarSettings.WindowsStyle = s.windows == .off || wins.count < 2
            || (s.windowsFullOnly && !content.isFullLayout) ? .off : s.windows
        for w in widgets {
            switch w {
            case .workspaces:
                for (i, t) in content.tags.enumerated()
                where !(s.hideEmptyWorkspaces && !t.hasWindows && !t.visible) {
                    var seg = Segment(parts: [(nil, t.name)], tag: t,
                                      color: t.hasWindows || t.visible ? .labelColor : .tertiaryLabelColor,
                                      bold: t.active, action: .workspace(i), spoken: Bar.spoken(t))
                    if s.workspaceAppIcons {
                        // Up to three, then "+2": the pills stay short.
                        seg.tagIcons = t.apps.prefix(Self.maxTagIcons).compactMap { bar.appIcon(path: $0.path) }
                        seg.moreApps = t.apps.count - min(t.apps.count, Self.maxTagIcons)
                    }
                    out.append(seg)
                }
            case .layout:
                let icon = s.layoutStyle == .icon ? content.layoutKind.map { ($0, content.portrait) } : nil
                var text = icon == nil ? content.layout : ""
                // Many windows don't fit as dots: the position says it shorter.
                if style == .position || (style == .dots && wins.count > 8) {
                    text += "\(text.isEmpty ? "" : " ")\((focusedAt ?? 0) + 1)/\(wins.count)"
                }
                var said = "Layout: \(content.layout)"
                if style != .off, let at = focusedAt { said += ", window \(at + 1) of \(wins.count)" }
                out.append(Segment(parts: [(nil, text)], color: .secondaryLabelColor, layoutIcon: icon, spoken: said))
            case .title:
                if let warning {
                    out.append(Segment(parts: [("exclamationmark.triangle.fill", warning)], color: .systemOrange, flexible: true,
                                       spoken: "Warning: \(warning)"))
                } else if style == .tabs {
                    for w in wins {
                        out.append(Segment(parts: [(nil, w.title)], tab: w.focused,
                                           color: w.focused ? .labelColor : .secondaryLabelColor,
                                           bold: w.focused && content.isCurrentScreen, flexible: true,
                                           action: .window(w.id), spoken: w.focused ? "\(w.title), focused" : w.title))
                    }
                } else {
                    if style == .dots, wins.count <= 8 {
                        out.append(Segment(parts: [], dots: (wins.count, focusedAt ?? -1),
                                           color: content.isCurrentScreen ? .labelColor : .secondaryLabelColor,
                                           spoken: focusedAt.map { "Window \($0 + 1) of \(wins.count)" } ?? "\(wins.count) windows"))
                    }
                    out.append(Segment(parts: [(nil, content.title)],
                                       color: content.isCurrentScreen ? .labelColor : .secondaryLabelColor,
                                       bold: content.isCurrentScreen, flexible: true))
                }
            case .cpu:
                let cpu = "\(Int((bar.stats.cpu * 100).rounded()))%"
                out.append(Segment(parts: [("cpu", cpu)], action: .widget(.cpu), spoken: "CPU \(cpu)"))
            case .memory:
                let mem = Stats.gigabytes(bar.stats.memoryUsed)
                out.append(Segment(parts: [("memorychip", mem)], action: .widget(.memory),
                                   spoken: "Memory used: \(mem)"))
            case .network:
                let down = Stats.rate(bar.stats.down), up = Stats.rate(bar.stats.up)
                out.append(Segment(parts: [("arrow.down", down), ("arrow.up", up)],
                                   action: .widget(.network),
                                   spoken: "Network: \(down) down, \(up) up"))
            case .battery:
                // No battery (iMac, Mac mini): nothing to show.
                guard let b = bar.battery.state else { continue }
                out.append(Segment(parts: [(Battery.symbol(b), s.batteryPercentage ? "\(b.percent)%" : "")],
                                   color: Battery.isLow(b) ? .systemRed : .labelColor,
                                   action: .widget(.battery),
                                   spoken: "Battery \(b.percent)%\(b.charging ? ", charging" : b.onPower ? ", on power" : "")"))
            case .date:
                dateFmt.dateFormat = s.dateFormat
                out.append(Segment(parts: [(nil, dateFmt.string(from: bar.fixedNow ?? Date()))], action: .widget(.date)))
            case .clock:
                dateFmt.dateFormat = s.clockFormat
                out.append(Segment(parts: [(nil, dateFmt.string(from: bar.fixedNow ?? Date()))], action: .widget(.clock)))
            case .disk:
                guard let free = bar.diskFree else { continue }
                out.append(Segment(parts: [("internaldrive", Disks.size(free))], action: .widget(.disk),
                                   spoken: "Disk: \(Disks.size(free)) free"))
            case .sound:
                guard let v = bar.volume else { continue }
                let icon = bar.soundMuted || v < 0.01 ? "speaker.slash.fill"
                    : v < 0.34 ? "speaker.wave.1.fill" : v < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
                out.append(Segment(parts: [(icon, "")], action: .widget(.sound),
                                   spoken: bar.soundMuted ? "Sound: muted" : "Sound: \(Int((v * 100).rounded()))%"))
            case .microphone:
                // Like the orange dot: only while an app listens, or while it's muted.
                guard bar.micInUse || bar.micMuted else { continue }
                out.append(Segment(parts: [(bar.micMuted ? "mic.slash.fill" : "mic.fill", "")],
                                   color: bar.micMuted ? .labelColor : .systemOrange, action: .widget(.microphone),
                                   spoken: bar.micMuted ? "Microphone: muted. Press to turn it on" : "Microphone in use. Press to mute"))
            case .keepAwake:
                let k = KeepAwake.shared
                out.append(Segment(parts: [(k.isOn ? "cup.and.saucer.fill" : "cup.and.saucer", "")], action: .widget(.keepAwake),
                                   spoken: k.isOn ? "Keep Awake: on" : "Keep Awake: off"))
            case .keyboard:
                // Like the menu bar: only when there's more than one layout to switch to.
                guard bar.keyboardLayouts.count > 1, let cur = bar.keyboardLayout else { continue }
                let label = KeyboardLabel.short(id: cur.id, name: cur.name, among: bar.keyboardLayouts.map { ($0.id, $0.name) },
                                               labels: s.keyboardLabels)
                out.append(Segment(parts: [(nil, label)], bold: true, boxed: true, action: .widget(.keyboard),
                                   spoken: "Keyboard layout: \(cur.name)"))
            case .badges:
                // Nothing unread: nothing shown.
                for b in DockBadges.pick(bar.badges, apps: s.badgeApps) {
                    out.append(Segment(parts: [(nil, b.label)], appIcon: bar.appIcon(b),
                                       action: b.bundleID.map { .open($0) }, spoken: "\(b.name): \(b.label)"))
                }
            default:
                // One of yours: the first line its command printed (nothing until then).
                guard let def = s.custom[w.rawValue], let text = bar.custom.text[w.rawValue] else { continue }
                out.append(Segment(parts: [(def.icon, text)], action: def.click.map { .shell($0) }))
            }
        }
        // Without a title widget, problems still need to be visible.
        if warning != nil, !s.shows(.title), widgets == s.left {
            out.append(Segment(parts: [("exclamationmark.triangle.fill", warning!)], color: .systemOrange, flexible: true,
                               spoken: "Warning: \(warning!)"))
        }
        return out
    }

    // MARK: drawing

    private let pad: CGFloat = 7       // inside a segment, like a menu bar item
    private let iconGap: CGFloat = 4
    private let partGap: CGFloat = 8

    /// Made once per size and weight: building the font each time it's
    /// measured or drawn was a good part of every redraw.
    private var fonts: [String: NSFont] = [:]
    private var icons: [String: NSImage] = [:]

    /// The keyboard badge's letters: smaller than the bar's text, like the menu bar's.
    private var badgeFont: NSFont { .systemFont(ofSize: (CGFloat(bar.settings.fontSize) * 0.72).rounded(), weight: .semibold) }

    private func badgeSize(_ seg: Segment) -> CGSize {
        let t = (seg.parts.first?.text ?? "") as NSString
        let w = t.size(withAttributes: [.font: badgeFont]).width
        let fs = CGFloat(bar.settings.fontSize)
        return CGSize(width: ceil(max(w + 7, fs + 4)), height: (fs + 1).rounded())
    }

    private func font(_ bold: Bool) -> NSFont {
        let size = CGFloat(bar.settings.fontSize)
        let key = "\(size)\(bold)"
        if let f = fonts[key] { return f }
        let base = NSFont.menuBarFont(ofSize: size)
        // Tabular digits so numbers don't jiggle as they change.
        let desc = base.fontDescriptor.addingAttributes([
            .featureSettings: [[NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                                NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector]],
            .traits: [NSFontDescriptor.TraitKey.weight: bold ? NSFont.Weight.semibold : NSFont.Weight.regular],
        ])
        let f = NSFont(descriptor: desc, size: size) ?? base
        fonts[key] = f
        return f
    }

    private func icon(_ name: String, color: NSColor) -> NSImage? {
        let size = CGFloat(bar.settings.fontSize) - 1
        let key = "\(name) \(size) \(color)"
        if let i = icons[key] { return i }
        let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
            .applying(.init(paletteColors: [color]))
        let i = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
        if icons.count > 200 { icons.removeAll() }       // colours follow the wallpaper
        icons[key] = i
        return i
    }

    private var appIconSize: CGFloat { CGFloat(bar.settings.fontSize) + 3 }
    /// The layout's picture: a little wider than tall, like a display.
    private var layoutIconSize: CGSize {
        let h = (CGFloat(bar.settings.fontSize) * 0.95).rounded()
        return CGSize(width: (h * 1.45).rounded(), height: h)
    }

    /// Draws LayoutIcon's windows in `rect`: the master solid, the others
    /// lighter, the ones waiting behind lighter still.
    private func drawLayoutIcon(_ kind: LayoutKind, portrait: Bool, in rect: CGRect, color: NSColor) {
        let gap: CGFloat = 1.2
        // In a layer of its own: a window in front covers the ones behind it
        // (with a thin gap around it) instead of letting them show through.
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { ctx.endTransparencyLayer() }
        for cell in LayoutIcon.cells(kind, portrait: portrait) {
            // Unit square, y down → this rect, y up.
            let u = cell.rect
            let r = CGRect(x: rect.minX + u.minX * rect.width, y: rect.maxY - u.maxY * rect.height,
                           width: u.width * rect.width, height: u.height * rect.height)
                .insetBy(dx: gap / 2, dy: gap / 2)
            let alpha: CGFloat = cell.role == .master ? 1 : cell.role == .window ? 0.5 : 0.28
            ctx.setBlendMode(.clear)
            NSBezierPath(roundedRect: r.insetBy(dx: -gap / 2, dy: -gap / 2), xRadius: 2, yRadius: 2).fill()
            ctx.setBlendMode(.normal)
            color.withAlphaComponent(alpha).setFill()
            NSBezierPath(roundedRect: r, xRadius: 1.4, yRadius: 1.4).fill()
        }
    }

    static let maxTagIcons = 3
    private var tagIconSize: CGFloat { CGFloat(bar.settings.fontSize) + 2 }
    private let tagIconStep: CGFloat = 2       // between two icons
    private let tagIconGap: CGFloat = 5        // between the number and the first icon

    /// The width of a workspace's icons and "+2", with the gap before them.
    private func tagIconsWidth(_ seg: Segment) -> CGFloat {
        guard !seg.tagIcons.isEmpty else { return 0 }
        let n = CGFloat(seg.tagIcons.count)
        var w = tagIconGap + n * tagIconSize + (n - 1) * tagIconStep
        if seg.moreApps > 0 { w += tagIconStep + ("+\(seg.moreApps)" as NSString).size(withAttributes: [.font: countFont]).width }
        return w
    }

    private var dotSize: CGFloat { max(5, CGFloat(bar.settings.fontSize) * 0.45) }
    private var countFont: NSFont { NSFont.monospacedDigitSystemFont(ofSize: max(8, CGFloat(bar.settings.fontSize) * 0.65), weight: .medium) }

    private func countText(_ seg: Segment) -> String? {
        guard bar.settings.workspaceCounts, let t = seg.tag, t.count > 0 else { return nil }
        return "\(t.count)"
    }

    private func width(_ seg: Segment) -> CGFloat {
        if let d = seg.dots {
            return ceil(CGFloat(d.count) * dotSize + CGFloat(d.count - 1) * dotSize * 0.7) + 2 * pad
        }
        if seg.boxed { return ceil(badgeSize(seg).width) + 2 * pad }
        let f = font(seg.bold)
        var w: CGFloat = seg.appIcon == nil ? 0 : appIconSize + iconGap
        if seg.layoutIcon != nil { w += layoutIconSize.width + (seg.parts.allSatisfy(\.text.isEmpty) ? 0 : iconGap) }
        for (i, p) in seg.parts.enumerated() {
            if i > 0 { w += partGap }
            if let n = p.icon, let img = icon(n, color: seg.color) { w += img.size.width + (p.text.isEmpty ? 0 : iconGap) }
            w += (p.text as NSString).size(withAttributes: [.font: f]).width
        }
        if let c = countText(seg) { w += (c as NSString).size(withAttributes: [.font: countFont]).width + 1 }
        w += tagIconsWidth(seg)
        let total = ceil(w) + 2 * pad
        // Workspace pills are at least square, so 1…9 line up evenly.
        return seg.tag != nil ? max(total, bounds.height - 6) : total
    }

    private func draw(_ seg: Segment, in rect: CGRect) {
        let h = bounds.height
        let pill = NSRect(x: rect.minX, y: 3, width: rect.width, height: h - 6)
        let path = NSBezierPath(roundedRect: pill, xRadius: 5, yRadius: 5)
        let hovered = seg.action != nil && hover.map(pill.contains) == true

        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        var color = seg.color
        let dropHere: Bool
        if case .workspace(let i)? = seg.action, i == dropWorkspace { dropHere = true } else { dropHere = false }
        if dropHere {
            // A window dragged over it: a solid pill in the accent colour says
            // "drop here", as clearly on an empty workspace as on a busy one.
            NSColor.controlAccentColor.setFill(); path.fill()
            color = .white
        } else if dragging, seg.tag != nil, seg.tag?.active != true {
            // The other places it could go: a soft pill each, the number at full strength.
            NSColor.labelColor.withAlphaComponent(0.16).setFill(); path.fill()
            let ring = NSBezierPath(roundedRect: pill.insetBy(dx: 0.75, dy: 0.75), xRadius: 4.5, yRadius: 4.5)
            ring.lineWidth = 1
            NSColor.labelColor.withAlphaComponent(0.4).setStroke(); ring.stroke()
            color = .labelColor
        } else if let t = seg.tag, t.active {
            // Active: solid pill, text cut in the opposite color.
            NSColor.labelColor.withAlphaComponent(hovered ? 0.8 : 0.9).setFill(); path.fill()
            color = dark ? NSColor.black.withAlphaComponent(0.85) : .white
        } else if seg.tab == true {
            // The focused tab: a quiet raised pill, like a selected segment.
            NSColor.labelColor.withAlphaComponent(hovered ? 0.22 : 0.16).setFill(); path.fill()
        } else {
            if hovered { NSColor.labelColor.withAlphaComponent(0.12).setFill(); path.fill() }
            if seg.tag?.visible == true {
                let ring = NSBezierPath(roundedRect: pill.insetBy(dx: 0.75, dy: 0.75), xRadius: 4.5, yRadius: 4.5)
                ring.lineWidth = 1.5
                NSColor.labelColor.withAlphaComponent(0.55).setStroke(); ring.stroke()
            }
        }
        if let d = seg.dots {
            let size = dotSize, step = dotSize * 1.7
            var x = rect.minX + pad
            for i in 0..<d.count {
                let r = NSRect(x: x, y: (h - size) / 2, width: size, height: size)
                if i == d.focused {
                    color.setFill(); NSBezierPath(ovalIn: r).fill()
                } else {
                    let o = NSBezierPath(ovalIn: r.insetBy(dx: 0.6, dy: 0.6))
                    o.lineWidth = 1.2
                    color.withAlphaComponent(0.7).setStroke(); o.stroke()
                }
                x += step
            }
            return
        }
        if seg.tag?.hasWindows == true, countText(seg) == nil, seg.tagIcons.isEmpty {
            // One dot = has windows, like a running app in the Dock.
            let d: CGFloat = 3.5
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: pill.midX - d / 2, y: pill.minY + 2.5, width: d, height: d)).fill()
        }
        // Workspace numbers sit a little higher to leave room for the dot
        // (not beside icons, which stand in for it).
        let lift: CGFloat = seg.tag != nil && seg.tagIcons.isEmpty ? 1.5 : 0

        let f = font(seg.bold)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color, .paragraphStyle: style]
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if transparent, seg.tag?.active != true, !dropHere {
            let shadow = NSShadow()
            shadow.shadowColor = (dark ? NSColor.black : NSColor.white).withAlphaComponent(0.35)
            shadow.shadowBlurRadius = 3
            shadow.shadowOffset = .zero
            shadow.set()
        }
        var x = rect.minX + pad
        if seg.tag != nil, let t = seg.parts.first?.text {
            let textW = (t as NSString).size(withAttributes: attrs).width
            let icons = tagIconsWidth(seg)
            if let c = countText(seg) {
                // The number and its window count, centred together; the count
                // sits up and to the right, like a superscript.
                let cAttrs: [NSAttributedString.Key: Any] = [.font: countFont, .foregroundColor: color.withAlphaComponent(0.75)]
                let cSize = (c as NSString).size(withAttributes: cAttrs)
                x = rect.midX - (textW + 1 + cSize.width + icons) / 2
                (c as NSString).draw(at: NSPoint(x: x + textW + 1, y: h / 2 - 1), withAttributes: cAttrs)
                if icons > 0 { drawTagIcons(seg, from: x + textW + 1 + cSize.width, color: color) }
            } else {
                x = rect.midX - (textW + icons) / 2
                if icons > 0 { drawTagIcons(seg, from: x + textW, color: color) }
            }
        }
        let maxX = rect.maxX - pad
        if seg.boxed, let t = seg.parts.first?.text {
            // A thin outline with small letters inside, like the menu bar's "CH".
            let size = badgeSize(seg)
            let box = NSRect(x: rect.midX - size.width / 2, y: ((h - size.height) / 2).rounded(), width: size.width, height: size.height)
            let outline = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            outline.lineWidth = 1
            color.withAlphaComponent(0.8).setStroke()
            outline.stroke()
            let bAttrs: [NSAttributedString.Key: Any] = [.font: badgeFont, .foregroundColor: color]
            let ts = (t as NSString).size(withAttributes: bAttrs)
            (t as NSString).draw(at: NSPoint(x: box.midX - ts.width / 2, y: (box.midY - ts.height / 2).rounded()), withAttributes: bAttrs)
            return
        }
        if let img = seg.appIcon {
            img.draw(in: NSRect(x: x, y: (h - appIconSize) / 2, width: appIconSize, height: appIconSize))
            x += appIconSize + iconGap
        }
        if let l = seg.layoutIcon {
            let size = layoutIconSize
            drawLayoutIcon(l.kind, portrait: l.portrait, in: CGRect(x: x, y: ((h - size.height) / 2).rounded(), width: size.width, height: size.height),
                           color: color)
            x += size.width + (seg.parts.allSatisfy(\.text.isEmpty) ? 0 : iconGap)
        }
        for (i, p) in seg.parts.enumerated() {
            if i > 0 { x += partGap }
            if let n = p.icon, let img = icon(n, color: color) {
                img.draw(in: NSRect(x: x, y: (h - img.size.height) / 2, width: img.size.width, height: img.size.height))
                x += img.size.width + (p.text.isEmpty ? 0 : iconGap)
            }
            let size = (p.text as NSString).size(withAttributes: attrs)
            let w = max(0, min(size.width, maxX - x))
            (p.text as NSString).draw(with: NSRect(x: x, y: (h - size.height) / 2 + lift, width: w, height: size.height),
                                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
            x += w
        }
    }

    /// A workspace's app icons, from `x` on: in full colour where you are,
    /// faded elsewhere, like the numbers of workspaces you aren't on.
    private func drawTagIcons(_ seg: Segment, from x: CGFloat, color: NSColor) {
        let h = bounds.height, size = tagIconSize
        let fraction: CGFloat = seg.tag?.active == true ? 1 : 0.5
        var x = x + tagIconGap
        for img in seg.tagIcons {
            img.draw(in: NSRect(x: x, y: ((h - size) / 2).rounded(), width: size, height: size),
                     from: .zero, operation: .sourceOver, fraction: fraction)
            x += size + tagIconStep
        }
        guard seg.moreApps > 0 else { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: countFont, .foregroundColor: color.withAlphaComponent(0.75)]
        let more = "+\(seg.moreApps)" as NSString
        more.draw(at: NSPoint(x: x, y: ((h - more.size(withAttributes: attrs).height) / 2).rounded()), withAttributes: attrs)
    }

    override func draw(_ dirtyRect: NSRect) {
        hits = []
        shown = []
        let s = bar.settings
        let left = segments(s.left), right = segments(s.right)
        drawn = shows(left, right)
        let edge: CGFloat = 6
        let gap: CGFloat = 2

        // Right block, laid out from the right edge.
        var rightRects: [CGRect] = []
        var rx = bounds.width - edge
        for seg in right.reversed() {
            let w = seg.flexible ? 0 : width(seg)
            rx -= w
            rightRects.insert(CGRect(x: rx, y: 0, width: w, height: bounds.height), at: 0)
            rx -= gap
        }

        // Left block; a flexible segment gets whatever is left before the right block.
        let fixed = left.filter { !$0.flexible }.reduce(CGFloat(0)) { $0 + width($1) + gap }
        let flexCount = CGFloat(left.filter(\.flexible).count)
        let room = max(0, rx - edge - 12 - fixed)
        var lx = edge
        for seg in left {
            let w = seg.flexible ? min(width(seg), room / max(1, flexCount)) : width(seg)
            let r = CGRect(x: lx, y: 0, width: w, height: bounds.height)
            if w > 2 * pad { draw(seg, in: r); shown.append((r, seg)) }
            if let a = seg.action { hits.append((r, a)) }
            lx += w + gap
            // A little more room between widget groups than between workspaces.
            if seg.tag == nil { lx += 6 }
        }
        for (seg, r) in zip(right, rightRects) where r.minX >= lx {
            draw(seg, in: r)
            shown.append((r, seg))
            if let a = seg.action { hits.append((r, a)) }
        }
        if Access.voiceOver { NSAccessibility.post(element: self, notification: .layoutChanged) }
    }

    // MARK: VoiceOver

    /// What the last drawing showed, for VoiceOver: the bar is one drawing,
    /// so each workspace, widget and window tab becomes an element of its own.
    private var shown: [(rect: CGRect, seg: Segment)] = []

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Kachel bar" }
    override func accessibilityChildren() -> [Any]? {
        shown.map { item in
            let e = BarElement()
            let text = item.seg.parts.map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
            e.setAccessibilityLabel(item.seg.spoken ?? text)
            e.setAccessibilityParent(self)
            e.setAccessibilityFrameInParentSpace(item.rect)
            if let action = item.seg.action {
                e.setAccessibilityRole(.button)
                e.press = { [weak self] in self?.activate(action, at: item.rect) }
            } else {
                e.setAccessibilityRole(.staticText)
            }
            if item.seg.tag?.active == true || item.seg.tab == true { e.setAccessibilitySelected(true) }
            return e
        }
    }

    /// For tests: what VoiceOver hears, in order, and whether it's a button.
    var spokenItems: [(label: String, button: Bool)] {
        (accessibilityChildren() as? [BarElement] ?? []).map { ($0.accessibilityLabel() ?? "", $0.press != nil) }
    }

    // MARK: clicks

    /// What the button went down on. A click acts when the button comes up
    /// (on the same thing), like a button: while it's still down, windows
    /// Kachel moves would look like windows you drag.
    private var pressed: (rect: CGRect, action: Segment.Action)?

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        pressed = hits.first(where: { $0.rect.contains(p) })
    }

    override func scrollWheel(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let hit = hits.first(where: { $0.rect.contains(p) }), case .widget(.sound) = hit.action else {
            super.scrollWheel(with: event); return
        }
        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 200 : event.scrollingDeltaY / 16
        if dy != 0 { bar.nudgeVolume(Double(dy) * (event.isDirectionInvertedFromDevice ? -1 : 1)) }
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        defer { pressed = nil }
        guard let hit = pressed, hit.rect.contains(p) else { return }
        activate(hit.action, at: hit.rect)
    }

    /// A click, or VoiceOver's press.
    /// `rect`: where it is in the bar, for the details to point at.
    fileprivate func activate(_ action: Segment.Action, at rect: CGRect) {
        switch action {
        case .widget(let w):
            bar.showDetails(w, at: rect, in: self)
        case .workspace(let i):
            Log.info("bar click: workspace \(i + 1) on screen \(index)")
            bar.onClickWorkspace?(index, i)
        case .window(let id):
            bar.onClickWindow?(index, id)
        case .url(let s):
            if let u = URL(string: s) { NSWorkspace.shared.open(u) }
        case .shell(let command):
            CustomWidgetRunner.click(command)
        case .open(let bundleID):
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                NSWorkspace.shared.openApplication(at: url, configuration: .init())
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        bar.showMenu(for: event, in: self)
    }
}

private final class BarElement: NSAccessibilityElement {
    var press: (() -> Void)?
    override func accessibilityPerformPress() -> Bool {
        guard let press else { return false }
        press()
        return true
    }
}

/// Whether macOS draws the top menu bar with white text, which it decides from
/// the wallpaper. Read from an invisible, zero-width status item, so it needs
/// no access to the wallpaper file. Only created when it's needed.
final class MenuBarLook {
    static let shared = MenuBarLook()
    private var item: NSStatusItem?
    private var watch: NSKeyValueObservation?
    private var onChange: (() -> Void)?

    func isDark(onChange: @escaping () -> Void) -> Bool? {
        self.onChange = onChange
        if item == nil {
            let it = NSStatusBar.system.statusItem(withLength: 0)
            it.button?.title = ""
            item = it
            // The menu bar turns light or dark when the wallpaper changes.
            watch = it.button?.observe(\.effectiveAppearance) { [weak self] _, _ in
                DispatchQueue.main.async { self?.onChange?() }
            }
        }
        guard let look = item?.button?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) else { return nil }
        return look == .darkAqua
    }
}

/// Brightness of the wallpaper behind the bar, so the text can be white or
/// black like the menu bar's.
enum Wallpaper {
    private static var cache: [String: Bool] = [:]

    /// Folders macOS guards with a privacy prompt ("Kachel would like to
    /// access files in your Downloads folder"). A wallpaper picked from one of
    /// them isn't worth that: the bar follows light/dark mode instead.
    static func isProtected(_ url: URL) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let guarded = ["Desktop", "Documents", "Downloads", "Library/Mobile Documents"].map { home + "/" + $0 + "/" }
            + ["/Volumes/"]
        let path = url.standardizedFileURL.path
        return guarded.contains { path.hasPrefix($0) }
    }

    static func isDark(behind barFrame: NSRect, on screen: NSScreen) -> Bool? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen), !isProtected(url) else { return nil }
        let f = screen.frame
        // Bar position as a fraction of the screen, measured from the top (image rows).
        let top = (f.maxY - barFrame.maxY) / f.height
        let height = barFrame.height / f.height
        let key = "\(url.path)|\(top)|\(height)|\((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)"
        if let hit = cache[key] { return hit }

        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 512,
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary) else { return nil }

        // The wallpaper is scaled to fill the screen; crop the band behind the bar.
        let scale = max(f.width / CGFloat(img.width), f.height / CGFloat(img.height))
        let shownW = f.width / scale, shownH = f.height / scale
        let x0 = (CGFloat(img.width) - shownW) / 2, y0 = (CGFloat(img.height) - shownH) / 2
        let band = CGRect(x: x0, y: y0 + top * shownH, width: shownW, height: max(1, height * shownH)).integral
        guard let crop = img.cropping(to: band) else { return nil }

        var px = [UInt8](repeating: 0, count: 16 * 4)
        guard let ctx = CGContext(data: &px, width: 16, height: 1, bitsPerComponent: 8, bytesPerRow: 64,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 16, height: 1))
        var lum = 0.0
        for i in 0..<16 {
            let r = Double(px[i * 4]), g = Double(px[i * 4 + 1]), b = Double(px[i * 4 + 2])
            lum += (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255
        }
        lum /= 16
        let dark = lum < 0.6
        Log.info("wallpaper: brightness behind bar \(String(format: "%.2f", lum)) → \(dark ? "white" : "black") text")
        cache[key] = dark
        return dark
    }
}


extension Bar {
    private func readKeyboard() {
        let all = InputSources.enabled(), cur = InputSources.current()
        guard all != keyboardLayouts || cur != keyboardLayout else { return }
        keyboardLayouts = all
        keyboardLayout = cur
        redraw()
    }

    private func readDisk() {
        let free = Disks.startup()?.free
        guard free != diskFree else { return }
        diskFree = free
        redraw()
    }

    func readAudio() {
        let out = Audio.defaultOutput()
        let v = out.flatMap { Audio.volume($0) }
        let m = out.flatMap { Audio.muted($0) } ?? false
        let use = Audio.micInUse(), mm = MicMute.isMuted()
        guard v != volume || m != soundMuted || use != micInUse || mm != micMuted else { return }
        volume = v; soundMuted = m; micInUse = use; micMuted = mm
        redraw()
        details.refresh()
    }

    /// Scrolling over the sound widget: louder up, quieter down.
    func nudgeVolume(_ by: Double) {
        guard let out = Audio.defaultOutput(), Audio.canSetVolume(out) else { return }
        Audio.setVolume(out, (Audio.volume(out) ?? 0) + by)
        readAudio()
    }

    /// A click on a widget: menus for the keyboard and keep awake, mute for
    /// the microphone, the details popover for the others.
    func showDetails(_ w: BarWidget, at rect: CGRect, in view: NSView) {
        switch w {
        case .keyboard: break
        case .microphone:
            details.close()
            MicMute.toggle()
            readAudio()
            return
        case .keepAwake:
            details.close()
            keepAwakeMenu().popUp(positioning: nil, at: NSPoint(x: rect.minX, y: rect.minY - 4), in: view)
            return
        default:
            details.toggle(w, at: rect, in: view)
            return
        }
        details.close()
        let menu = NSMenu()
        menu.appearance = NSApp.effectiveAppearance           // the system's, not the bar's
        for src in keyboardLayouts {
            let item = NSMenuItem(title: src.name, action: #selector(KeyboardMenuTarget.pick(_:)), keyEquivalent: "")
            item.target = KeyboardMenuTarget.shared
            item.representedObject = src.id
            item.state = src.id == keyboardLayout?.id ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Open Keyboard Settings…", action: #selector(KeyboardMenuTarget.openSettings), keyEquivalent: "")
        settings.target = KeyboardMenuTarget.shared
        menu.addItem(settings)
        menu.popUp(positioning: nil, at: NSPoint(x: rect.minX, y: rect.minY - 4), in: view)
    }

    private func keepAwakeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.appearance = NSApp.effectiveAppearance
        let k = KeepAwake.shared
        let target = KeepAwakeMenuTarget.shared
        if k.isOn {
            let state = NSMenuItem(title: k.until.map { "Keeping awake until \($0.formatted(date: .omitted, time: .shortened))" }
                                   ?? "Keeping awake until you turn it off", action: nil, keyEquivalent: "")
            state.isEnabled = false
            menu.addItem(state)
            let off = NSMenuItem(title: "Turn Off", action: #selector(KeepAwakeMenuTarget.pick(_:)), keyEquivalent: "")
            off.target = target
            off.tag = -1
            menu.addItem(off)
            menu.addItem(.separator())
        }
        let header = NSMenuItem(title: k.isOn ? "Keep Awake Instead" : "Keep Awake", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        // Your times from bar.keep-awake.durations, then always "until off".
        let choices = settings.keepAwakeMinutes.map { ("For " + BarSettings.durationTitle($0), $0) } + [("Until I Turn It Off", 0)]
        for (title, minutes) in choices {
            let item = NSMenuItem(title: title, action: #selector(KeepAwakeMenuTarget.pick(_:)), keyEquivalent: "")
            item.target = target
            item.tag = minutes
            item.indentationLevel = 1
            menu.addItem(item)
        }
        return menu
    }

    /// For README screenshots (`Kachel --render-screenshots`): a bar view with
    /// made-up content, not attached to any screen.
    static func demoView(width: CGFloat, height: CGFloat, settings: BarSettings, content: Content,
                         now: Date, cpu: Double, memory: UInt64, down: Double, up: Double,
                         battery: Battery.State? = Battery.State(percent: 82, charging: false, onPower: false),
                         badges: [DockBadges.Badge] = [], custom: [String: String] = [:],
                         keyboard: [InputSources.Source] = [], micInUse: Bool = false) -> NSView {
        let bar = Bar(demo: true)
        bar.volume = 0.6
        bar.micInUse = micInUse
        bar.diskFree = 245_000_000_000
        bar.keyboardLayouts = keyboard
        bar.keyboardLayout = keyboard.first
        bar.badges = badges
        for (name, line) in custom { bar.custom.setDemo(name, line) }
        bar.battery.setDemo(battery)
        bar.settings = settings
        bar.fixedNow = now
        bar.stats.setDemo(cpu: cpu, memory: memory, down: down, up: up)
        let v = BarView(bar: bar, index: 0)
        v.frame = NSRect(x: 0, y: 0, width: width, height: height)
        v.content = content
        v.transparent = settings.background == .transparent
        objc_setAssociatedObject(v, &demoBarKey, bar, .OBJC_ASSOCIATION_RETAIN)   // BarView holds it unowned
        return v
    }
}
private var demoBarKey = 0

extension Bar {
    /// Where each built-in widget sits in a drawn demo bar, for the website.
    static func demoWidgetRects(_ v: NSView) -> [(BarWidget, CGRect)] {
        guard let b = v as? BarView else { return [] }
        return b.widgetRects
    }
}

final class KeepAwakeMenuTarget: NSObject {
    static let shared = KeepAwakeMenuTarget()
    @objc func pick(_ item: NSMenuItem) {
        switch item.tag {
        case -1: KeepAwake.shared.stop()
        case 0: KeepAwake.shared.start(for: nil)
        default: KeepAwake.shared.start(for: TimeInterval(item.tag * 60))
        }
    }
}

/// Menu items need an Objective-C target.
final class KeyboardMenuTarget: NSObject {
    static let shared = KeyboardMenuTarget()
    @objc func pick(_ item: NSMenuItem) {
        if let id = item.representedObject as? String { InputSources.select(id) }
    }
    @objc func openSettings() {
        if let u = URL(string: InputSources.settingsURL) { NSWorkspace.shared.open(u) }
    }
}

extension Bar {
    /// What VoiceOver hears in a bar view, in order, and which are buttons (tests).
    static func spokenItems(of view: NSView) -> [(label: String, button: Bool)] {
        (view as? BarView)?.spokenItems ?? []
    }
}
