import AppKit
import ApplicationServices
import KachelCore

/// AX callback: just forwards to the manager.
let axCallback: AXObserverCallback = { _, element, notification, _ in
    WindowManager.shared.onAXEvent(notification as String, element: element)
}

/// How workspaces work here (same trick as AeroSpace):
/// macOS Spaces can't be driven reliably without disabling SIP, so we don't
/// use them. All windows live on one Space per display. Windows of hidden
/// workspaces are parked in a screen corner with only one pixel showing, and
/// moved back when their workspace is shown. That makes switching instant
/// and lets workspaces move freely between monitors, like in xmonad.
final class WindowManager {
    static let shared = WindowManager(system: AXWindowSystem(), clock: SystemClock(),
                                      store: FileStateStore(url: WindowManager.stateURL))

    /// macOS's windows, or a fake in tests.
    let system: WindowSystem
    /// Tests: no bar, border or overlays, and nothing written to disk (log,
    /// saved state, the watchdog's list).
    let headless: Bool
    /// The time, or a fake one in tests.
    let clock: Clock

    /// Saved state between runs.
    let store: StateStore

    init(system: WindowSystem, clock: Clock, store: StateStore, headless: Bool = false) {
        self.system = system
        self.clock = clock
        self.store = store
        self.headless = headless
    }

    var ss = StackSet(tags: Config.current.workspaces, screenCount: 1, ratio: Config.current.ratio)
    var windows: [WindowID: AppWindow] = [:]
    var screens: [Screen] = []
    var hidden: Set<WindowID> = [] { didSet { scheduleRecordParked() } }
    /// When apps moved their own tiled windows (see correctAppMove).
    var appMoves: [WindowID: [Date]] = [:]
    /// When and where each managed window was last seen, to recognise a
    /// native tab switch (one window of an app vanishes, another appears in
    /// its place).
    var lastSeen: [WindowID: (time: Date, frame: CGRect?)] = [:]
    /// toggle-tiling: windows stay where they are (workspaces still switch).
    var tilingPaused = false
    /// Windows we minimized because their workspace went out of sight (rules
    /// with `hide: minimize`, e.g. a Teams meeting, so the app shows its small
    /// window). Ones you minimized yourself aren't here and stay minimized.
    var minimizedByUs: [WindowID: (window: AppWindow, at: Date, wasFocused: Bool)] = [:] { didSet { scheduleRecordParked() } }
    var recordPending = false
    /// Tests: where the watchdog's list goes instead of the file.
    var recordParked: ((Watchdog.Parked) -> Void)?

