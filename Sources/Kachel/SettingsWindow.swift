import AppKit
import KachelCore
import SwiftUI

/// Kachel's settings (SwiftUI has its own `Settings`).
typealias KSettings = KachelCore.Settings

/// Kachel's settings, in the style of System KSettings. Every change is written
/// into config.yaml (comments and hand-written parts kept) and applied at once;
/// a change that wouldn't load is rolled back and shown.
final class SettingsWindow {
    private var window: NSWindow?
    private let model = SettingsModel()

    static let minSize = NSSize(width: 820, height: 560)

    /// Roomy, but never bigger than the display has room for.
    static func startSize(on visible: NSSize?) -> NSSize {
        guard let v = visible else { return NSSize(width: 1000, height: 740) }
        return NSSize(width: max(minSize.width, min(1000, v.width - 80)), height: max(minSize.height, min(740, v.height - 80)))
    }

    func show(_ pane: SettingsPane? = nil) {
        if let pane { model.pane = pane }
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            w.title = "Kachel Settings"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.toolbarStyle = .unified
            w.setContentSize(Self.startSize(on: NSScreen.main?.visibleFrame.size))
            w.minSize = Self.minSize
            w.isReleasedWhenClosed = false
            w.center()
            // The size and place you gave it, also after a restart.
            w.setFrameAutosaveName("KachelSettings")
            window = w
        }
        model.reload()
        let opening = window?.isVisible != true
        NSApp.comeForward()
        window?.orderFrontRegardless()
        window?.makeKeyAndOrderFront(nil)
        // macOS puts the cursor in the first field, all of it selected: a stray
        // key would replace your workspace names. Start with none.
        if opening { DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(nil) } }
    }
}

// MARK: - model

final class SettingsModel: ObservableObject {
    @Published var s = Config.current
    @Published var pane: SettingsPane? = .general
    @Published var error: String?
    @Published var lastSaveError: String?
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(forName: Config.didLoad, object: nil, queue: .main) { [weak self] _ in
            self?.forgetIfChangedElsewhere()
            self?.reload()
        }
    }

    func reload() {
        s = Config.current
        error = Config.error
    }

    // MARK: undo / redo (versions of config.yaml's text)

    @Published var canUndo = false
    @Published var canRedo = false
    private var undoStack: [String] = []
    private var redoStack: [String] = []
    /// The file as Settings last left it. If it's different now, the file was
    /// changed elsewhere, and undo would throw that change away.
    private var lastWritten: String?

    private func fileText() -> String? { try? String(contentsOf: Config.url, encoding: .utf8) }

    /// Apply a text edit; remember why it failed if it did, and keep the
    /// previous version for undo.
    func edit(_ transform: (String) -> String) {
        let before = fileText()
        lastSaveError = Config.edit(transform)
        Log.info("settings: changed config.yaml")
        remember(before)
        reload()
    }

    /// For changes made by other code that writes the file itself.
    func editExternally(_ change: () -> Void) {
        let before = fileText()
        change()
        Log.info("settings: changed config.yaml")
        remember(before)
        reload()
    }

    private func remember(_ before: String?) {
        guard lastSaveError == nil, let before else { return }
        let now = fileText()
        guard now != before else { return }
        // Versions from before an edit made elsewhere would undo that edit too.
        if lastWritten != nil, before != lastWritten { undoStack.removeAll() }
        lastWritten = now
        undoStack.append(before)
        if undoStack.count > 50 { undoStack.removeFirst() }
        redoStack.removeAll()
        canUndo = true; canRedo = false
    }

    func undo() {
        guard !forgetIfChangedElsewhere(), let prev = undoStack.popLast(), let now = fileText() else { return }
        redoStack.append(now)
        restore(prev, "undo")
    }

    func redo() {
        guard !forgetIfChangedElsewhere(), let next = redoStack.popLast(), let now = fileText() else { return }
        undoStack.append(now)
        restore(next, "redo")
    }

    /// config.yaml was changed outside Settings (an editor, the bar's menu):
    /// the saved versions would bring back the old file, so forget them.
    @discardableResult
    func forgetIfChangedElsewhere() -> Bool {
        guard let lastWritten, !undoStack.isEmpty || !redoStack.isEmpty, fileText() != lastWritten else { return false }
        Log.info("settings: config.yaml was changed elsewhere: forgetting undo and redo")
        undoStack.removeAll(); redoStack.removeAll()
        self.lastWritten = nil
        canUndo = false; canRedo = false
        return true
    }

    private func restore(_ text: String, _ why: String) {
        try? text.write(to: Config.url, atomically: true, encoding: .utf8)
        lastWritten = fileText()
        Log.info("settings: \(why) rewrote config.yaml")
        Config.reload()
        canUndo = !undoStack.isEmpty; canRedo = !redoStack.isEmpty
        lastSaveError = nil
        reload()
    }

    // MARK: binding keys, with a warning when they're taken

    struct PendingKey { var title: String; var message: String; var apply: () -> Void }
    @Published var pendingKey: PendingKey?

    /// Bind `chord` to `command` (replacing the binding `replacing`, if any).
    /// If Kachel, macOS or skhd already uses the keys, ask first.
    func assign(_ chord: KeyChord, command: String, replacing old: KeyChord?) {
        let apply = { [self] in
            edit { t in
                var t = t
                if let old, old != chord { t = KSettings.setKey(t, chord: old, chordText: "", command: nil, mod: s.mod) }
                return KSettings.setKey(t, chord: chord, chordText: chordText(chord, mod: s.mod), command: command, mod: s.mod)
            }
        }
        if let conflict = KeyUse.conflict(for: chord, ignoring: old, keys: s.keys) {
            pendingKey = PendingKey(title: "\(ShortcutList.glyphs(chord)) is already used",
                                    message: conflict + "\n\nUse it for Kachel anyway?", apply: apply)
        } else {
            apply()
        }
    }

    func top(_ key: String, _ value: String) { edit { KSettings.setTopLevel($0, key: key, value: value) } }

    // Scripting: hooks and the bar menu's script folders.

    /// Changes hook `i` (in `hookList` order); an empty command removes it.
    func setHook(at i: Int, to new: KSettings.Hook?) {
        var list = s.hookList
        guard list.indices.contains(i) else { return }
        if let new, !new.command.trimmingCharacters(in: .whitespaces).isEmpty { list[i] = new } else { list.remove(at: i) }
        edit { KSettings.setHooks($0, list) }
    }

    func addHook(_ hook: KSettings.Hook) {
        guard !hook.command.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let list = s.hookList + [hook]
        edit { KSettings.setHooks($0, list) }
    }

    /// A folder for bar menu scripts, as `~/…` when it's in your home folder.
    func addScriptFolder(_ path: String) {
        let short = (path as NSString).abbreviatingWithTildeInPath
        guard !s.menuScripts.contains(short) else { return }
        let list = s.menuScripts + [short]
        edit { KSettings.setMenuScripts($0, list) }
    }

    func removeScriptFolder(at i: Int) {
        var list = s.menuScripts
        guard list.indices.contains(i) else { return }
        list.remove(at: i)
        edit { KSettings.setMenuScripts($0, list) }
    }
    func nested(_ section: String, _ key: String, _ value: String) {
        edit { KSettings.setNested($0, section: section, key: key, value: value) }
    }

    /// A binding that reads from the current settings and writes through `save`.
    func binding<T>(_ get: @escaping (KSettings) -> T, _ save: @escaping (T) -> Void) -> Binding<T> {
        Binding(get: { get(self.s) }, set: { save($0) })
    }

    static func yaml(_ b: Bool) -> String { b ? "true" : "false" }
    static func yaml(_ d: Double) -> String {
        d == d.rounded() ? String(Int(d)) : String(format: "%.2f", d).replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
    }
}

// MARK: - window

enum SettingsPane: String, CaseIterable, Identifiable {
    case general = "General", setups = "Setups", bar = "Bar", border = "Focus Border", trackpad = "Trackpad"
    case shortcuts = "Shortcuts", rules = "App Rules", scratchpads = "Scratchpads", projects = "Projects"
    case scripting = "Scripting"
    case about = "About"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .setups: return "display.2"
        case .bar: return "menubar.rectangle"
        case .border: return "square.dashed"
        case .trackpad: return "hand.draw"
        case .shortcuts: return "keyboard"
        case .rules: return "macwindow.on.rectangle"
        case .scratchpads: return "rectangle.on.rectangle.angled"
        case .projects: return "square.stack.3d.up"
        case .scripting: return "terminal"
        case .about: return "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $model.pane) { p in
                Label(p.rawValue, systemImage: p.icon).tag(p)
            }
            .navigationSplitViewColumnWidth(190)
        } detail: {
            VStack(spacing: 0) {
                if let e = model.error ?? model.lastSaveError {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(e).font(.callout).lineLimit(3)
                        Spacer()
                    }
                    .padding(10).background(Color.orange.opacity(0.12))
                } else if !model.s.warnings.isEmpty {
                    // Ignored settings (typos, or from a newer Kachel): the rest applies.
                    HStack(alignment: .top) {
                        Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(model.s.warnings, id: \.self) { Text($0).font(.callout) }
                            Text("Everything else in config.yaml applies.").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit Config…") { Config.openInEditor() }.controlSize(.small)
                    }
                    .padding(10).background(Color.secondary.opacity(0.1))
                }
                Group {
                    switch model.pane ?? .general {
                    case .general: GeneralPane(m: model)
                    case .bar: BarPane(m: model)
                    case .border: BorderPane(m: model)
                    case .trackpad: TrackpadPane(m: model)
                    case .shortcuts: ShortcutsPane(m: model)
                    case .rules: RulesPane(m: model)
                    case .scratchpads: ScratchpadsPane(m: model)
                    case .projects: ProjectsPane(m: model)
                    case .setups: SetupsPane(m: model)
                    case .scripting: ScriptingPane(m: model)
                    case .about: AboutPane(m: model)
                    }
                }
                .formStyle(.grouped)
            }
            .toolbar {
                ToolbarItemGroup {
                    Button { model.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                        .disabled(!model.canUndo).keyboardShortcut("z", modifiers: .command).help("Undo the last change")
                    Button { model.redo() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }
                        .disabled(!model.canRedo).keyboardShortcut("z", modifiers: [.command, .shift]).help("Redo")
                    Button { Config.openInEditor() } label: { Label("Open config.yaml", systemImage: "doc.text") }
                        .help("Open config.yaml in your editor")
                }
            }
            .alert(model.pendingKey?.title ?? "", isPresented: Binding(get: { model.pendingKey != nil },
                                                                     set: { if !$0 { model.pendingKey = nil } })) {
                Button("Use Anyway") { model.pendingKey?.apply(); model.pendingKey = nil }
                Button("Cancel", role: .cancel) { model.pendingKey = nil }
            } message: {
                Text(model.pendingKey?.message ?? "")
            }
            .navigationTitle((model.pane ?? .general).rawValue)
        }
    }
}

// MARK: - panes

struct GeneralPane: View {
    @ObservedObject var m: SettingsModel
    @State private var workspacesText = ""
    @State private var terminalText = ""
    @State private var pinsOpen = NSScreen.screens.count > 1
    @State private var layoutsOpen = false

    static let mods: [(String, String)] = [("alt", "⌥ Option"), ("ctrl+alt", "⌃⌥ Control-Option"),
                                           ("alt+cmd", "⌥⌘ Option-Command"), ("ctrl+cmd", "⌃⌘ Control-Command")]

