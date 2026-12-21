import AppKit
import KachelCore

extension WindowManager {
    // MARK: - the bar menu (mod-d)

    func toggleMenu() {
        if barMenu.isOpen { barMenu.close(); return }
        syncFocusFromSystem(followHidden: false)
        openBarMenu(items: openWindows() + Self.installedApps() + menuCommandsAndScripts(), prompt: "", picking: false) { [unowned self] outcome in
            switch outcome {
            case .run(let item, let args):
                switch item.kind {
                case .window, .result: break            // windows come and go; sums too
                default: self.rememberMenuUse(item)
                }
                self.runMenuItem(item, arguments: args)
            case .bring(let item):
                if case .window(let id, _, _, _, _) = item.kind { self.bringWindow(id) } else { self.focusCurrent() }
            case .text, .cancelled:
                self.focusCurrent()
            }
        }
    }

    /// `kachel menu`: pick one of `lines` in the bar; nil when you pressed esc.
    func pickFromMenu(prompt: String, lines: [String], done: @escaping (String?) -> Void) {
        openBarMenu(items: lines.map { Launcher.Item(title: $0, kind: .choice) }, prompt: prompt, picking: true) { [unowned self] outcome in
            self.focusCurrent()
            if case .text(let t) = outcome { done(t) } else { done(nil) }
        }
    }

    func openBarMenu(items: [Launcher.Item], prompt: String, picking: Bool, oneKey: Bool = false, placeholder: String? = nil,
                     done: @escaping (BarMenu.Outcome) -> Void) {
        syncFocusFromSystem(followHidden: false)
        guard let host = menuHost() else { done(.cancelled); return }
        barMenu.icon = { [unowned self] in self.menuIcon($0) }
        barMenu.open(items: items, prompt: prompt, recent: picking ? [] : menuRecent, picking: picking, oneKey: oneKey,
                     placeholder: placeholder, host: host) { outcome in
            // After the panel is gone and focus can go back.
            DispatchQueue.main.async { done(outcome) }
        }
    }

    /// Kachel's commands and your scripts, as the menu offers them.
    func menuCommandsAndScripts() -> [Launcher.Item] {
        let cfg = Config.current
        return Launcher.commands(workspaces: cfg.workspaces, scratchpads: cfg.scratchpads.map(\.name), layouts: cfg.layouts,
                                 screens: screens.count, keepAwake: cfg.bar.keepAwakeMinutes, projects: cfg.projects.map(\.name))
            + Self.scripts(in: cfg.menuScripts)
    }

    /// Your windows, last used first (put-away scratchpads aside).
    func openWindows() -> [Launcher.Item] {
        let focused = ss.current.focused
        var apps: [pid_t: NSRunningApplication] = [:]
        var out: [(Launcher.Item, Int)] = []
        for (i, ws) in ss.workspaces.enumerated() {
            for id in ws.windows where !scratchParked.contains(id) {
                guard let w = windows[id] else { continue }
                let app = apps[w.pid] ?? NSRunningApplication(processIdentifier: w.pid)
                apps[w.pid] = app
                let name = app?.localizedName ?? w.bundleID ?? "?"
                out.append((.window(id: id, pid: w.pid, app: name, title: w.title, workspace: ws.tag, focused: id == focused),
                            mru.firstIndex(of: id) ?? mru.count + i))
            }
        }
        return out.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// The bar of the display you're on; without a bar, a strip of its size
    /// where it would be (along the bottom).
    private func menuHost() -> BarMenu.Host? {
        guard ss.currentScreen < screens.count else { return nil }
        if let h = bar.menuHost(ss.currentScreen) { return h }
        let cfg = Config.current.bar
        let v = screens[ss.currentScreen].nsVisible
        let h = Bar.height(for: cfg)
        let frame = NSRect(x: v.minX, y: v.minY, width: v.width, height: h)
        return BarMenu.Host(frame: frame, appearance: nil, fill: .blur, fontSize: CGFloat(cfg.fontSize)) { _ in }
    }

    func runMenuItem(_ item: Launcher.Item, arguments: [String]) {
        switch item.kind {
        case .app(let path):
            // Opened on purpose: it opens here, not where it was before it quit.
            if let id = Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier { appRestarts.forget(bundleID: id) }
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init()) { _, error in
                if let error { Log.info("bar menu: could not open \(path): \(error.localizedDescription)") }
            }
        case .command(let text):
            focusCurrent()
            do {
                perform(try Settings.parseCommand(text, workspaceCount: Config.current.workspaces.count, context: "menu"))
            } catch {
                Log.info("bar menu: \(error)")
            }
        case .script(let s):
            focusCurrent()
            let executable = FileManager.default.isExecutableFile(atPath: s.path)
            let line = Launcher.shellLine(s, arguments: arguments, executable: executable)
            MenuShell.run(line) { [weak self] status, out, err in
                let said = Launcher.lastLine(out)
                if status != 0 {
                    let why = Launcher.lastLine(err)
                    Log.info("bar menu: \(s.title) exited with \(status)\(why.isEmpty ? "" : ": \(why)")")
                    // A failure shows even from a silent script: you'd wonder otherwise.
                    self?.say(said.isEmpty ? (why.isEmpty ? "failed (exit \(status))" : why) : said, from: s.title)
                } else if !s.silent, !said.isEmpty {
                    self?.say(said, from: s.title)
                }
            }
        case .window(let id, _, _, _, _):
            goToWindow(id)
        case .webSearch(let text):
            if let url = Launcher.searchURL(text) { NSWorkspace.shared.open(url) }
        case .shell(let line):
            focusCurrent()
            Log.info("bar menu: running a line you typed")
            MenuShell.run(line, timeout: 30) { [weak self] status, out, err in
                let said = (status == 0 ? out : err.isEmpty ? out : err).split(separator: "\n").first.map(String.init) ?? ""
                self?.say(said.isEmpty ? (status == 0 ? "done" : "failed (exit \(status))") : said, from: "›_")
            }
        case .result(let value):
            copyText(value)
            focusCurrent()
            say("\(value) copied", from: "=")
        case .choice:
            focusCurrent()
        }
    }