    /// Tell the watchdog what's out of sight, once per run loop pass (windows
    /// coming back; parking writes at once, see `park`).
    func scheduleRecordParked() {
        guard !recordPending else { return }
        recordPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.recordPending = false
            self.recordParkedNow()
        }
    }

    /// Write the watchdog's list now.
    func recordParkedNow() {
        let entry = { (id: WindowID) in self.windows[id].map { Watchdog.Parked.Entry(pid: $0.pid, window: id) } }
        let state = Watchdog.Parked(parked: hidden.sorted().compactMap(entry),
                                    minimized: minimizedByUs.keys.sorted().compactMap(entry))
        if let recordParked { recordParked(state) } else if !headless { Watchdog.record(state) }
    }
    /// Restored by us; focus them again once they're back.
    var refocusWhenBack: Set<WindowID> = []
    /// Your last key press or click (not Kachel's own shortcuts).
    var lastUserInput = Date.distantPast
    /// The workspace you were on before the last switch, and when you left it
    /// (so macOS keeping an app of it in front doesn't drag you back).
    var shownWorkspace: Int?
    var leftWorkspace: (index: Int, at: Date)?
    /// The window macOS had in front when Kachel showed an empty workspace and
    /// focused it (macOS often leaves that window in front): while it stays
    /// so, it doesn't pull Kachel to its display (#16).
    var frontWhenEmpty: (window: WindowID, screen: Int, at: Date)?
    /// Setups with `remember`: how you left each one, by name (#24).
    var setupMemory: [String: SetupMemory] = [:]
    /// `log: verbose`: the border's last place, so only moves are logged.
    var lastBorderLog: String?
    /// The app holding secure input while it blocks one-sided shortcuts (#12).
    var secureInputHolder: String?
    /// The window focusCurrent last focused, so the log names each change once.
    var lastFocusedByUs: WindowID?
    /// When it changed: a shortcut of yours moved focus then.
    var lastFocusedByUsAt = Date.distantPast
    /// Floating window frames relative to their screen's visible origin, saved on hide.
    var floatRel: [WindowID: CGRect] = [:]
    /// workspace index -> screen it was on at the last render (to detect swaps).
    var lastScreen: [Int: Int] = [:]
    var refreshPending = false
    var ignoreFocusEventsUntil = Date.distantPast
    /// When a window last closed or an app quit. macOS then activates some
    /// other app on its own; that must not drag us to that app's workspace.
    var lastWindowGone = Date.distantPast
    /// Windows of apps that quit, to put back if the app comes back by itself.
    var appRestarts = AppRestarts()
    /// When the Mac last went to sleep or locked.
    var lastAway: Date?
    /// When you last came back from that.
    var lastBack: Date?
    /// Just back: windows found closed now closed while you were away.
    var justBack: Bool { lastBack.map { clock.now.timeIntervalSince($0) < 10 } ?? false }
    /// Windows just put on a workspace you aren't on (their app restarted, a
    /// project opened them): the app pushing itself to the front must not
    /// take you there.
    var placedQuietly: [WindowID: Date] = [:]
    /// Off in tests: a project only notes what it would open.
    var launchesApps = true
    /// Marked windows, by letter (mark / jump-to-mark).
    var marks: [String: WindowID] = [:]
    /// Apps a project just opened, and the workspace their windows go to.
    /// Windows a project waits for: of an app it started (all of them, for a
    /// minute), or the one a command of it opens (`once`).
    var projectPending: [ProjectWait] = []
    struct ProjectWait { var app: String; var workspace: Int; var rank: Int; var until: Date; var once = false; var id = UUID() }
    /// Where the windows of the project opened last on a workspace are in its
    /// list: that's their order there, whichever appears first.
    var projectOrder: [WindowID: (workspace: Int, rank: Int)] = [:]
    /// Runs a project's command (tests catch them instead).
    lazy var runProjectCommand: (_ command: String, _ project: String) -> Void = { [unowned self] command, project in
        Log.info("project \(project): run \(command)")
        MenuShell.run(command, timeout: 30) { status, _, err in
            guard status != 0 else { return }
            let why = err.split(separator: "\n").first.map(String.init) ?? "exit \(status)"
            Log.info("project \(project): \(command) failed (exit \(status)): \(err)")
            self.say("\(project): a command failed: \(why)", from: "up")
        }
    }
    var followPending = false
    /// Between "going to sleep" and shortly after waking: windows and screens
    /// are in flux, so don't draw conclusions from them.
    var asleep = false { didSet { if oldValue, !asleep { lastBack = clock.now } } }
    /// While the screen is locked, Accessibility hides every window; tracking
    /// pauses so that doesn't look like all windows went away.
    var locked = false { didSet { if oldValue, !locked { lastBack = clock.now } } }
    /// A tiled window being resized with the mouse; applied on mouse-up.
    var mouseResized: WindowID?
    var waitingForMouseUp = false
    var mouseMoved: WindowID?
    /// Where a dragged window would go if you let go: a workspace in the bar,
    /// a window to swap with, or another display's workspace.
    enum DropTarget: Equatable {
        case workspace(Int), swap(WindowID), screen(Int)
        var workspace: Int? { if case .workspace(let i) = self { return i } else { return nil } }
    }
    /// The workspace pill in the bar under a point (set up in startUI; tests set their own).
    var barWorkspace: ((CGPoint) -> Int?)?
    /// Shows (or with nil hides) the drop preview while a window is dragged.
    var showDrop: ((_ target: DropTarget?, _ dragged: WindowID, _ pointer: CGPoint) -> Void)?
    lazy var dropPreview = DropPreview()
    lazy var tour = Tour(wm: self)
    lazy var tourPanel = TourPanel(tour: tour)
    /// Where render() put each tiled window, to notice apps that didn't comply.
    var expected: [WindowID: CGRect] = [:]
    var verifyPending = false
    let border = FocusBorder()
    /// Scratchpads: which window each one is, which are put away, which are starting.
    var scratchWindow: [String: WindowID] = [:]
    var scratchParked: Set<WindowID> = []
    /// Each running app's name and place, for its icon in the bar (by process).
    var barAppCache: [pid_t: Bar.Tag.App] = [:]
    var scratchPending: [String: Date] = [:]
    /// What went wrong the last time a scratchpad was started (shown in the
    /// bar until it works).
    var scratchProblems: [String: String] = [:]
    /// Minimum sizes learned from windows that refused to get smaller.
    var minSize: [WindowID: CGSize] = [:]
    var savePending = false
    let bar = Bar()
    let menuBarItem = MenuBarItem()
    let switcher = WindowSwitcher()
    /// The bar menu (mod-d), and the icons it showed.
    lazy var barMenu = BarMenu()
    var menuIcons: [String: NSImage] = [:]
    /// ↩ on a sum: onto the clipboard (tests keep yours as it is).
    var copyText: (String) -> Void = { s in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
    /// Tests: what would show in the bar (from, text) instead of showing it.
    var onSay: ((String, String) -> Void)?
    let rulePicker = RulePicker()
    let overview = ShortcutOverview()
    let settingsWindow = SettingsWindow()
    let welcomeWindow = WelcomeWindow()
    var holdTimer: Timer?
    /// Most recently focused first, for ranking search results.
    var mru: [WindowID] = []
    var managing = false
    var hotkeyProblems: [String] = []
    var pollTimer: Timer?
    var pollTick = 0
    /// What `kachel subscribe` last reported (see WindowManager+Events.swift),
    /// and where the events go: one JSON line each.
    var lastEvents: EventState?
    var onEvent: ((_ kind: String, _ line: String) -> Void)?
    /// Whether anyone listens: without, nothing is compared (reading the
    /// title asks the app).
    var eventsWanted: () -> Bool = { true }
    /// The poll's last look: what was on screen, and when it last asked every app.
    var lastOnScreen: Int?
    /// How often a window that should be parked was found in sight and parked again.
    /// Says what changed with VoiceOver (Access.announce); tests listen in.
    var announce: (String) -> Void = Access.announce
    /// The workspace and layout VoiceOver last heard about.
    var lastSpoken: (workspace: Int, layout: String)?
    var strayTries: [WindowID: Int] = [:]
    var lastFullRefresh = Date.distantPast

    /// The workspace each display showed when it was last connected, by
    /// display (see displayKeys), to give it back when it's plugged in again.
    var lastShownOnDisplay: [String: Int] = [:]
    /// The display (see displayKeys) each workspace was last shown on.
    var lastDisplayOfWorkspace: [Int: String] = [:]
    /// Where windows were (by app and title), saved with the state for after
    /// a restart. Captured at quit, sleep, lock and every few minutes, not on
    /// every save: reading titles asks every app.
    var lastMemory: [RememberedWindow] = []
    /// After a restart: windows still to put back, until `rememberUntil`.
    var remembered: [RememberedWindow] = []
    var rememberUntil = Date.distantPast
    /// Their old place in the stack, to keep the order as they come back one by one.
    var restoredOrder: [WindowID: Int] = [:]
    /// workspace-layouts as last applied, to apply only what changed.
    var appliedLayouts: [Int: LayoutKind] = [:]
    /// The setup for the displays connected now (`setups:`), if one fits.
    var activeSetup: Setup?
    var hoverGeneration = 0
    var systemFocusPending = false

    // MARK: - lifecycle

    /// Runs at launch, before Accessibility is granted: config, bar, hotkeys.
    /// Without this nothing at all is visible while permission is missing.
    func startUI() {
        Log.info("starting Kachel \(AppVersion.string) (pid \(getpid()))")
        Config.load(force: true)
        bar.onClickWorkspace = { [unowned self] s, i in
            guard self.managing else { return }
            self.greedyView(i, onScreen: s)
            self.tour.saw(.barClick)
        }
        tour.onStart = { [unowned self] in
            guard self.ss.currentScreen < self.screens.count else { return }
            var area = self.screens[self.ss.currentScreen].nsVisible
            let bar = Config.current.bar
            if bar.enabled { area.origin.y += Bar.height(for: bar); area.size.height -= Bar.height(for: bar) }
            self.tourPanel.show(in: area)
        }
        tour.onEnd = { [unowned self] in self.tourPanel.hide() }
        bar.onClickWindow = { [unowned self] _, id in
            guard self.managing else { return }
            Log.info("bar click: window \(id)")
            // A tab in another display's bar: go to that display, don't pull its workspace over.
            if let ws = self.ss.workspaceIndex(of: id), let s = self.ss.screen(ofWorkspace: ws) { self.ss.focusScreen(s) }
            self.goToWindow(id)
        }
        barWorkspace = { [unowned self] p in self.bar.workspace(at: p) }
        showDrop = { [unowned self] target, dragged, p in self.drawDrop(target, dragged: dragged, pointer: p) }
        bar.onToggleWidget = { [unowned self] w in
            Config.toggleWidget(w)
            self.reload()
        }
        bar.menuActions = { [unowned self] in self.menuEntries() }
        menuBarItem.entries = { [unowned self] in self.menuEntries() }
        menuBarItem.workspaceEntries = { [unowned self] in self.workspaceMenuEntries() }
        switcher.onGo = { [unowned self] id in self.goToWindow(id) }
        switcher.onBring = { [unowned self] id in self.bringWindow(id) }
        switcher.onCancel = { [unowned self] in self.focusCurrent() }
        rulePicker.onCancel = { [unowned self] in self.focusCurrent() }
        bar.onToggleMenuBarIcon = { [unowned self] in
            Config.setTopLevel(key: "menubar-icon", value: Config.current.menubarIcon ? "false" : "true")
            self.reload()
        }
        applySettings()
        // First launch, or no Accessibility yet: the welcome window explains what to do.
        // Once the app has finished launching (windows ordered front before
        // that don't show up): the welcome window first, then macOS's own
        // Accessibility request on top of it, which also lists Kachel there.
        DispatchQueue.main.async { [unowned self] in
            guard !AXIsProcessTrusted() else { self.welcomeWindow.showOnFirstLaunch(); return }
            self.welcomeWindow.show()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [unowned self] _ in
            self.screensChanged()
        }
        // Picks up config edits; does the AX safety-net refresh once managing.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [unowned self] _ in
            self.checkConfigFile()
            self.pollTick += 1
            if self.managing, self.pollTick % 2 == 0 { self.pollRefresh(); self.updateBar() }
            if self.managing, !self.locked, !self.asleep, self.pollTick % 300 == 0 { self.rememberWindows() }
            self.checkSecureInput()
        }
        pollTimer?.tolerance = 0.2      // lets macOS group it with other wakeups
    }

    /// Shared by the menu bar icon and the bar's right-click menu.
    /// Kachel's menu: right-click the bar, or the icon in the menu bar.
    /// Built each time it opens, so the checkmarks are current.
    func menuEntries() -> [MenuBarItem.Entry] {
        let update: [MenuBarItem.Entry] = UpdateCheck.shared.available.map {
            [.init(title: "Update Available: Kachel \($0.version)…") { UpdateCheck.shared.showDetails() }, .separator]
        } ?? []
        return update + [
            .init(title: "About Kachel") { [unowned self] in self.settingsWindow.show(.about) },
            .init(title: "Check for Updates…") { UpdateCheck.shared.checkFromMenu() },
            .init(title: "Settings…") { [unowned self] in self.settingsWindow.show() },
            .init(title: "Keyboard Shortcuts") { [unowned self] in self.showOverview(hint: "Press any key to close") },
            .init(title: "Welcome and Setup Check…") { [unowned self] in self.welcomeWindow.show() },
            .init(title: "Take the Tour…") { [unowned self] in self.perform(.tour) },
            .separator,
            .init(title: "Pause Tiling", checked: tilingPaused) { [unowned self] in
                guard self.managing else { return }
                self.perform(.toggleTiling)
            },
            .init(title: "Re-tile") { [unowned self] in self.refreshNow() },
            .separator,
            .init(title: "Restart Kachel") { [unowned self] in self.restart() },
            .init(title: "Start at Login", checked: Config.current.startAtLogin) {
                Config.setTopLevel(key: "start-at-login", value: Config.current.startAtLogin ? "false" : "true")
            },
            .init(title: "Reload Config") { [unowned self] in self.reload() },
            .init(title: "Edit Config…") { Config.openInEditor() },
            .init(title: "Show Log") { NSWorkspace.shared.open(Log.url) },
            .init(title: "Open Accessibility Settings…") { WindowManager.openAccessibilitySettings() },
            .separator,
            .init(title: "Quit Kachel") { [unowned self] in self.quit() },
        ]
    }

    /// The top of the menu bar icon's menu in the workspace style: every
    /// workspace (a click shows it).
    func workspaceMenuEntries() -> [MenuBarItem.Entry] {
        let list: [MenuBarItem.Entry] = ss.workspaces.enumerated().map { i, ws in
            let n = ws.windows.filter { windows[$0] != nil && !scratchParked.contains($0) }.count
            var about = n == 0 ? "Empty" : n == 1 ? "1 window" : "\(n) windows"
            if i != ss.currentWorkspaceIndex, ss.isVisible(workspace: i) { about += ", on another display" }
            return .init(title: "Workspace \(ws.tag)", subtitle: about, checked: i == ss.currentWorkspaceIndex) { [unowned self] in
                guard self.managing else { return }
                self.greedyView(i)
            }
        }
        return list
    }

    static func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// Runs once Accessibility permission is granted.
    func startManaging() {
        guard !managing else { return }
        managing = true
        Log.info("Accessibility granted, managing windows")
        AppResponsiveness.shared.onAnswersAgain = { [unowned self] pid in self.appAnswersAgain(pid) }
        Watchdog.spawn()
        // One-sided shortcuts (mod: left-alt) couldn't start without it.
        if !Config.current.modSides.isEmpty {
            hotkeyProblems = HotKeys.shared.bind(Config.current.keys, sides: Config.current.modSides) { [unowned self] cmd in self.perform(cmd) }
        }
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.0)

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [unowned self] _ in
            self.scheduleRefresh()
        }
        ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [unowned self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self.system.appQuit(app.processIdentifier)
                self.barAppCache[app.processIdentifier] = nil
            }
            self.lastWindowGone = Date()
            self.scheduleRefresh()
        }
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [unowned self] _ in
            self.systemFocusChanged()
            self.keepBorderAbove()           // the app may raise its window over the frame
        }
        ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [unowned self] _ in
            self.scheduleRefresh()
        }
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [unowned self] _ in self.willSleep() }
        }
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [unowned self] _ in self.didWake() }
        }
        // The lock screen takes focus and macOS doesn't always give it back.
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [unowned self] _ in
            self.screenLocked()
        }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [unowned self] _ in
            self.screenUnlocked()
        }

        adoptExistingWindows()
        // You just granted Accessibility in System Settings: come back to the
        // welcome window and its next checks (after the windows above settled).
        if welcomeWindow.isOpen {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [unowned self] in self.welcomeWindow.bringToFront() }
        }
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [unowned self] _ in self.pointerMoved() }
        // Holding the modifier alone shows the shortcut overview; anything else hides it.
        let watched: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]
        NSEvent.addGlobalMonitorForEvents(matching: watched) { [unowned self] e in self.modifierEvent(e) }
        NSEvent.addLocalMonitorForEvents(matching: watched) { [unowned self] e in self.modifierEvent(e); return e }
        updateGestures()
    }

    /// (Re)apply Config.current: hotkeys, workspaces, bar, screen geometry.
    func applySettings(rebindKeys: Bool = true) {
        let cfg = Config.current
        if Log.verbose != (cfg.log == .verbose) {
            Log.verbose = cfg.log == .verbose
            Log.info(Log.verbose ? "log: verbose, with Kachel's own focus attempts, frames and focus border" : "log: normal")
        }
        if rebindKeys, !headless {
            hotkeyProblems = HotKeys.shared.bind(cfg.keys, sides: cfg.modSides) { [unowned self] cmd in self.perform(cmd) }
        }
        ss.setTags(cfg.workspaces)
        // A changed config may have fixed a scratchpad: try again before warning.
        scratchProblems = [:]
        ss.insertPosition = cfg.newWindows
        ss.setLayoutIfUnlisted(cfg.layouts)
        applyWorkspaceLayouts()
        if !headless {
            menuBarItem.setVisible(cfg.menubarIcon, style: cfg.menubarIconStyle)
            UpdateCheck.shared.apply(enabled: cfg.checkForUpdates)
            LoginItem.apply(cfg.startAtLogin)
            updateGestures()
            bar.menuBarIconShown = cfg.menubarIcon
        }
        let old = screens, leaving = activeSetup
        screens = system.screens(reserveBottom: cfg.bar.enabled && !headless ? Bar.height(for: cfg.bar) : 0)
        // The setup first: its pins decide where workspaces go on new displays.
        let switched = updateActiveSetup()
        // remember: how you leave a setup is how it comes back.
        if switched { rememberSetup(leaving, shownOn: old) }
        let back = switched ? rememberedArrangement() : nil
        // Another setup (or none) applies: every display shows its pinned
        // workspace, also one that was already connected. Displays often come
        // one at a time, and only the last makes the setup fit.
        assignWorkspaces(after: old, pinsFirst: switched, remembered: back?.shown)
        // Coming into a setup sets its layouts again, also ones you changed
        // since; otherwise only what changed in the config (also in the setup).
        applyWorkspaceLayouts(force: switched && back == nil)
        if let back { restoreLayouts(back) }
        if !headless { bar.place(on: screens, settings: cfg.bar) }
        if managing {
            hidden.removeAll()       // geometry may have changed: re-park from scratch
            // While you're in one of Kachel's own windows (Settings, the welcome
            // window, About), a reload mustn't hand focus to another app's window.
            render(refocus: headless || !NSApp.isActive)
        } else {
            updateBar()
        }
    }

    /// The config with the active setup's layouts and pins over the top-level ones.
    var effectiveConfig: Settings { Config.current.applying(activeSetup) }

    var screenInfos: [ScreenInfo] { screens.map { ScreenInfo(name: $0.name, builtin: $0.builtin, main: $0.main) } }

    /// Which setup fits the displays now; true when that changed (also when
    /// one was renamed, or the last one went away).
    @discardableResult
    func updateActiveSetup() -> Bool {
        let now = screens.isEmpty ? nil : Setup.active(Config.current.setups, screens: screenInfos)
        defer { activeSetup = now }
        guard now?.name != activeSetup?.name else { return false }
        Log.info("setup: " + (now.map { "\($0.name) (\($0.displays.joined(separator: ", ")))" } ?? "none for these displays")
                 + (activeSetup.map { ", was \($0.name)" } ?? ""))
        return true
    }

    /// workspace-layouts: set what's configured, at the start (`force`) or
    /// when the config changed for that workspace.
    func applyWorkspaceLayouts(force: Bool = false) {
        let cfg = effectiveConfig
        for i in ss.workspaces.indices {
            let want = cfg.configuredLayout(forWorkspace: i)
            if let want, force || appliedLayouts[i] != want {
                ss.setLayout(want, workspace: i)
            } else if want == nil, force, appliedLayouts[i] != nil, let first = cfg.layouts.first {
                // Leaving a setup that set this workspace's layout, for one
                // that says nothing about it: back to the first layout.
                ss.setLayout(first, workspace: i)
            }
            appliedLayouts[i] = want
        }
    }

    /// Secure input blocks the one-sided shortcuts (they go through an event
    /// tap): say so, and who holds it, instead of shortcuts silently failing.
    func checkSecureInput() {
        let holder = HotKeys.shared.usesTap ? SecureInput.holder() : nil
        guard holder != secureInputHolder else { return }
        secureInputHolder = holder
        if let holder {
            Log.info("secure input is on (\(holder)): one-sided shortcuts are blocked until it's off")
        } else {
            Log.info("secure input is off: shortcuts work again")
        }
        updateBar()
    }

    func reload() {
        Config.load(force: true)
        applySettings()
        announceConfig()
    }

    /// Once a second: the config file changed (saved in an editor or by
    /// Settings)? Then apply it, and tell hooks and subscribers.
    func checkConfigFile() {
        if Config.load() { applySettings(); announceConfig() }
    }

    /// The `config` event: the file was read again, and whether it was refused.
    func announceConfig() {
        announce("config", ["reloaded": true, "error": Config.error.map { "\($0)" } ?? NSNull()])
    }

    /// On startup every existing window joins the workspace shown on the
    /// screen it currently sits on.
    func adoptExistingWindows() {
        let found = system.windows(known: windows)
        var loadedSameBoot: SavedState?
        if let saved = loadSaved() {
            setupMemory = saved.setups ?? [:]
            if abs(saved.boot - system.bootTime) < 1 {
                loadedSameBoot = saved
                ss.restore(saved.state, existing: Set(found.keys))
                Log.info("restored \(ss.allWindows.count) of \(found.count) windows to their workspaces from the last run")
            } else {
                // Window IDs started over: keep the workspaces' layouts and
                // sizes, and put windows back by app and title as they come.
                ss.restore(saved.state, existing: [])
                remembered = saved.memory ?? []
                lastMemory = remembered
                rememberUntil = clock.now.addingTimeInterval(600)
                Log.info("after a restart: layouts back, \(remembered.count) windows to put back by app and title")
            }
        }
        // The saved state brought back layouts; configured ones start as configured.
        applyWorkspaceLayouts(force: true)
        let placed = takeRemembered(found.filter { ss.workspaceIndex(of: $0.key) == nil })
        for (id, w) in found.sorted(by: { $0.key < $1.key }) where ss.workspaceIndex(of: id) == nil {
            if let m = placed[id] {
                putBack(id, m)
                continue
            }
            var target = ss.screenWorkspace[ss.currentScreen]
            if let f = w.frame, let s = screenIndex(containing: CGPoint(x: f.midX, y: f.midY)) {
                target = ss.screenWorkspace[s]
            }
            if let ws = ruleWorkspace(for: w) { target = ws }
            if shouldFloat(w) { ss.floating.insert(id) }
            ss.insert(id, into: target)
        }
        windows = found
        let sameBoot = loadedSameBoot
        claimScratchpadsAtStart(saved: sameBoot?.scratchpads ?? [:], parked: Set(sameBoot?.scratchParked ?? []))
        Log.info("adopted \(found.count) windows on \(screens.count) screens")
        render()
        dumpState()
    }

    /// Write the whole model to the log (also triggered externally, see main.swift).
    func dumpState() {
        Log.info("state: managing=\(managing) currentScreen=\(ss.currentScreen) screens→ws=\(ss.screenWorkspace)")
        for (i, s) in screens.enumerated() { Log.info("  screen \(i): frame=\(s.frame) visible=\(s.visible)") }
        for ws in ss.workspaces where !ws.windows.isEmpty {
            let list = ws.windows.map { id -> String in
                let w = windows[id]
                let tag = (ss.floating.contains(id) ? "F" : "") + (hidden.contains(id) ? "H" : "")
                return "\(id)\(tag.isEmpty ? "" : "[\(tag)]") \(w?.bundleID ?? "?") \(Log.title(w?.title ?? "")) \(Log.frame(w?.frame))"
            }
            Log.info("  ws \(ws.tag) \(ws.layout.rawValue) focused=\(ws.focused.map(String.init) ?? "-"):")
            list.forEach { Log.info("    \($0)") }
        }
    }

    func quit() {
        if managing { rememberWindows(); saveSnapshot() }
        arrangeForQuit()
        // Moving windows back happens on each app's queue: let it finish
        // (a hung app gets 1.5 s; the watchdog file still lists its windows).
        AppResponsiveness.shared.flush(timeout: 1.5)
        Watchdog.stop()
        Ctl.stopListening()
        HotKeys.shared.unbindAll()
        Log.info("quit")
        exit(0)
    }

    /// Quit and start again; windows keep their workspaces (see saveSnapshot).
    func restart() {
        Log.info("restarting")
        if managing { rememberWindows(); saveSnapshot() }
        restoreAllWindows()
        // Moving windows back happens on each app's queue: let it finish
        // (a hung app gets 1.5 s; the watchdog file still lists its windows).
        AppResponsiveness.shared.flush(timeout: 1.5)
        Watchdog.stop()
        HotKeys.shared.unbindAll()
        let bundle = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        if bundle.hasSuffix(".app") {
            p.arguments = ["-c", "sleep 0.5; /usr/bin/open -n \"$0\"", bundle]
        } else {
            p.arguments = ["-c", "sleep 0.5; \"$0\" >/dev/null 2>&1 &", ProcessInfo.processInfo.arguments[0]]
        }
        try? p.run()
        exit(0)
    }


    // MARK: - sleep, wake, lock

    /// The Mac (or its displays) goes to sleep: remember where everything is,
    /// and stop tracking; the display list and windows mean nothing meanwhile.
    func willSleep() {
        if !asleep {
            Log.info("sleeping: pausing window tracking")
            lastAway = clock.now
            rememberWindows()
            saveSnapshot()
        }
        asleep = true
    }

    /// Awake again: give displays and apps a moment to come back, then
    /// re-check everything.
    func didWake() {
        clock.after(3) { [unowned self] in
            guard self.asleep else { return }
            self.asleep = false
            Log.info("awake: re-checking screens and windows")
            self.screensChanged()
            self.restoreFocusIfLost(reason: "wake")
        }
    }

    /// While the screen is locked, Accessibility hides every window: tracking
    /// pauses, so they aren't taken for closed.
    func screenLocked() {
        Log.info("screen locked: pausing window tracking")
        lastAway = clock.now
        if managing { rememberWindows(); saveSnapshot() }
        locked = true
    }

    func screenUnlocked() {
        Log.info("screen unlocked")
        locked = false
        // The lock screen lets go a moment after the notification; try
        // again a little later in case it still had focus the first time.
        for delay in [0.5, 1.5] {
            clock.after(delay) { [unowned self] in
                self.restoreFocusIfLost(reason: "unlock", force: true)
            }
        }
    }
}