    var body: some View {
        Form {
            Section("Keyboard") {
                Choice(selection: m.binding({ modName($0.mod) }, { name in
                    // Keep "left only" / "right only" when the modifier changes.
                    let mods = (try? KSettings.parseMod(name).0) ?? m.s.mod
                    let side = m.s.modSides.values.first
                    m.top("mod", KSettings.modText(mods, sides: side.map { s in Dictionary(uniqueKeysWithValues: mods.map { ($0, s) }) } ?? [:]))
                })) {
                    ForEach(Self.mods, id: \.0) { Text($0.1).tag($0.0) }
                    if !Self.mods.contains(where: { $0.0 == modName(m.s.mod) }) {
                        Text(ShortcutList.glyphs(m.s.mod)).tag(modName(m.s.mod))
                    }
                } label: {
                    explained("Modifier (mod)", "The key you hold for every Kachel shortcut. Option on its own is easiest; add Control if Option types characters you need.")
                }
                Choice(selection: m.binding({ $0.modSides.values.first?.rawValue ?? "both" }, { side in
                    let s = ModifierSide(rawValue: side)
                    m.top("mod", KSettings.modText(m.s.mod, sides: s.map { s in Dictionary(uniqueKeysWithValues: m.s.mod.map { ($0, s) }) } ?? [:]))
                })) {
                    Text("Both sides").tag("both")
                    Text("Left keys only").tag("left")
                    Text("Right keys only").tag("right")
                } label: {
                    Text("Which keys")
                    Text("Left only leaves the right \(ShortcutList.glyphs(m.s.mod)) free for typing, e.g. for a keyboard layout that uses it.")
                }
                Slider(value: m.binding({ $0.shortcutOverview }, { m.top("shortcut-overview", SettingsModel.yaml(($0 * 10).rounded() / 10)) }),
                       in: 0...2, step: 0.1) {
                    explained(m.s.shortcutOverview == 0 ? "Shortcut overview: off"
                              : "Shortcut overview after holding mod: \(SettingsModel.yaml(m.s.shortcutOverview)) s",
                              "Hold the modifier on its own this long to see every shortcut.")
                } minimumValueLabel: { Text("Off") } maximumValueLabel: { Text("2 s") }
            }
            Section("Workspaces") {
                FieldRow("Names", "Separated by spaces. In the bar, and for the keys: ⌥1 shows the first, ⌥2 the second …",
                         text: $workspacesText, prompt: "1 2 3 4 5 6 7 8 9") {
                    let names = workspacesText.split(separator: " ").map(String.init)
                    if !names.isEmpty, names != m.s.workspaces { m.top("workspaces", KSettings.flowList(names)) }
                }
                Toggle(isOn: m.binding({ $0.followMovedWindows }, { m.top("follow-moved-windows", SettingsModel.yaml($0)) })) {
                    explained("Go along when you move a window to another workspace",
                              "On: ⌥⇧3 sends the window to 3 and takes you there too. Off: you stay where you are.")
                }
                Choice(selection: m.binding({ $0.followFocusScreen }, { m.top("follow-focus-screen", $0.rawValue) })) {
                    Text("On this display").tag(KSettings.FollowFocusScreen.current)
                    Text("On the display it was last on").tag(KSettings.FollowFocusScreen.last)
                } label: {
                    explained("A window on a hidden workspace gets focus", "A link opens in it, ⌘Tab, the Dock: where its workspace shows up.",
                              info: Info(text: "Example with two displays: you're on workspace 9 on the right display, and a link in Slack opens Chrome, which is on workspace 1. \"On this display\": 1 replaces your 9. \"On the display it was last on\": 1 shows up on the left display again, and your 9 stays where it is.",
                                         docs: "workspaces/#following-focus-to-a-hidden-workspace"))
                }
                Toggle(isOn: m.binding({ $0.workspaceBackAndForth }, { m.top("workspace-back-and-forth", SettingsModel.yaml($0)) })) {
                    explained("The key of the current workspace goes back to the previous one",
                              "Press ⌥3 while you're on 3 to go back to where you came from.",
                              info: Info(text: "One key switches between two workspaces, like ⌘Tab for workspaces: on 1, ⌥3 takes you to 3; ⌥3 again takes you back to 1. (xmonad: toggleWS)",
                                         docs: "workspaces/#the-model"))
                }
                DisclosureGroup(isExpanded: $pinsOpen) {
                ForEach(m.s.workspaces, id: \.self) { tag in
                    Choice("Workspace \(tag) always on", selection: m.binding({ $0.workspaceScreens[tag] ?? "" }, { pin(tag, $0) })) {
                        Text("Any display").tag("")
                        Text("Main display").tag("main")
                        Text("External display").tag("external")
                        Text("Built-in display").tag("builtin")
                        ForEach(1...max(1, NSScreen.screens.count), id: \.self) { Text("Display \($0) from the left").tag("\($0)") }
                        if let p = m.s.workspaceScreens[tag], !["main", "external", "builtin"].contains(p), Int(p) == nil {
                            Text(p).tag(p)
                        }
                    }
                    .quiet(m.s.workspaceScreens[tag] == nil)
                }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text("Pin workspaces to displays")
                            InfoButton(info: Info(text: "Example: pin 8 to \"External display\". ⌥8 then always shows 8 on the external display and moves focus there, even when you're on the laptop. Without that display connected, 8 is a normal workspace.",
                                                  docs: "workspaces/#pinning-workspaces-to-a-display"))
                        }
                        Text("A pinned workspace always shows on its display.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                DisclosureGroup("Starting layout per workspace", isExpanded: $layoutsOpen) {
                    ForEach(Array(m.s.workspaces.enumerated()), id: \.element) { i, tag in
                        Choice("Workspace \(tag) starts with", selection: m.binding({ $0.configuredLayout(forWorkspace: i)?.configName ?? "" },
                                                                                   { startLayout(tag, $0) })) {
                            Text("The layout it had").tag("")
                            ForEach(m.s.layouts, id: \.self) { Text($0.rawValue).tag($0.configName) }
                        }
                        .quiet(m.s.configuredLayout(forWorkspace: i) == nil)
                    }
                    Text("Applies when Kachel starts and right after you change it here. Only layouts from Layouts below.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Windows") {
                Choice(selection: m.binding({ $0.newWindows }, { m.top("new-windows", $0.rawValue) })) {
                    Text("At the end of the stack").tag(InsertPosition.end)
                    Text("Below the focused window").tag(InsertPosition.below)
                    Text("Above the focused window (xmonad)").tag(InsertPosition.above)
                    Text("As the new master").tag(InsertPosition.master)
                } label: {
                    explained("New windows", "Where a new window joins the stack. \"At the end\" leaves the master where it is; \"As the new master\" puts it in the big spot.")
                }
                Toggle(isOn: m.binding({ $0.floatDialogs }, { m.top("float-dialogs", SettingsModel.yaml($0)) })) {
                    explained("Float dialogs", "Dialogs, settings and progress windows stay where they are instead of being tiled. Recognised by their missing green fullscreen button.")
                }
                Stepper(value: m.binding({ $0.floatSmallWindows }, { m.top("float-small-windows", String($0)) }), in: 0...1000, step: 50) {
                    explained(m.s.floatSmallWindows == 0 ? "Float small windows: off" : "Float windows smaller than \(m.s.floatSmallWindows) pt",
                              "Windows smaller than this, in both directions, aren't tiled.")
                }
            }
            Section("Tiling") {
                Stepper(value: m.binding({ $0.gap }, { m.top("gap", SettingsModel.yaml($0)) }), in: 0...40) {
                    Text("Gap between windows: \(Int(m.s.gap)) pt")
                }
                Toggle(isOn: m.binding({ $0.padding == nil }, {
                    m.top("padding", $0 ? "auto" : SettingsModel.yaml(m.s.gap))
                })) {
                    explained("Same space at the screen edges", "Off: set the space at the screen edges separately.")
                }
                if let p = m.s.padding {
                    Stepper(value: m.binding({ _ in p }, { m.top("padding", SettingsModel.yaml($0)) }), in: 0...80) {
                        Text("Space at the screen edges: \(Int(p)) pt")
                    }
                }
                Toggle(isOn: m.binding({ $0.builtinPadding }, {
                    m.top("builtin-display-padding", SettingsModel.yaml($0))
                })) {
                    explained("Space at the edges on the built-in display", "Off: no space at the edges on the MacBook's own screen, where every pixel counts.")
                }
                Toggle(isOn: m.binding({ $0.smartGaps }, {
                    m.top("smart-gaps", SettingsModel.yaml($0))
                })) {
                    explained("No gaps when a window is alone on its display", "A single window uses the whole screen, with no gap around it.")
                }
                Slider(value: m.binding({ $0.ratio }, { m.top("ratio", SettingsModel.yaml(($0 * 100).rounded() / 100)) }), in: 0.2...0.8) {
                    explained("Master size for new workspaces: \(Int(m.s.ratio * 100)) %",
                              "How much room the main window gets. ⌥H / ⌥L change it per workspace.",
                              info: Info(text: "In the Tall layout, the master is the big window on the left and the others are stacked on the right. This is its share when a workspace starts; ⌥H and ⌥L make it narrower or wider on the workspace you're on.",
                                         docs: "layouts/#sizes"))
                }
                Stepper(value: m.binding({ $0.windowLimit }, { m.top("window-limit", String($0)) }), in: 0...20) {
                    explained(m.s.windowLimit == 0 ? "Tiled windows per workspace: no limit"
                              : "Tile at most \(m.s.windowLimit) windows per workspace; others float",
                              "More than this, and the extra windows float. \"No limit\" tiles them all.")
                }
            }
            Section {
                ForEach(KSettings.layoutOrder, id: \.self) { kind in
                    Toggle(isOn: m.binding({ $0.layouts.contains(kind) }, { on in
                        var l = m.s.layouts.filter { $0 != kind }
                        if on { l = KSettings.layoutOrder.filter { l.contains($0) || $0 == kind } }
                        if !l.isEmpty { m.top("layouts", KSettings.flowList(l.map(\.configName))) }
                    })) {
                        HStack(spacing: 10) {
                            LayoutPicture(kind: kind)
                            Text(kind.rawValue)
                        }
                    }
                    .disabled(m.s.layouts == [kind])   // at least one stays
                }
            } header: {
                Text("Layouts")
            } footer: {
                Text("Next layout\(nextLayoutKey.map { " (\($0))" } ?? "") goes through these, in this order.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Mouse") {
                Choice(selection: m.binding({ $0.mouseFollowsFocus }, { m.top("mouse-follows-focus", $0.rawValue) })) {
                    Text("To the focused window").tag(KSettings.MouseFollows.window)
                    Text("Only between displays").tag(KSettings.MouseFollows.screen)
                    Text("Never").tag(KSettings.MouseFollows.off)
                } label: {
                    explained("Pointer follows focus", "Moves the pointer to the window you switch to with a key.",
                              info: Info(text: "\"To the focused window\": the pointer jumps to the centre of the window you switch to. \"Only between displays\": only when focus moves to another display, so you never lose the pointer. \"Never\": the pointer stays where it is.",
                                         docs: "mouse-and-trackpad/#mouse"))
                }
                Toggle(isOn: m.binding({ $0.focusFollowsMouse }, { m.top("focus-follows-mouse", SettingsModel.yaml($0)) })) {
                    explained("Focus follows the pointer", "The window under the pointer gets focus when the pointer rests on it, without a click.",
                              info: Info(text: "Like many Linux desktops: what you type goes to the window under the pointer. It takes getting used to, so it's off at first.",
                                         docs: "mouse-and-trackpad/#mouse"))
                }
            }
            Section("Kachel") {
                Toggle("Start at login", isOn: m.binding({ $0.startAtLogin }, { m.top("start-at-login", SettingsModel.yaml($0)) }))
                Choice("Icon in the menu bar", selection: m.binding({ $0.menubarIcon ? $0.menubarIconStyle.rawValue : "off" }, { v in
                    m.top("menubar-icon", v == "off" ? "false" : v == "kachel" ? "true" : v)
                })) {
                    Text("None").tag("off")
                    Text("Kachel icon").tag("kachel")
                    Text("Workspace number").tag("workspace")
                }
                FieldRow("Terminal command", "What the Terminal command starts. Give it a key under Shortcuts.",
                         text: $terminalText, prompt: "open -na Ghostty", command: true) {
                    if !terminalText.isEmpty, terminalText != m.s.terminal { m.top("terminal", KSettings.yamlScalar(terminalText)) }
                }
            }
        }
        .onAppear {
            workspacesText = m.s.workspaces.joined(separator: " "); terminalText = m.s.terminal
            if !m.s.workspaceScreens.isEmpty { pinsOpen = true }
            if !m.s.workspaceLayouts.isEmpty { layoutsOpen = true }
        }
    }

    /// The key for next-layout, e.g. ⌥⇧Space.
    private var nextLayoutKey: String? {
        m.s.keys.first { $0.value == .nextLayout }.map { ShortcutList.glyphs($0.key) }
    }

    private func modName(_ mods: Set<Modifier>) -> String {
        [Modifier.ctrl, .alt, .cmd, .shift].filter(mods.contains).map { $0 == .ctrl ? "ctrl" : $0.rawValue }.joined(separator: "+")
    }

    /// workspace-layouts, keyed by the workspace's name (numbers stay numbers).
    private func startLayout(_ tag: String, _ name: String) {
        var map = m.s.workspaceLayouts.mapValues(\.configName)
        // An entry by number for this workspace would win over the new one: drop it.
        if let i = m.s.workspaces.firstIndex(of: tag) { map["\(i + 1)"] = nil }
        map[tag] = name.isEmpty ? nil : name
        let flow = map.isEmpty ? "{}" : "{" + map.sorted { $0.key < $1.key }
            .map { "\"\($0.key)\": \($0.value)" }.joined(separator: ", ") + "}"
        m.top("workspace-layouts", flow)
    }

    private func pin(_ tag: String, _ pattern: String) {
        var map = m.s.workspaceScreens
        map[tag] = pattern.isEmpty ? nil : pattern
        let flow = map.isEmpty ? "{}" : "{" + map.sorted { $0.key < $1.key }
            .map { "\"\($0.key)\": \(KSettings.yamlScalar($0.value))" }.joined(separator: ", ") + "}"
        m.top("workspace-screens", flow)
    }
}

struct BarPane: View {
    @ObservedObject var m: SettingsModel
    @State private var date = ""
    @State private var clock = ""
    @State private var badgeApps = ""
    @State private var awakeTimes = ""
    @State private var awakeProblem: String?

    private static let stats: Set<BarWidget> = [.cpu, .memory, .network]

    var body: some View {
        Form {
            Section("Appearance") {
                Toggle("Show the bar", isOn: m.binding({ $0.bar.enabled }, { m.nested("bar", "enabled", SettingsModel.yaml($0)) }))
                Toggle("Same height as the menu bar", isOn: m.binding({ $0.bar.height == nil }, {
                    m.nested("bar", "height", $0 ? "auto" : "30")
                }))
                if let h = m.s.bar.height {
                    Stepper(value: m.binding({ _ in h }, { m.nested("bar", "height", SettingsModel.yaml($0)) }), in: 18...60) {
                        Text("Height: \(Int(h)) pt")
                    }
                }
                Stepper(value: m.binding({ $0.bar.fontSize }, { m.nested("bar", "font-size", SettingsModel.yaml($0)) }), in: 9...20) {
                    Text("Text size: \(Int(m.s.bar.fontSize)) pt")
                }
                Choice("Background", selection: m.binding({ $0.bar.background }, { m.nested("bar", "background", $0.rawValue) })) {
                    Text("Transparent, like the menu bar").tag(BarSettings.Background.transparent)
                    Text("Frosted glass").tag(BarSettings.Background.blur)
                }
                Choice("Text colour", selection: m.binding({ $0.bar.appearance }, { m.nested("bar", "appearance", $0.rawValue) })) {
                    Text("Automatic, from the wallpaper").tag(BarSettings.Appearance.auto)
                    Text("Dark text").tag(BarSettings.Appearance.light)
                    Text("Light text").tag(BarSettings.Appearance.dark)
                }
                Toggle(isOn: m.binding({ $0.bar.makeWayForDock }, { m.nested("bar", "make-way-for-dock", SettingsModel.yaml($0)) })) {
                    Text("Make way for the Dock")
                    Text("When a hidden Dock slides up, the bar fades out until it's gone again.")
                }
            }
            side("Left Side", key: "left", m.s.bar.left)
            side("Right Side", key: "right", m.s.bar.right)
            // Built-in widgets and yours that aren't in the bar now.
            let yours = m.s.bar.custom.keys.sorted().compactMap { BarWidget(rawValue: $0) }
            let hidden = (BarWidget.allCases + yours).filter { !m.s.bar.shows($0) }
            if !hidden.isEmpty {
                Section {
                    ForEach(hidden, id: \.self) { w in row(w) }
                } header: {
                    Text("Not in the Bar")
                }
            }
            Section {
                ForEach(m.s.bar.custom.keys.sorted(), id: \.self) { name in
                    CustomWidgetEditor(name: name, widget: m.s.bar.custom[name]!, taken: Set(m.s.bar.custom.keys),
                                       onSave: { new, w in saveWidget(old: name, new: new, w) },
                                       onDelete: { deleteWidget(name) })
                }
                Button { addWidget() } label: { Label("Add a Widget", systemImage: "plus") }
            } header: {
                Text("Your Widgets")
            } footer: {
                Text("A widget shows the first line a shell command prints, every few seconds (stopped after 2 s, at most 40 characters). Place it above like the others.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { date = m.s.bar.dateFormat; clock = m.s.bar.clockFormat }
    }

    /// One side of the bar: its widgets in order, each with its options beneath.
    @ViewBuilder private func side(_ title: String, key: String, _ list: [BarWidget]) -> some View {
        if !list.isEmpty {
            Section {
                ForEach(list, id: \.self) { w in
                    row(w, side: key, list: list)
                    options(w, lastStats: list.last(where: Self.stats.contains) == w)
                }
            } header: {
                Text(title)
            } footer: {
                if key == "right" {
                    Text("Drag a widget by its grip to move it, also to the other side.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func row(_ w: BarWidget, side: String? = nil, list: [BarWidget] = []) -> some View {
        HStack {
            if side != nil {
                // The grip: drag the row to move the widget, within its side or across.
                Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).help("Drag to move")
            }
            Image(systemName: Self.icon(w)).foregroundStyle(.secondary).frame(width: 20)
            Text(w.menuTitle)
            Spacer()
            Toggle(w.menuTitle, isOn: m.binding({ $0.bar.shows(w) }, { on in
                if on != m.s.bar.shows(w) { m.editExternally { Config.toggleWidget(w); WindowManager.shared.reload() } }
            }))
            .labelsHidden()
        }
        .contentShape(Rectangle())
        .onDrag {
            guard side != nil else { return NSItemProvider() }
            return NSItemProvider(object: w.rawValue as NSString)
        }
        .onDrop(of: [.text], isTargeted: nil) { providers in
            guard let side, let p = providers.first else { return false }
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in
                guard let raw = obj as? String, let dragged = BarWidget(rawValue: raw) else { return }
                DispatchQueue.main.async { place(dragged, onto: w, side: side) }
            }
            return true
        }
        .contextMenu {
            if let side, let i = list.firstIndex(of: w) {
                Button("Move Up") { move(w, in: side, list, to: i - 1) }.disabled(i == 0)
                Button("Move Down") { move(w, in: side, list, to: i + 1) }.disabled(i == list.count - 1)
                Button(side == "left" ? "Move to the Right Side" : "Move to the Left Side") { moveAcross(w, from: side) }
            }
        }
    }

    // MARK: your widgets (bar.widgets)

    /// Write all your widgets, and the bar's lists when a name changed or one is gone.
    private func writeWidgets(_ widgets: [String: CustomWidget], rename: (String, String)? = nil, removed: String? = nil) {
        var left = m.s.bar.left, right = m.s.bar.right
        if let (old, new) = rename, let n = BarWidget(rawValue: new) {
            left = left.map { $0.rawValue == old ? n : $0 }
            right = right.map { $0.rawValue == old ? n : $0 }
        }
        if let removed {
            left.removeAll { $0.rawValue == removed }
            right.removeAll { $0.rawValue == removed }
        }
        m.edit { text in
            // Lists first: a name only in the lists, not defined, wouldn't load.
            var t = KSettings.setBarWidgets(text, widgets)
            t = KSettings.setBarList(t, key: "left", left)
            return KSettings.setBarList(t, key: "right", right)
        }
    }

    private func saveWidget(old: String, new: String, _ w: CustomWidget) {
        var all = m.s.bar.custom
        all[old] = nil
        all[new] = w
        writeWidgets(all, rename: old == new ? nil : (old, new))
    }

    private func deleteWidget(_ name: String) {
        var all = m.s.bar.custom
        all[name] = nil
        writeWidgets(all, removed: name)
    }

    /// A new widget showing the time, on the right side, to change from there.
    private func addWidget() {
        var all = m.s.bar.custom
        var name = "widget", n = 1
        while all[name] != nil || BarWidget(rawValue: name)?.isBuiltIn == true { n += 1; name = "widget\(n)" }
        var w = CustomWidget(run: "date +%H:%M")
        w.interval = 30
        w.icon = "terminal"
        all[name] = w
        var right = m.s.bar.right
        right.insert(BarWidget(rawValue: name)!, at: 0)
        m.edit { text in
            KSettings.setBarList(KSettings.setBarWidgets(text, all), key: "right", right)
        }
    }

    /// A widget's own options, indented under it, while it's in the bar.
    @ViewBuilder private func options(_ w: BarWidget, lastStats: Bool) -> some View {
        Group {
            switch w {
            case .workspaces:
                Toggle(isOn: m.binding({ $0.bar.hideEmptyWorkspaces }, {
                    block("workspaces", "hide-empty", SettingsModel.yaml($0))
                })) {
                    explained("Hide empty workspaces", "Only workspaces with windows, and the ones on screen, show up in the bar.")
                }
                Toggle("Window count on each workspace", isOn: m.binding({ $0.bar.workspaceCounts }, {
                    block("workspaces", "window-counts", SettingsModel.yaml($0))
                }))
                Toggle(isOn: m.binding({ $0.bar.workspaceAppIcons }, {
                    block("workspaces", "app-icons", SettingsModel.yaml($0))
                })) {
                    explained("App icons on each workspace", "Up to three icons of the apps on it, faded where you aren't.")
                }
            case .title:
                Picker("Show", selection: m.binding({ $0.bar.titleShows }, { block("title", "show", $0.rawValue) })) {
                    Text("Window title").tag(BarSettings.TitleShows.title)
                    Text("App name").tag(BarSettings.TitleShows.app)
                }
                .pickerStyle(.segmented)
                Picker("Other windows", selection: m.binding({ $0.bar.windows }, { block("title", "windows", $0.rawValue) })) {
                    Text("Off").tag(BarSettings.WindowsStyle.off)
                    Text("Position").tag(BarSettings.WindowsStyle.position)
                    Text("Dots").tag(BarSettings.WindowsStyle.dots)
                    Text("Tabs").tag(BarSettings.WindowsStyle.tabs)
                }
                .pickerStyle(.segmented)
                if m.s.bar.windows != .off {
                    Toggle("Only in the Full layout", isOn: m.binding({ $0.bar.windowsFullOnly }, {
                        block("title", "only-in-full", SettingsModel.yaml($0))
                    }))
                    BarPreview(settings: m.s.bar)
                        .frame(height: 34)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                }
                Text(windowsHelp(m.s.bar.windows)).font(.caption).foregroundStyle(.secondary)
            case .cpu, .memory, .network:
                if lastStats {
                    Choice("Update CPU, memory and network", selection: m.binding({ $0.bar.interval }, {
                        block("stats", "interval", SettingsModel.yaml($0))
                    })) {
                        ForEach(intervals(including: m.s.bar.interval), id: \.self) { s in
                            Text(s == 1 ? "Every second" : "Every \(SettingsModel.yaml(s)) seconds").tag(s)
                        }
                    }
                }
            case .battery:
                Toggle("Show percentage", isOn: m.binding({ $0.bar.batteryPercentage }, {
                    block("battery", "percentage", SettingsModel.yaml($0))
                }))
            case .date:
                FieldRow("Format", Self.example(date, or: "EEE d MMM"), text: $date, prompt: "EEE d MMM") {
                    if !date.isEmpty, date != m.s.bar.dateFormat { block("date", "format", KSettings.yamlScalar(date)) }
                }
            case .clock:
                FieldRow("Format", Self.example(clock, or: "HH:mm"), text: $clock, prompt: "HH:mm") {
                    if !clock.isEmpty, clock != m.s.bar.clockFormat { block("clock", "format", KSettings.yamlScalar(clock)) }
                }
            case .layout:
                Picker("Show", selection: m.binding({ $0.bar.layoutStyle }, { block("layout", "show", $0.rawValue) })) {
                    Text("Picture").tag(BarSettings.LayoutStyle.icon)
                    Text("Name").tag(BarSettings.LayoutStyle.name)
                }
                .pickerStyle(.segmented)
            case .badges:
                FieldRow("Apps", "Bundle IDs or names, separated by commas, like Slack, Microsoft Outlook.",
                         text: $badgeApps, prompt: "Every app with a badge") {
                    let apps = badgeApps.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    if apps != m.s.bar.badgeApps { block("badges", "apps", KSettings.flowList(apps)) }
                }
                .onAppear { badgeApps = m.s.bar.badgeApps.joined(separator: ", ") }
                Text("Unread counts from the Dock icons. Shown only while there's a number.")
                    .font(.caption).foregroundStyle(.secondary)
            case .disk:
                Text("Free space on the startup disk, counted like Finder. Click it for every disk, and to eject the ones you can.")
                    .font(.caption).foregroundStyle(.secondary)
            case .sound:
                Text("The volume. Click it for a volume slider and where sound goes; scroll over it to turn it up or down.")
                    .font(.caption).foregroundStyle(.secondary)
            case .keepAwake:
                FieldRow("Choices", "Separated by spaces: m for minutes, h for hours, like 1h30m.",
                         text: $awakeTimes, prompt: "15m 1h 2h 5h 8h") {
                    do {
                        let words = awakeTimes.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
                        let minutes = try BarSettings.durations(words)
                        awakeProblem = nil
                        awakeTimes = minutes.map(BarSettings.durationText).joined(separator: " ")
                        if minutes != m.s.bar.keepAwakeMinutes {
                            block("keep-awake", "durations", KSettings.flowList(minutes.map(BarSettings.durationText)))
                        }
                    } catch {
                        awakeProblem = "\(error)".replacingOccurrences(of: "bar.keep-awake.durations: ", with: "")
                    }
                }
                .onAppear { awakeTimes = m.s.bar.keepAwakeMinutes.map(BarSettings.durationText).joined(separator: " ") }
                if let awakeProblem {
                    Text(awakeProblem).font(.caption).foregroundStyle(.orange)
                }
                Text("Keeps the Mac and its display from sleeping. Click it to choose how long: one of these times, or until you turn it off.")
                    .font(.caption).foregroundStyle(.secondary)
            case .microphone:
                Text("Shown while an app uses the microphone, or while it's muted. Click it to mute or unmute.")
                    .font(.caption).foregroundStyle(.secondary)
            case .keyboard:
                Text("The keyboard layout in use. Click it for your layouts. Shown only with two or more; name them yourself with bar.keyboard.labels in the config file.")
                    .font(.caption).foregroundStyle(.secondary)
            default:
                if let w = m.s.bar.custom[w.rawValue] {
                    Text("Your widget: shows the first line of `\(w.run)` every \(SettingsModel.yaml(w.interval)) s. Change it under Your Widgets below.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.leading, 28)
    }

    /// What a date or clock format shows now: the letters aren't obvious.
    static func example(_ format: String, or standard: String, now: Date? = nil) -> String {
        let f = DateFormatter()
        f.dateFormat = format.isEmpty ? standard : format
        return "Shows \(f.string(from: now ?? (RowBackground.plain ? Screenshots.demoNow : Date())))"
    }

    private func block(_ block: String, _ key: String, _ value: String) {
        m.edit { KSettings.setNested($0, section: "bar", block: block, key: key, value: value) }
    }

    private func move(_ w: BarWidget, in side: String, _ list: [BarWidget], to j: Int) {
        guard let i = list.firstIndex(of: w), list.indices.contains(j) else { return }
        var l = list
        l.swapAt(i, j)
        m.edit { KSettings.setBarList($0, key: side, l) }
    }

    /// Dropped `dragged` on `target`'s row: it takes target's place. Moving
    /// down a side it lands after it, moving up or from the other side before;
    /// dropped on the last row, it goes last.
    private func place(_ dragged: BarWidget, onto target: BarWidget, side: String) {
        guard dragged != target else { return }
        var left = m.s.bar.left, right = m.s.bar.right
        let list = side == "left" ? left : right
        let from = list.firstIndex(of: dragged)
        guard let to = list.firstIndex(of: target) else { return }
        let after = (from.map { $0 < to } ?? false) || to == list.count - 1
        left.removeAll { $0 == dragged }
        right.removeAll { $0 == dragged }
        var dest = side == "left" ? left : right
        guard let t = dest.firstIndex(of: target) else { return }
        dest.insert(dragged, at: after ? t + 1 : t)
        if side == "left" { left = dest } else { right = dest }
        m.edit { KSettings.setBarList(KSettings.setBarList($0, key: "left", left), key: "right", right) }
    }

    private func moveAcross(_ w: BarWidget, from side: String) {
        var left = m.s.bar.left, right = m.s.bar.right
        if side == "left" { left.removeAll { $0 == w }; right.insert(w, at: 0) }
        else { right.removeAll { $0 == w }; left.append(w) }
        m.edit { KSettings.setBarList(KSettings.setBarList($0, key: "left", left), key: "right", right) }
    }

    static func icon(_ w: BarWidget) -> String {
        switch w {
        case .workspaces: return "square.grid.3x3"
        case .layout: return "rectangle.split.2x1"
        case .title: return "macwindow"
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .network: return "arrow.up.arrow.down"
        case .battery: return "battery.75percent"
        case .date: return "calendar"
        case .clock: return "clock"
        case .badges: return "app.badge"
        case .keyboard: return "keyboard"
        case .sound: return "speaker.wave.2"
        case .disk: return "internaldrive"
        case .keepAwake: return "cup.and.saucer"
        case .microphone: return "mic"
        default: return Config.current.bar.custom[w.rawValue]?.icon ?? "terminal"
        }
    }

    private func windowsHelp(_ style: BarSettings.WindowsStyle) -> String {
        switch style {
        case .off: return "Only the focused window's title."
        case .position: return "Which window you're on and how many there are, next to the layout."
        case .dots: return "One dot per window, the focused one filled."
        case .tabs: return "Every window's name; the focused one is highlighted. Click a tab to switch to that window."
        }
    }

    /// The usual choices, plus whatever config.yaml has if it's something else.
    private func intervals(including current: Double) -> [Double] {
        Set([1, 2, 5, 10, 30, current]).sorted()
    }
}

struct BorderPane: View {
    @ObservedObject var m: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle("Frame the focused window", isOn: m.binding({ $0.border.enabled }, { m.nested("border", "enabled", SettingsModel.yaml($0)) }))
                Slider(value: m.binding({ $0.border.width }, { m.nested("border", "width", SettingsModel.yaml($0.rounded())) }), in: 1...8, step: 1) {
                    Text("Width: \(Int(m.s.border.width)) pt")
                }
                Toggle("Use the accent colour", isOn: m.binding({ $0.border.color == "accent" }, {
                    m.nested("border", "color", $0 ? "accent" : "\"#E8965A\"")
                }))
                if m.s.border.color != "accent" {
                    ColorPicker("Colour", selection: m.binding({ Color(nsColor: NSColor(hex: $0.border.color) ?? .orange) }, { c in
                        m.nested("border", "color", "\"\(NSColor(c).hexString)\"")
                    }), supportsOpacity: false)
                }
                Toggle(isOn: m.binding({ $0.border.radius == nil }, {
                    m.nested("border", "radius", $0 ? "auto" : "12")
                })) {
                    explained("Corners follow each window", "Rounder for windows with a toolbar, the way macOS draws them.")
                }
                if let r = m.s.border.radius {
                    Stepper(value: m.binding({ _ in r }, { m.nested("border", "radius", SettingsModel.yaml($0)) }), in: 0...32) {
                        Text("Corner radius: \(Int(r)) pt")
                    }
                }
                Toggle(isOn: m.binding({ $0.border.smart }, { m.nested("border", "smart", SettingsModel.yaml($0)) })) {
                    explained("No frame when a window is alone on its display", "With one window on screen it's clear which one has focus.")
                }
            }
        }
    }
}

struct TrackpadPane: View {
    @ObservedObject var m: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: m.binding({ $0.gestures.enabled }, { m.nested("gestures", "enabled", SettingsModel.yaml($0)) })) {
                    explained("Switch workspaces with swipes", "Turn off macOS's own swipe between full-screen apps with the same number of fingers first.",
                              info: Info(text: "macOS uses the same swipe for its Spaces. In System Settings → Trackpad → More Gestures, set \"Swipe between full-screen applications\" to Off (or to the other number of fingers). The welcome window checks it.",
                                         docs: "mouse-and-trackpad/#trackpad-swipes"))
                }
                Choice("Fingers", selection: m.binding({ $0.gestures.fingers }, { m.nested("gestures", "fingers", String($0)) })) {
                    Text("Three").tag(3); Text("Four").tag(4)
                }
                Choice("Direction", selection: m.binding({ $0.gestures.direction }, { m.nested("gestures", "direction", $0.rawValue) })) {
                    Text("Like macOS (follows Natural scrolling)").tag(GestureSettings.SwipeDirection.auto)
                    Text("Natural").tag(GestureSettings.SwipeDirection.natural)
                    Text("Reversed").tag(GestureSettings.SwipeDirection.reversed)
                }
                Toggle(isOn: m.binding({ $0.gestures.skipEmpty }, { m.nested("gestures", "skip-empty", SettingsModel.yaml($0)) })) {
                    explained("Skip empty workspaces", "Swipes jump over workspaces without windows and the ones shown on another display.")
                }
                Toggle("Feedback on the trackpad", isOn: m.binding({ $0.haptics }, { m.top("haptics", SettingsModel.yaml($0)) }))
                    .help("A light tap when a swipe switches workspaces or a window snaps into place.")
            }
            Section("Commands") {
                swipeRow("Swipe left", "swipe-left", m.s.gestures.left)
                swipeRow("Swipe right", "swipe-right", m.s.gestures.right)
                swipeRow("Swipe up", "swipe-up", m.s.gestures.up)
                swipeRow("Swipe down", "swipe-down", m.s.gestures.down)
            }
        }
    }

    private func swipeRow(_ label: String, _ key: String, _ cmd: Command?) -> some View {
        LabeledContent(label) {
            CommandPicker(value: cmd, allowNone: true, settings: m.s) { m.nested("gestures", key, $0.map { KSettings.commandScalar($0.configText) } ?? "~") }
        }
    }
}

struct ShortcutsPane: View {
    @ObservedObject var m: SettingsModel
    @State private var newCommand: Command?
    @State private var search = ""

    /// Does a shortcut match what's typed: its command, or its keys?
    static func matches(_ search: String, _ chord: KeyChord, _ command: Command) -> Bool {
        let words = search.lowercased().split(separator: " ")
        let d = ShortcutList.describe(command)
        let text = "\(d.group) \(d.label) \(command.configText) \(chord.description) \(ShortcutList.glyphs(chord))".lowercased()
        return words.allSatisfy { text.contains($0) }
    }

    var rows: [(chord: KeyChord, command: Command)] {
        m.s.keys.map { ($0.key, $0.value) }.sorted {
            let a = ShortcutList.describe($0.command), b = ShortcutList.describe($1.command)
            return (ShortcutList.order.firstIndex(of: a.group) ?? 9, a.label, $0.chord.description)
                < (ShortcutList.order.firstIndex(of: b.group) ?? 9, b.label, $1.chord.description)
        }
    }

    var body: some View {
        Form {
            Section("Add a Shortcut") {
                HStack(alignment: .top) {
                    CommandPicker(value: newCommand, settings: m.s) { newCommand = $0 }
                    Spacer()
                    KeyRecorder(chord: nil) { chord in
                        guard let cmd = newCommand else { NSSound.beep(); return }
                        m.assign(chord, command: cmd.configText, replacing: nil)
                        newCommand = nil
                    }
                    .frame(width: 130)
                }
                Text("Choose what it should do, then click Record and press the keys.").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    BoxedField(title: "Find a shortcut", text: $search, prompt: "Find a shortcut: what it does, or its keys") {}
                }
                if !search.isEmpty, !rows.contains(where: { Self.matches(search, $0.chord, $0.command) }) {
                    Text("No shortcut matches “\(search)”.").foregroundStyle(.secondary)
                }
            }
            ForEach(ShortcutList.order, id: \.self) { group in
                let inGroup = rows.filter { ShortcutList.describe($0.command).group == group && Self.matches(search, $0.chord, $0.command) }
                if !inGroup.isEmpty {
                    Section(group) {
                        ForEach(inGroup, id: \.chord) { row in
                            HStack(alignment: .top) {
                                KeyRecorder(chord: row.chord) { new in
                                    guard new != row.chord else { return }
                                    m.assign(new, command: row.command.configText, replacing: row.chord)
                                }
                                .frame(width: 130)
                                CommandPicker(value: row.command, settings: m.s) { new in
                                    guard let new else { return }
                                    m.edit { KSettings.setKey($0, chord: row.chord, chordText: chordText(row.chord, mod: m.s.mod),
                                                              command: new.configText, mod: m.s.mod) }
                                }
                                Spacer()
                                RemoveButton("Remove this shortcut") {
                                    m.edit { KSettings.setKey($0, chord: row.chord, chordText: "", command: nil, mod: m.s.mod) }
                                }
                                .padding(.top, 3)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct RulesPane: View {
    @ObservedObject var m: SettingsModel
    /// The rules whose settings show; the others are one line each.
    @State var open: Set<Int> = []

    var body: some View {
        Form {
            Section {
                if m.s.rules.isEmpty {
                    Text("No rules yet. Add one below, or press ⌥⇧P on any window.").foregroundStyle(.secondary)
                }
                ForEach(Array(m.s.rules.enumerated()), id: \.offset) { i, rule in
                    RuleRow(m: m, index: i, rule: rule, isOpen: open.contains(i)) {
                        open.formSymmetricDifference([i])
                    } move: { step in
                        open = Self.after(moving: i, by: step, open)
                        m.edit { KSettings.moveRule($0, at: i, by: step) }
                    } remove: {
                        // The rules after it move up one.
                        open = Self.after(removing: i, open)
                        m.edit { KSettings.setRule($0, at: i, rule: nil) }
                    }
                        // Fresh text field state when the rule at this position changes.
                        .id("\(i)|\(rule.app)|\(rule.title ?? "")|\(rule.titleNot)")
                }
                Menu {
                    ForEach(runningApps, id: \.bundleIdentifier) { app in
                        Button(app.localizedName ?? app.bundleIdentifier ?? "?") {
                            guard let id = app.bundleIdentifier else { return }
                            let before = m.s.rules.count
                            m.edit { KSettings.addRule($0, Rule(app: id), comment: app.localizedName) }
                            // It does nothing yet: open it to say what it should do.
                            if m.s.rules.count > before { open.insert(m.s.rules.count - 1) }
                        }
                    }
                } label: { Label("Add a Rule for…", systemImage: "plus") }
                    .filledMenu()
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("A rule says what happens to an app's new windows. Click one to change it. The first rule that matches a window counts: with the arrows, move a rule for only some windows above the app's other rules.")
                        .foregroundStyle(.secondary)
                    Link("App rules", destination: URL(string: "https://kachel.app/window-search-and-rules/#app-rules")!)
                }
                .font(.caption)
            }
        }
    }

    static func after(moving i: Int, by step: Int, _ open: Set<Int>) -> Set<Int> {
        Set(open.map { $0 == i ? i + step : $0 == i + step ? i : $0 })
    }

    static func after(removing i: Int, _ open: Set<Int>) -> Set<Int> {
        Set(open.compactMap { $0 == i ? nil : $0 > i ? $0 - 1 : $0 })
    }

    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }
}

/// One rule: closed, what it does in a few words; open, its settings.
struct RuleRow: View {
    @ObservedObject var m: SettingsModel
    let index: Int
    let rule: Rule
    var isOpen: Bool
    var toggle: () -> Void
    var move: (Int) -> Void
    var remove: () -> Void
    @State private var title = ""
    @State private var titleNot = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Button(action: toggle) {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 12)
                        AppIcon(app: rule.app)
                        Text(Self.appName(rule.app)).fontWeight(.medium)
                        Spacer()
                        Text(Self.summary(rule)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(Self.appName(rule.app)): \(Self.summary(rule))")
                .accessibilityHint(isOpen ? "Closes its settings" : "Opens its settings")
                // A title you typed but haven't left yet moves along.
                MoveButtons(name: "the rule for \(Self.appName(rule.app))", index: index, last: m.s.rules.count - 1,
                            first: "the first rule that matches counts") { step in saveTitle(); move(step) }
                RemoveButton("Remove this rule", action: remove)
            }
            if isOpen { settings.padding(.leading, 20) }
        }
        .padding(.vertical, isOpen ? 4 : 0)
        .onAppear { title = rule.title ?? ""; titleNot = rule.titleNot.joined(separator: ", ") }
        .onDisappear { saveTitle() }
    }

    @ViewBuilder private var settings: some View {
        LabeledContent("App", value: rule.app)
        FieldRow("Only titles with", "Only windows whose title contains this text.",
                 text: $title, prompt: "Any window") { saveTitle() }
        FieldRow("But not titles with", "Leaves out windows whose title contains one of these. Separate several with commas.",
                 text: $titleNot, prompt: "Leaves none out") { saveTitle() }
        Choice(selection: Binding(get: { rule.workspace ?? "" }, set: { ws in
            update { $0.workspace = ws.isEmpty ? nil : ws }
        })) {
            Text("Where you are").tag("")
            ForEach(m.s.workspaces, id: \.self) { Text($0).tag($0) }
        } label: {
            explained("Open on workspace", "New windows open there, and you stay where you are.")
        }
        Toggle(isOn: Binding(get: { rule.float }, set: { on in update { $0.float = on } })) {
            explained("Float", "Not tiled: keeps its own size and position, above the tiled windows.")
        }
        Toggle(isOn: Binding(get: { rule.hide == .minimize }, set: { on in update { $0.hide = on ? .minimize : .park } })) {
            explained("Minimize when out of sight", "While its workspace isn't showing, so Teams, Zoom and Webex show their small call window.",
                      info: Info(text: "Teams, Zoom and Webex only show their small call window when the meeting window is minimized. It's restored when you come back, and clicking the small window takes you there. For every Teams meeting, whatever it's called: leave \"Only titles with\" empty and put \"Microsoft Teams, teams.microsoft.com\", the titles of Teams' main window, under \"But not titles with\".",
                                 docs: "window-search-and-rules/#calls-minimize-instead-of-hiding"))
        }
    }

    /// "Workspace 3, floats".
    static func summary(_ r: Rule) -> String {
        var parts: [String] = []
        if let w = r.workspace { parts.append("Workspace \(w)") }
        if r.float { parts.append("floats") }
        if r.hide == .minimize { parts.append("minimized when out of sight") }
        if parts.isEmpty { parts.append("does nothing yet") }
        if r.title != nil || !r.titleNot.isEmpty { parts.append("only some windows") }
        let text = parts.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private func update(_ change: (inout Rule) -> Void) {
        // Only if this position still holds the rule we show (not after a removal).
        guard m.s.rules.indices.contains(index), m.s.rules[index] == rule else { return }
        var r = rule
        if title != (rule.title ?? "") { r.title = title.isEmpty ? nil : title }   // a typed, unsaved title
        if Self.list(titleNot) != rule.titleNot { r.titleNot = Self.list(titleNot) }
        change(&r)
        guard r != rule else { return }
        m.edit { KSettings.setRule($0, at: index, rule: r) }
    }

    private func saveTitle() {
        let t = title.trimmingCharacters(in: .whitespaces)
        let not = Self.list(titleNot)
        guard t != (rule.title ?? "") || not != rule.titleNot else { return }
        update { $0.title = t.isEmpty ? nil : t; $0.titleNot = not }
    }

    /// "a, b" → ["a", "b"]
    static func list(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func appName(_ id: String) -> String {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent ?? id
    }
}

struct ScratchpadsPane: View {
    @ObservedObject var m: SettingsModel

    var body: some View {
        Form {
            ForEach(Array(m.s.scratchpads.enumerated()), id: \.element.name) { i, pad in
                ScratchpadEditor(m: m, pad: pad, index: i)
            }
            Section {
                Button {
                    var pad = Scratchpad(name: uniqueName(), app: "")
                    if let w = WindowManager.shared.focusedWindowInfo() { pad.app = w.app; pad.title = w.title.isEmpty ? nil : w.title }
                    if pad.app.isEmpty { pad.app = "com.apple.TextEdit" }
                    m.edit { KSettings.setScratchpads($0, m.s.scratchpads + [pad]) }
                } label: { Label("Add a Scratchpad", systemImage: "plus") }
                Text("A new scratchpad starts with the window you last used. Give it a key, and a run command so Kachel can start it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func uniqueName() -> String {
        let names = Set(m.s.scratchpads.map(\.name))
        return (1...).lazy.map { $0 == 1 ? "pad" : "pad\($0)" }.first { !names.contains($0) }!
    }
}

/// Display setups: layouts and pins for one set of displays, applied by
/// themselves when exactly those displays are connected (issue #23).
struct SetupsPane: View {
    @ObservedObject var m: SettingsModel
    /// Displays come and go without the config changing: look again then.
    @State private var now = SetupsPane.Now.read()

    struct Now: Equatable {
        var screens: [ScreenInfo] = []
        var active: String?
        var displays: [String] { Setup.displays(of: screens) }
        /// The website's picture: a desk with two displays (Screenshots).
        static var demo: Now?
        static func read() -> Now {
            if let demo { return demo }
            let wm = WindowManager.shared
            return Now(screens: wm.screenInfos, active: wm.activeSetup?.name)
        }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Displays connected", value: now.displays.map(SetupsPane.readable).joined(separator: ", "))
                LabeledContent("Setup now", value: now.active ?? "None for these displays")
                if let match = m.s.setups.first(where: { $0.matches(screens) }) {
                    Text("“\(match.name)” is for exactly these displays.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button { newSetup() } label: { Label("New Setup from These Displays", systemImage: "plus") }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("A setup is for one set of displays, like the MacBook alone or your desk at home with the lid closed. When exactly those displays are connected, its layouts and pins apply, and every time you plug in or unplug into it they're set again. Workspaces it leaves out keep the ones from General.")
                        .foregroundStyle(.secondary)
                    Link("Display setups", destination: URL(string: "https://kachel.app/setups/")!)
                }
                .font(.caption)
            }
            ForEach(Array(m.s.setups.enumerated()), id: \.element.name) { i, setup in
                SetupEditor(m: m, setup: setup, index: i, now: now, screens: screens)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            // After Kachel has looked at the new displays itself.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { now = Now.read() }
        }
        .onChange(of: m.s.setups) { _, _ in DispatchQueue.main.async { now = Now.read() } }
    }

    private var screens: [ScreenInfo] { now.screens }

    /// "builtin" → "Built-in display".
    static func readable(_ display: String) -> String {
        Setup.display(display, is: ScreenInfo(name: "", builtin: true, main: false)) ? "Built-in display" : display
    }

    private func newSetup() {
        let names = Set(m.s.setups.map { $0.name.lowercased() })
        let base = now.displays == ["builtin"] ? "MacBook" : now.displays.contains("builtin") ? "Desk" : "Docked"
        let name = (1...).lazy.map { $0 == 1 ? base : "\(base) \($0)" }.first { !names.contains($0.lowercased()) }!
        m.edit { KSettings.setSetups($0, m.s.setups + [Setup(name: name, displays: now.displays)]) }
    }
}

/// One setup: its name, its displays, and per workspace a layout and a display.
struct SetupEditor: View {
    @ObservedObject var m: SettingsModel
    var setup: Setup
    var index: Int
    var now: SetupsPane.Now
    var screens: [ScreenInfo]
    @State private var name = ""
    @State private var confirmDelete = false

    private var isActive: Bool { now.active == setup.name }

    var body: some View {
        Section {
            FieldRow("Name", text: $name) { rename() }
            LabeledContent("Displays") {
                VStack(alignment: .trailing, spacing: 2) {
                    ForEach(Array(setup.displays.enumerated()), id: \.offset) { _, d in
                        let connected = screens.contains { Setup.display(d, is: $0) }
                        HStack(spacing: 4) {
                            Text(SetupsPane.readable(d))
                            Image(systemName: connected ? "checkmark.circle.fill" : "circle.dashed")
                                .foregroundStyle(connected ? Color.green : Color.secondary)
                                .help(connected ? "Connected" : "Not connected now")
                        }
                    }
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    Text("Workspace").font(.caption).foregroundStyle(.secondary)
                    Text("Layout").font(.caption).foregroundStyle(.secondary)
                    Text("Always on").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(m.s.workspaces.enumerated()), id: \.element) { i, tag in
                    GridRow {
                        Text(tag).monospacedDigit()
                        let layout = layoutKey(i).flatMap { setup.workspaceLayouts[$0] }
                        TableMenu(title: "Layout of workspace \(tag)", current: layout?.rawValue ?? "As in General",
                                  selection: Binding(get: { layout?.configName ?? "" }, set: { v in setLayout(i, v) }), width: 200) {
                            Text("As in General").tag("")
                            ForEach(m.s.layouts, id: \.self) { Text($0.rawValue).tag($0.configName) }
                        }
                        .quiet(layout == nil)
                        let pin = pinKey(i).flatMap { setup.workspaceScreens[$0] }
                        TableMenu(title: "Display of workspace \(tag)", current: pin.map(SetupsPane.readable) ?? "Any display",
                                  selection: Binding(get: { pin ?? "" }, set: { v in setPin(i, v) }), width: 230) {
                            Text("Any display").tag("")
                            ForEach(setup.displays, id: \.self) { Text(SetupsPane.readable($0)).tag($0) }
                            if let pin, !setup.displays.contains(pin) { Text(pin).tag(pin) }
                        }
                        .quiet(pin == nil)
                        .disabled(setup.displays.count < 2 && pinKey(i) == nil)
                    }
                }
            }
            Toggle(isOn: Binding(get: { setup.remember }, set: { v in save { $0.remember = v } })) {
                Text("Come back the way you left it")
                Text("When you connect these displays again: each workspace's layout and which workspace each display shows, as when you last disconnected them. The choices above apply the first time, and again after you change them.")
            }
            HStack {
                Button("Take from Now") { takeFromNow() }
                    .disabled(!isActive)
                    .help(isActive ? "Each workspace's layout now, and the workspace each display shows, pinned there"
                                   : "Connect this setup's displays first")
                Button("Use the Displays Connected Now") { save { $0.displays = now.displays } }
                    .disabled(now.displays == setup.displays)
                Spacer()
                Button("Delete Setup", role: .destructive) { confirmDelete = true }
            }
            .confirmationDialog("Delete “\(setup.name)”?", isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) { m.edit { KSettings.setSetups($0, m.s.setups.filter { $0.name != setup.name }) } }
            } message: { Text("Its layouts and pins no longer apply. ⌘Z brings it back.") }
        } header: {
            HStack {
                Text(setup.name)
                if isActive {
                    Text("Active").font(.caption.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.green.opacity(0.2))).foregroundStyle(.green)
                }
            }
        }
        .onAppear { name = setup.name }
        .onChange(of: setup.name) { _, n in name = n }
    }

    /// The key the setup uses for workspace `i`, if it has one (by name or number).
    private func layoutKey(_ i: Int) -> String? { key(i, in: setup.workspaceLayouts.keys) }
    private func pinKey(_ i: Int) -> String? { key(i, in: setup.workspaceScreens.keys) }
    private func key(_ i: Int, in keys: Dictionary<String, some Any>.Keys) -> String? {
        let tag = m.s.workspaces[i]
        return keys.contains(tag) ? tag : keys.contains("\(i + 1)") ? "\(i + 1)" : nil
    }

    private func setLayout(_ i: Int, _ v: String) {
        save { s in
            if let k = layoutKey(i) { s.workspaceLayouts[k] = nil }
            if let kind = LayoutKind(configName: v) { s.workspaceLayouts[m.s.workspaces[i]] = kind }
        }
    }

    private func setPin(_ i: Int, _ v: String) {
        save { s in
            if let k = pinKey(i) { s.workspaceScreens[k] = nil }
            if !v.isEmpty { s.workspaceScreens[m.s.workspaces[i]] = v }
        }
    }

    /// The snapshot: every workspace's layout as it is, and with more than one
    /// display, the workspace each one shows pinned there.
    private func takeFromNow() {
        let wm = WindowManager.shared
        save { s in
            s.workspaceLayouts = [:]
            for (i, ws) in wm.ss.workspaces.enumerated() where m.s.layouts.contains(ws.layout) && i < m.s.workspaces.count {
                s.workspaceLayouts[m.s.workspaces[i]] = ws.layout
            }
            s.workspaceScreens = [:]
            let infos = wm.screenInfos
            if infos.count > 1 {
                for (d, w) in wm.ss.screenWorkspace.enumerated() where d < infos.count && w < m.s.workspaces.count {
                    s.workspaceScreens[m.s.workspaces[w]] = Setup.displays(of: [infos[d]])[0]
                }
            }
        }
    }

    private func rename() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != setup.name else { name = setup.name; return }
        guard !m.s.setups.contains(where: { $0.name.lowercased() == n.lowercased() && $0.name != setup.name }) else {
            NSSound.beep(); name = setup.name; return
        }
        save { $0.name = n }
    }

    private func save(_ change: (inout Setup) -> Void) {
        var list = m.s.setups
        guard list.indices.contains(index) else { return }
        change(&list[index])
        m.edit { KSettings.setSetups($0, list) }
    }
}

/// Your scripts in the bar menu, and hooks: commands Kachel runs when
/// something happens. The rest of the API is the `kachel` command.
struct ScriptingPane: View {
    @ObservedObject var m: SettingsModel
    @State private var draft: KSettings.Hook?

    var body: some View {
        Form {
            Section {
                ForEach(Array(m.s.menuScripts.enumerated()), id: \.offset) { i, folder in
                    HStack {
                        Image(systemName: "folder").foregroundStyle(.secondary)
                        Text(folder).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Show in Finder") { Self.reveal(folder) }.controlSize(.small)
                        RemoveButton("Stop taking scripts from this folder") { m.removeScriptFolder(at: i) }
                    }
                }
                Button { addFolder() } label: { Label("Add a Folder…", systemImage: "plus") }
            } header: {
                Text("Scripts in the bar menu")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Every executable file in these folders is in the bar menu (mod-d). A line like “# @kachel.title Call in Teams” names it; @kachel.argument asks for an argument.")
                        .foregroundStyle(.secondary)
                    Link("Writing scripts", destination: URL(string: "https://kachel.app/scripts/")!)
                }
                .font(.caption)
            }

            Section {
                ForEach(Array(m.s.hookList.enumerated()), id: \.offset) { i, hook in
                    HookRow(hook: hook, save: { m.setHook(at: i, to: $0) }, remove: { m.setHook(at: i, to: nil) })
                        .id("\(i) \(hook.event) \(hook.command)")
                }
                if let d = draft {
                    HookRow(hook: d, isDraft: true,
                            save: { new in
                                draft = nil
                                m.addHook(new)
                            },
                            remove: { draft = nil })
                } else {
                    Button { draft = KSettings.Hook(event: "window-opened", command: "") } label: {
                        Label("Add a Hook", systemImage: "plus")
                    }
                }
            } header: {
                Text("Hooks")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("A shell command Kachel runs when something happens. What happened is in variables: $KACHEL_WORKSPACE, $KACHEL_WINDOW_ID, $KACHEL_WINDOW_APP, and $KACHEL_JSON for all of it. Homebrew's tools, like kachel and jq, are on the PATH.")
                        .foregroundStyle(.secondary)
                    Link("Hooks and the scripting API", destination: URL(string: "https://kachel.app/api/#hooks")!)
                }
                .font(.caption)
            }
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Add"
        panel.message = "A folder with scripts for the bar menu"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        m.addScriptFolder(url.path)
    }

    /// Opens the folder, making it first if it isn't there yet (the default one).
    static func reveal(_ folder: String) {
        let url = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }
}

/// One hook: when, and what to run. The command applies when you leave the field.
struct HookRow: View {
    var hook: KSettings.Hook
    var isDraft = false
    var save: (KSettings.Hook) -> Void
    var remove: () -> Void
    @State private var command = ""

    static let events: [(String, String)] = [
        ("workspace", "Workspace switched"), ("focus", "Focus changed"), ("layout", "Layout changed"),
        ("windows", "Windows on a workspace changed"), ("window-opened", "Window opened"),
        ("window-closed", "Window closed"), ("floating", "Window floats or tiles"),
        ("fullscreen", "Fullscreen on or off"), ("scratchpad", "Scratchpad shown or hidden"),
        ("tiling", "Tiling paused or resumed"), ("screens", "Display connected or removed"),
        ("setup", "Display setup changed"),
        ("config", "Config reloaded"),
    ]

    @State private var event = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                // A new hook is kept here until Add; one in the file changes at once.
                Choice("When", selection: Binding(get: { event }, set: { e in
                    event = e
                    if !isDraft { save(KSettings.Hook(event: e, command: hook.command)) }
                })) {
                    ForEach(Self.events, id: \.0) { Text($0.1).tag($0.0) }
                }
                if !isDraft { RemoveButton("Remove this hook") { remove() } }
            }
            BoxedField(title: "Command to run", text: $command, prompt: "~/bin/place-window.sh", command: true, autofocus: isDraft) {
                if !isDraft, command != hook.command { save(KSettings.Hook(event: hook.event, command: command)) }
            }
            if isDraft {
                HStack {
                    Spacer()
                    Button("Cancel") { remove() }
                    Button("Add", action: add)
                        .disabled(command.trimmingCharacters(in: .whitespaces).isEmpty)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .onAppear {
            command = hook.command
            event = hook.event
        }
    }

    private func add() {
        guard !command.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        save(KSettings.Hook(event: event, command: command))
    }
}

/// One scratchpad's settings. Text fields apply when you leave them; the rest at once.
struct ScratchpadEditor: View {
    @ObservedObject var m: SettingsModel
    var pad: Scratchpad
    var index: Int
    @State private var name = ""
    @State private var app = ""
    @State private var title = ""
    @State private var run = ""

    var body: some View {
        Section {
            FieldRow("Name", "One word: it's what the shortcut and the bar menu call it.", text: $name) { rename() }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("App")
                Spacer()
                Menu("Choose") {
                    ForEach(runningApps, id: \.bundleIdentifier) { a in
                        Button(a.localizedName ?? a.bundleIdentifier ?? "?") { app = a.bundleIdentifier ?? ""; save { $0.app = app } }
                    }
                }
                .filledMenu().help("Choose a running app")
                BoxedField(title: "App", text: $app, prompt: "Bundle ID or app name") {
                    if app != pad.app { save { $0.app = app } }
                }
                .frame(width: FieldRow.width)
            }
            FieldRow("Window title contains", "A short part that stays the same, like the file name. Case doesn't matter.",
                     text: $title, prompt: "Any window") {
                if (title.isEmpty ? nil : title) != pad.title { save { $0.title = title.isEmpty ? nil : title } }
            }
            FieldRow("Start with", "A shell command, run when the scratchpad isn't open. Quote paths with spaces.",
                     text: $run, prompt: "open -a Notes", command: true) {
                if (run.isEmpty ? nil : run) != pad.run { save { $0.run = run.isEmpty ? nil : run } }
            }
            Button("Take App and Title from the Focused Window") {
                guard let w = WindowManager.shared.focusedWindowInfo() else { NSSound.beep(); return }
                app = w.app; title = w.title
                save { $0.app = w.app; $0.title = w.title.isEmpty ? nil : w.title }
            }
            Slider(value: Binding(get: { pad.width }, set: { v in save { $0.width = (v * 20).rounded() / 20 } }), in: 0.2...1) {
                Text("Width: \(Int(pad.width * 100)) %")
            }
            Slider(value: Binding(get: { pad.height }, set: { v in save { $0.height = (v * 20).rounded() / 20 } }), in: 0.2...1) {
                Text("Height: \(Int(pad.height * 100)) %")
            }
            Choice("Position", selection: Binding(get: { pad.position }, set: { v in save { $0.position = v } })) {
                Text("Centred").tag(Scratchpad.Position.center)
                Text("At the top, like a drop-down").tag(Scratchpad.Position.top)
                Text("At the bottom").tag(Scratchpad.Position.bottom)
                Text("On the left").tag(Scratchpad.Position.left)
                Text("On the right").tag(Scratchpad.Position.right)
                Divider()
                Text("Top left").tag(Scratchpad.Position.topLeft)
                Text("Top right").tag(Scratchpad.Position.topRight)
                Text("Bottom left").tag(Scratchpad.Position.bottomLeft)
                Text("Bottom right").tag(Scratchpad.Position.bottomRight)
            }
            HStack {
                Text("Shortcut")
                Spacer()
                KeyRecorder(chord: key) { chord in m.assign(chord, command: "scratchpad \(pad.name)", replacing: key) }
                    .frame(width: 130)
            }
        } header: {
            HStack {
                Text(pad.name)
                Spacer()
                RemoveButton("Remove this scratchpad") { delete() }
            }
        }
        .onAppear { name = pad.name; app = pad.app; title = pad.title ?? ""; run = pad.run ?? "" }
    }

    private var key: KeyChord? { m.s.keys.first { $0.value == .scratchpad(pad.name) }?.key }

    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private func save(_ change: (inout Scratchpad) -> Void) {
        var list = m.s.scratchpads
        // Only if this position still holds this scratchpad (not after a removal).
        guard list.indices.contains(index), list[index].name == pad.name else { return }
        change(&list[index])
        guard !list[index].app.isEmpty else { return }
        m.edit { KSettings.setScratchpads($0, list) }
    }

    /// Renaming also updates the keys and swipes that call it.
    private func rename() {
        let new = name.trimmingCharacters(in: .whitespaces)
        guard !new.isEmpty, !new.contains(" "), new != pad.name else { name = pad.name; return }
        var list = m.s.scratchpads
        list[index].name = new
        let old = pad.name, s = m.s
        m.edit { t in
            var t = KSettings.setScratchpads(t, list)
            for (chord, cmd) in s.keys where cmd == .scratchpad(old) {
                t = KSettings.setKey(t, chord: chord, chordText: chordText(chord, mod: s.mod), command: "scratchpad \(new)", mod: s.mod)
            }
            for (k, c) in [("swipe-left", s.gestures.left), ("swipe-right", s.gestures.right),
                           ("swipe-up", s.gestures.up), ("swipe-down", s.gestures.down)] where c == .scratchpad(old) {
                t = KSettings.setNested(t, section: "gestures", key: k, value: "scratchpad \(new)")
            }
            return t
        }
    }

    /// Removing also removes the keys and swipes that call it.
    private func delete() {
        let s = m.s, old = pad.name
        m.edit { t in
            var t = t
            for (chord, cmd) in s.keys where cmd == .scratchpad(old) {
                t = KSettings.setKey(t, chord: chord, chordText: "", command: nil, mod: s.mod)
            }
            for (k, c) in [("swipe-left", s.gestures.left), ("swipe-right", s.gestures.right),
                           ("swipe-up", s.gestures.up), ("swipe-down", s.gestures.down)] where c == .scratchpad(old) {
                t = KSettings.setNested(t, section: "gestures", key: k, value: "~")
            }
            return KSettings.setScratchpads(t, s.scratchpads.filter { $0.name != old })
        }
    }
}

// MARK: - command picker

/// Choose a command from menus instead of typing it: grouped like the
/// shortcut overview, with submenus for workspaces, directions, displays and
/// scratchpads, and a field for shell commands.
struct CommandPicker: View {
    var value: Command?
    var allowNone = false
    var settings: KSettings
    var onPick: (Command?) -> Void
    @State private var askSpawn = false
    @State private var spawnText = ""
    @State private var askKeys = false
    @State private var keysText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu(label) {
                Section("Workspaces") {
                    numbered("Show workspace") { .greedyView($0) }
                    numbered("Go to workspace (W.view)") { .view($0) }
                    numbered("Move window to workspace") { .shift($0) }
                    item(.workspaceBack); item(.workspaceNext); item(.workspacePrev); item(.shiftNext); item(.shiftPrev)
                }
                Section("Windows") {
                    item(.focusDown); item(.focusUp); item(.focusMaster)
                    item(.swapDown); item(.swapUp); item(.swapMaster)
                    directions("Focus window") { .focusDirection($0) }
                    directions("Swap with window") { .swapDirection($0) }
                    item(.toggleFloat); item(.close)
                    item(.windowBack); item(.mark(nil)); item(.jumpToMark(nil))
                }
                Section("Layout") {
                    item(.nextLayout); item(.prevLayout)
                    Menu("Switch to layout") {
                        ForEach(KSettings.layoutOrder, id: \.self) { k in Button(k.rawValue) { onPick(.setLayout(k)) } }
                    }
                    item(.toggleFullscreen); item(.shrink); item(.expand)
                    item(.incMaster); item(.decMaster); item(.taller); item(.shorter); item(.resetSizes)
                    item(.increaseWindowLimit); item(.decreaseWindowLimit); item(.toggleTiling)
                }
                Section("Displays") {
                    Menu("Focus display") { ForEach(0..<3) { i in Button("Display \(i + 1) from the left") { onPick(.focusScreen(i)) } } }
                    Menu("Move window to display") { ForEach(0..<3) { i in Button("Display \(i + 1) from the left") { onPick(.shiftToScreen(i)) } } }
                    item(.focusNextScreen); item(.focusPrevScreen); item(.shiftToNextScreen); item(.shiftToPrevScreen)
                }
                Section("Tools") {
                    item(.menu); item(.windowSearch); item(.appRule)
                    if !settings.scratchpads.isEmpty {
                        Menu("Scratchpad") { ForEach(settings.scratchpads, id: \.name) { p in Button(p.name) { onPick(.scratchpad(p.name)) } } }
                    }
                    item(.terminal)
                    Button("Run a Shell Command…") {
                        if case .spawn(let c) = value { spawnText = c }
                        askSpawn = true
                    }
                    Button("Send a Key Combination…") {
                        if case .sendKey(let c) = value { keysText = c.description }
                        askKeys = true
                    }
                    item(.toggleFocusFollowsMouse)
                    Menu("Keep Awake") {
                        ForEach(settings.bar.keepAwakeMinutes, id: \.self) { m in
                            Button("For " + BarSettings.durationTitle(m)) { onPick(.keepAwake(minutes: m)) }
                        }
                        Button("Until I Turn It Off") { onPick(.keepAwake(minutes: nil)) }
                        Button("Stop Keeping Awake") { onPick(.keepAwakeOff) }
                    }
                    item(.shortcuts); item(.settings); item(.welcome); item(.tour)
                    item(.refresh); item(.reload); item(.restart); item(.quit)
                }
                if allowNone {
                    Divider()
                    Button("Nothing") { onPick(nil) }
                }
            }
            .filledMenu()
            if askSpawn || isSpawn {
                BoxedField(title: "Shell command", text: $spawnText, prompt: "open -a Safari", command: true, autofocus: askSpawn) {
                    let c = spawnText.trimmingCharacters(in: .whitespaces)
                    if !c.isEmpty, value != .spawn(c) { onPick(.spawn(c)) }
                    askSpawn = false
                }
                .frame(minWidth: 220)
            }
            if askKeys || isSendKey {
                // Typed like the keys in config.yaml, e.g. cmd-w.
                BoxedField(title: "Keys to send", text: $keysText, prompt: "cmd-w", autofocus: askKeys) {
                        let t = keysText.trimmingCharacters(in: .whitespaces)
                        if !t.isEmpty, let c = try? KSettings.parseCommand("send-key \(t)", workspaceCount: settings.workspaces.count,
                                                                               context: "send-key"), value != c {
                            onPick(c)
                        }
                        askKeys = false
                    }
                    .frame(width: 160)
            }
        }
        .onAppear {
            if case .spawn(let c) = value { spawnText = c }
            if case .sendKey(let c) = value { keysText = c.description }
        }
    }

    private var isSendKey: Bool { if case .sendKey = value { return true } else { return false } }

    private var isSpawn: Bool { if case .spawn = value { return true } else { return false } }

    private var label: String {
        guard let value else { return allowNone ? "Nothing" : "Choose a Command" }
        if case .spawn = value { return "Run a Shell Command" }
        return ShortcutList.describe(value).label
    }

    private func item(_ c: Command) -> some View {
        Button(ShortcutList.describe(c).label) { onPick(c) }
    }

    private func numbered(_ title: String, _ make: @escaping (Int) -> Command) -> some View {
        Menu(title) {
            ForEach(Array(settings.workspaces.enumerated()), id: \.offset) { i, tag in
                Button("Workspace \(tag)") { onPick(make(i)) }
            }
        }
    }

    private func directions(_ title: String, _ make: @escaping (Direction) -> Command) -> some View {
        Menu(title) {
            ForEach(Direction.allCases, id: \.self) { d in Button(d.rawValue.capitalized) { onPick(make(d)) } }
        }
    }
}

// MARK: - key recorder

/// Click, then press a key combination. Kachel's own hotkeys are paused while
/// recording, or they would catch the keys first.
struct KeyRecorder: NSViewRepresentable {
    var chord: KeyChord?
    var onRecord: (KeyChord) -> Void

    func makeNSView(context: Context) -> RecorderButton {
        let b = RecorderButton()
        b.onRecord = onRecord
        b.chord = chord
        return b
    }

    func updateNSView(_ b: RecorderButton, context: Context) {
        b.onRecord = onRecord
        b.chord = chord
    }
}

final class RecorderButton: NSButton {
    var onRecord: ((KeyChord) -> Void)?
    var chord: KeyChord? { didSet { if !recording { refresh() } } }
    private var recording = false

    init() {
        super.init(frame: .zero)
        bezelStyle = .rounded
        target = self
        action = #selector(start)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    private func refresh() {
        title = recording ? "Type keys…" : (chord.map(ShortcutList.glyphs) ?? "Record")
    }

    @objc private func start() {
        recording = true
        refresh()
        HotKeys.shared.unbindAll()
        window?.makeFirstResponder(self)
    }

    private func stop() {
        recording = false
        refresh()
        WindowManager.shared.reload()          // hotkeys back
    }

    override func keyDown(with e: NSEvent) {
        guard recording else { return super.keyDown(with: e) }
        if e.keyCode == 53 { stop(); return }          // esc cancels
        var mods: Set<Modifier> = []
        if e.modifierFlags.contains(.command) { mods.insert(.cmd) }
        if e.modifierFlags.contains(.option) { mods.insert(.alt) }
        if e.modifierFlags.contains(.control) { mods.insert(.ctrl) }
        if e.modifierFlags.contains(.shift) { mods.insert(.shift) }
        guard !mods.isEmpty, let key = KeyCodes.name(for: e) else { NSSound.beep(); return }
        let c = KeyChord(modifiers: mods, key: key)
        stop()
        chord = c
        onRecord?(c)
    }

    override func resignFirstResponder() -> Bool {
        if recording { stop() }
        return super.resignFirstResponder()
    }
}

// MARK: - helpers

/// How a command is written in config.yaml.
func commandText(_ c: Command) -> String { c.configText }

/// `mod-shift-j` when the chord includes the modifier, else explicit.
func chordText(_ c: KeyChord, mod: Set<Modifier>) -> String {
    let order: [Modifier] = [.ctrl, .alt, .shift, .cmd]
    if mod.isSubset(of: c.modifiers) {
        let rest = order.filter { c.modifiers.contains($0) && !mod.contains($0) }.map { $0 == .alt ? "alt" : $0.rawValue }
        return (["mod"] + rest + [c.key]).joined(separator: "-")
    }
    return (order.filter(c.modifiers.contains).map(\.rawValue) + [c.key]).joined(separator: "-")
}

extension NSColor {
    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}


/// The bar as it would look with these settings, drawn by the bar itself with
/// made-up windows: workspace 2 in Full, Safari focused, the second of four.
private struct BarPreview: NSViewRepresentable {
    let settings: BarSettings

    func makeNSView(context: Context) -> PreviewHost { PreviewHost() }
    func updateNSView(_ v: PreviewHost, context: Context) {
        var s = settings
        s.left = [.workspaces, .layout, .title]
        s.right = []
        s.hideEmptyWorkspaces = false
        v.settings = s
    }

    final class PreviewHost: NSView {
        var settings = BarSettings() { didSet { needsLayout = true } }

        override func layout() {
            super.layout()
            subviews.forEach { $0.removeFromSuperview() }
            var c = Bar.Content()
            c.isCurrentScreen = true
            c.isFullLayout = true
            c.layout = "Full"
            c.layoutKind = .full
            c.title = "Safari"
            let counts = [3, 4, 0, 1, 0]
            // Apps you're sure to have, for the icons.
            let apps = [["com.apple.Terminal", "com.apple.Safari"], ["com.apple.Safari", "com.apple.Notes", "com.apple.Terminal"],
                        [], ["com.apple.mail"], []].map { ids in
                ids.compactMap { id in
                    NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map {
                        Bar.Tag.App(name: $0.deletingPathExtension().lastPathComponent, path: $0.path)
                    }
                }
            }
            c.tags = counts.enumerated().map { i, n in
                Bar.Tag(name: "\(i + 1)", active: i == 1, visible: i == 1, hasWindows: n > 0, count: n, apps: apps[i])
            }
            c.windows = ["Claude", "Safari", "Notes", "Terminal"].enumerated().map { i, t in
                Bar.Window(id: UInt32(i + 1), title: t, focused: i == 1)
            }
            let v = Bar.demoView(width: bounds.width, height: bounds.height, settings: settings, content: c,
                                 now: Date(), cpu: 0, memory: 0, down: 0, up: 0)
            addSubview(v)
        }
    }
}


/// One of your bar widgets: name, command, interval, icon, click.
struct CustomWidgetEditor: View {
    let name: String
    let widget: CustomWidget
    /// Names in use (a rename can't take one of them).
    let taken: Set<String>
    var onSave: (String, CustomWidget) -> Void
    var onDelete: () -> Void

    @State private var newName = ""
    @State private var run = ""
    @State private var icon = ""
    @State private var click = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: NSImage(systemSymbolName: icon, accessibilityDescription: nil) == nil ? "questionmark.square.dashed" : icon)
                    .foregroundStyle(.secondary).frame(width: 20)
                Text(name).fontWeight(.medium)
                Spacer()
                RemoveButton("Delete this widget") { onDelete() }
            }
            FieldRow("Name", text: $newName, prompt: "vpn") { save() }
            FieldRow("Command", "The bar shows the first line it prints.", text: $run,
                     prompt: "scutil --nc status 'Work VPN' | head -1", command: true) { save() }
            Stepper(value: Binding(get: { widget.interval }, set: { v in var w = widget; w.interval = v; onSave(name, w) }),
                    in: 2...3600, step: widget.interval < 10 ? 1 : 5) {
                Text("Every \(SettingsModel.yaml(widget.interval)) s")
            }
            FieldRow("Icon", "The name of an SF Symbol, Apple's icon set.", text: $icon, prompt: "lock.fill") { save() }
            FieldRow("When clicked, run", text: $click, prompt: "Nothing", command: true) { save() }
        }
        .padding(.vertical, 4)
        .onAppear {
            newName = name; run = widget.run; icon = widget.icon ?? ""; click = widget.click ?? ""
        }
    }

    private func save() {
        let n = newName.trimmingCharacters(in: .whitespaces)
        let r = run.trimmingCharacters(in: .whitespaces)
        // A name without spaces that isn't built in or taken; a command.
        guard !n.isEmpty, !n.contains(" "), BarWidget(rawValue: n)?.isBuiltIn != true, n == name || !taken.contains(n), !r.isEmpty else {
            newName = name; if r.isEmpty { run = widget.run }
            return
        }
        var w = widget
        w.run = r
        w.icon = icon.trimmingCharacters(in: .whitespaces).isEmpty ? nil : icon.trimmingCharacters(in: .whitespaces)
        w.click = click.trimmingCharacters(in: .whitespaces).isEmpty ? nil : click.trimmingCharacters(in: .whitespaces)
        guard n != name || w != widget else { return }
        onSave(n, w)
    }
}

// MARK: - explanations

/// What an ⓘ next to a setting shows: more explanation, and the docs page
/// about it ("workspaces/#pinning-workspaces-to-a-display").
struct Info {
    let text: String
    let docs: String
}

/// ⓘ: a short popover with more about a setting, and a link to the docs.
struct InfoButton: View {
    let info: Info
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: { Image(systemName: "info.circle") }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("More about this")
            .popover(isPresented: $shown, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(info.text).fixedSize(horizontal: false, vertical: true)
                    Link("Learn more", destination: URL(string: "https://kachel.app/" + info.docs)!)
                }
                .padding(14)
                .frame(width: 320)
            }
    }
}

