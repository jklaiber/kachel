import AppKit
import KachelCore

extension WindowManager {
    // MARK: - back to the last window

    /// The window you were in before, wherever it is; again to come back.
    func windowBack() {
        syncFocusFromSystem(followHidden: false)
        let here = ss.current.focused
        guard let id = mru.first(where: { $0 != here && windows[$0] != nil && !scratchParked.contains($0)
                                         && ss.workspaceIndex(of: $0) != nil }) else {
            NSSound.beep()
            return
        }
        Log.info("window-back: to window \(id)")
        goToWindow(id)
    }

    // MARK: - marks

    /// Mark the focused window with `letter`, or ask for one in the bar.
    func mark(_ letter: String?) {
        syncFocusFromSystem(followHidden: false)
        guard let id = ss.current.focused, windows[id] != nil else { NSSound.beep(); return }
        guard let letter else {
            openBarMenu(items: markItems(), prompt: "Mark as", picking: true, oneKey: true, placeholder: "a letter") { [unowned self] outcome in
                self.focusCurrent()
                if case .text(let t) = outcome, let l = Self.markLetter(t) { self.mark(l, id) } else if case .text = outcome { NSSound.beep() }
            }
            return
        }
        mark(letter, id)
    }

    private func mark(_ letter: String, _ id: WindowID) {
        marks = marks.filter { $0.value != id }        // one letter per window
        marks[letter] = id
        Log.info("mark \(letter): window \(id) (\(windows[id].map(appName) ?? "?"))")
        say("Marked as \(letter)", from: "'")
    }

    /// Go to the window marked `letter`, or ask which in the bar.
    func jumpToMark(_ letter: String?) {
        guard let letter else {
            guard !marks.isEmpty else { say("No marks yet: mark a window first", from: "'"); return }
            openBarMenu(items: markItems(), prompt: "Go to mark", picking: true, oneKey: true, placeholder: "its letter") { [unowned self] outcome in
                if case .text(let t) = outcome, let l = Self.markLetter(t) { self.jumpToMark(l) } else { self.focusCurrent() }
            }
            return
        }
        guard let id = marks[letter], windows[id] != nil, ss.workspaceIndex(of: id) != nil else {
            NSSound.beep()
            focusCurrent()
            return
        }
        Log.info("jump-to-mark \(letter): window \(id)")
        goToWindow(id)
    }

    /// The marks there are, for the bar: "a  Safari".
    func markItems() -> [Launcher.Item] {
        marks.sorted { $0.key < $1.key }.compactMap { letter, id in
            guard let w = windows[id] else { return nil }
            let title = w.title.isEmpty ? appName(of: w) : "\(appName(of: w)) — \(w.title)"
            return Launcher.Item(title: "\(letter)  \(title)", kind: .choice)
        }
    }

    /// The letter in what was typed or picked: "a" or "a  Safari".
    static func markLetter(_ text: String) -> String? {
        guard let c = text.first, c.isLetter else { return nil }
        return String(c).lowercased()
    }

    // MARK: - projects

    /// Open a project's apps on their workspaces (see `projects:`): what
    /// isn't running starts, what is moves there; layouts are set. You stay
    /// where you are.
    func openProject(_ name: String) {
        let cfg = Config.current
        guard let p = cfg.project(named: name) else {
            say("No project called \(name) (see projects: in config.yaml)", from: "up")
            return
        }
        syncFocusFromSystem(followHidden: false)
        projectPending.removeAll { $0.until < clock.now }
        var started: [String] = []
        for place in p.places {
            guard let ws = cfg.workspaceIndex(named: place.workspace) else { continue }
            if let l = place.layout { ss.on(workspace: ws) { $0.setLayout(l) } }
            for app in place.open {
                let mine = windows.filter { id, w in
                    !scratchParked.contains(id) && isApp(app, w)
                }
                for (id, _) in mine.sorted(by: { $0.key < $1.key }) where ss.workspaceIndex(of: id) != ws {
                    ss.shift(id, to: ws)
                }
                guard mine.isEmpty else { continue }
                // Not open yet: its windows go there when they appear.
                projectPending.append(ProjectWait(app: app, workspace: ws, until: clock.now.addingTimeInterval(60)))
                guard let url = Self.appURL(app) else {
                    Log.info("project \(p.name): no app called \(app)")
                    continue
                }
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                if launchesApps { NSWorkspace.shared.openApplication(at: url, configuration: config) }
                started.append(url.deletingPathExtension().lastPathComponent)
            }
            for r in place.run {
                if let app = r.app {
                    // Its next new window goes there, the app's others stay put. An app
                    // that has to start first gets a minute, one that's open 10 s.
                    let open = windows.values.contains { isApp(app, $0) }
                    let wait: TimeInterval = open ? 10 : 60
                    let w = ProjectWait(app: app, workspace: ws, until: clock.now.addingTimeInterval(wait), once: true)
                    projectPending.append(w)
                    // No window came: say so, a command that opens none is easy to miss.
                    let project = p.name, command = r.command
                    clock.after(wait + 0.5) { [weak self] in
                        guard let self, let i = self.projectPending.firstIndex(where: { $0.id == w.id }) else { return }
                        self.projectPending.remove(at: i)
                        Log.info("project \(project): no new \(app) window came from \(command)")
                        self.say("\(project): no new \(app) window came (the command opened none?)", from: "up")
                    }
                    if !started.contains(app) { started.append(app) }
                }
                runProjectCommand(r.command, p.name)
            }
        }
        Log.info("project \(p.name): \(started.isEmpty ? "everything was open" : "opening \(started.joined(separator: ", "))")")
        render()
        say(started.isEmpty ? "\(p.name): in place" : "\(p.name): opening \(started.joined(separator: ", "))", from: "up")
    }

    /// The workspace a project wants this new window on.
    /// `take`: this window is placed now, so a command's wait is used up
    /// (false only asks).
    func projectWorkspace(for w: AppWindow, take: Bool = true) -> Int? {
        guard !projectPending.isEmpty else { return nil }
        projectPending.removeAll { $0.until <= clock.now }
        guard let i = projectPending.firstIndex(where: { isApp($0.app, w) }) else { return nil }
        let ws = projectPending[i].workspace
        if take, projectPending[i].once { projectPending.remove(at: i) }   // a command's one window
        return ws
    }

    /// Is `w` a window of `app` (a bundle ID, or a name: as the app calls
    /// itself, "iTerm2", or as in Finder, "iTerm")?
    func isApp(_ app: String, _ w: AppWindow) -> Bool {
        if Project.same(app, bundleID: w.bundleID, appName: appName(of: w)) { return true }
        let file = NSRunningApplication(processIdentifier: w.pid)?.bundleURL?.deletingPathExtension().lastPathComponent
        return file.map { $0.lowercased() == app.lowercased() } ?? false
    }

    /// An app by bundle ID or name.
    static func appURL(_ app: String) -> URL? {
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) { return u }
        for item in installedApps() where item.title.lowercased() == app.lowercased() {
            if case .app(let path) = item.kind { return URL(fileURLWithPath: path) }
        }
        return nil
    }
}