    /// A line in the bar of the display you're on, for a few seconds.
    func say(_ text: String, from title: String) {
        if let onSay { onSay(title, text); return }
        guard let host = menuHost() else { return }
        barMenu.show(message: text, from: title, host: host)
    }

    // MARK: what's in it

    /// Apps in the usual places (and one folder deeper, like Utilities or
    /// Home Manager's), one each.
    static func installedApps() -> [Launcher.Item] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let roots = ["/Applications", "/System/Applications", "\(home)/Applications", "/System/Library/CoreServices/Applications"]
        var seen = Set<String>(), out: [Launcher.Item] = []
        func add(_ path: String) {
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            let id = Bundle(url: url)?.bundleIdentifier ?? url.path
            guard seen.insert(id).inserted else { return }
            let name = fm.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
            out.append(Launcher.Item(title: name, kind: .app(path: path)))
        }
        for root in roots {
            for name in (try? fm.contentsOfDirectory(atPath: root)) ?? [] where !name.hasPrefix(".") {
                let path = root + "/" + name
                if name.hasSuffix(".app") { add(path); continue }
                // Home Manager Trampolines hand on no arguments, and Apps has them too.
                guard !name.contains("Trampolines") else { continue }
                var dir: ObjCBool = false
                guard fm.fileExists(atPath: path, isDirectory: &dir), dir.boolValue else { continue }
                for inner in (try? fm.contentsOfDirectory(atPath: path)) ?? [] where inner.hasSuffix(".app") {
                    add(path + "/" + inner)
                }
            }
        }
        add("/System/Library/CoreServices/Finder.app")
        return out
    }

    /// Every file in these folders is a script (dot files aside).
    static func scripts(in folders: [String]) -> [Launcher.Item] {
        let fm = FileManager.default
        var out: [Launcher.Item] = []
        for folder in folders {
            let dir = (folder as NSString).expandingTildeInPath
            for name in ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted() where !name.hasPrefix(".") {
                let path = dir + "/" + name
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue,
                      let data = fm.contents(atPath: path), data.count < 512 * 1024 else { continue }
                let s = Launcher.script(path: path, text: String(decoding: data.prefix(16 * 1024), as: UTF8.self))
                out.append(Launcher.Item(title: s.title, kind: .script(s)))
            }
        }
        return out
    }

    private func menuIcon(_ item: Launcher.Item) -> NSImage? {
        if let i = menuIcons[item.key] { return i }
        let img: NSImage?
        switch item.kind {
        case .app(let path): img = NSWorkspace.shared.icon(forFile: path)
        case .command: img = NSImage(systemSymbolName: "square.grid.3x3.square", accessibilityDescription: nil)
        case .script: img = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
        case .window(_, let pid, _, _, _): img = NSRunningApplication(processIdentifier: pid)?.icon
        case .result: img = NSImage(systemSymbolName: "equal.square", accessibilityDescription: nil)
        case .webSearch: img = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        case .shell: img = NSImage(systemSymbolName: "apple.terminal", accessibilityDescription: nil)
        case .choice: img = nil
        }
        img?.size = NSSize(width: 32, height: 32)
        menuIcons[item.key] = img
        return img
    }

    // MARK: used lately

    private static let recentKey = "barMenuRecent"
    var menuRecent: [String] { UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? [] }

    private func rememberMenuUse(_ item: Launcher.Item) {
        var r = menuRecent.filter { $0 != item.key }
        r.insert(item.key, at: 0)
        UserDefaults.standard.set(Array(r.prefix(30)), forKey: Self.recentKey)
    }
}