/// A setting's title with a line of explanation under it, like System
/// Settings, and an ⓘ for more where one line isn't enough.
@ViewBuilder func explained(_ title: String, _ detail: String, info: Info? = nil) -> some View {
    if let info {
        HStack(spacing: 4) {
            Text(title)
            InfoButton(info: info)
        }
    } else {
        Text(title)
    }
    Text(detail)
}

/// A layout's picture, as in the bar: the master in the accent colour, the
/// others grey, the ones waiting behind lighter still.
struct LayoutPicture: View {
    var kind: LayoutKind
    var size = CGSize(width: 30, height: 20)

    var body: some View {
        Canvas { ctx, area in
            let gap: CGFloat = 1.5
            for cell in LayoutIcon.cells(kind) {
                let u = cell.rect
                let r = CGRect(x: u.minX * area.width, y: u.minY * area.height,
                               width: u.width * area.width, height: u.height * area.height).insetBy(dx: gap / 2, dy: gap / 2)
                let color: Color = switch cell.role {
                case .master: .accentColor
                case .window: .secondary.opacity(0.55)
                case .behind: .secondary.opacity(0.3)
                }
                // A window in front covers the ones behind it, with a thin gap.
                ctx.blendMode = .clear
                ctx.fill(Path(roundedRect: r.insetBy(dx: -gap / 2, dy: -gap / 2), cornerRadius: 2.5), with: .color(.black))
                ctx.blendMode = .normal
                ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(color))
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }
}
