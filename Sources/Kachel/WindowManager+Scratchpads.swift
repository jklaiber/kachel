import AppKit
import ApplicationServices
import KachelCore

extension WindowManager {
    // MARK: - scratchpads

    func scratchpad(named name: String) -> Scratchpad? {
        Config.current.scratchpads.first { $0.name == name }
    }

    func matches(_ w: AppWindow, _ sp: Scratchpad, checkTitle: Bool = true) -> Bool {
        var m = sp.matcher
        if !checkTitle { m.title = nil }
        return m.matches(bundleID: w.bundleID, appName: appName(of: w), title: w.title)
    }

    /// A new window that a scratchpad we just started is waiting for. Titles
    /// are often set a moment later, so only the app has to match.
    func startingScratchpad(for w: AppWindow) -> Scratchpad? {
        for (name, started) in scratchPending where clock.now.timeIntervalSince(started) < 15 {
            guard let sp = scratchpad(named: name), matches(w, sp, checkTitle: false) else { continue }
            // With a title, only the matching window counts: apps like TextEdit
            // reopen other documents at the same time. A window without a
            // title yet (set a moment later) still counts.
            if let t = sp.title, !t.isEmpty, !w.title.isEmpty, !w.title.localizedCaseInsensitiveContains(t) { continue }
            return sp
        }
        return nil
    }

    /// A scratchpad that `w` fits (app and title) and that has no window yet.
    func unclaimedScratchpad(for w: AppWindow) -> Scratchpad? {
        Config.current.scratchpads.first { sp in
            scratchWindow[sp.name].flatMap { windows[$0] } == nil && matches(w, sp)
        }
    }

    /// `id` is scratchpad `name`'s window from now on: it floats, and is put
    /// away if `putAway`.
    func claimScratchpad(_ name: String, _ id: WindowID, putAway: Bool) {
        scratchWindow[name] = id
        scratchPending[name] = nil
        scratchProblems[name] = nil
        ss.floating.insert(id)
        if putAway {
            scratchParked.insert(id)
            if ss.current.focused == id { ss.focusOther(than: id, excluding: scratchParked) }
        }
        Log.info("scratchpad \(name): window \(id)\(putAway ? ", put away" : "")")
    }

    /// At start: each scratchpad gets its window back. After a restart of
    /// Kachel the saved one (put away if it was); otherwise an open window that
    /// fits, put away, as if it had never been out (it was, before Kachel quit
    /// and brought every window back on screen).
    func claimScratchpadsAtStart(saved: [String: WindowID], parked: Set<WindowID>) {
        for sp in Config.current.scratchpads where scratchWindow[sp.name].flatMap({ windows[$0] }) == nil {
            let taken = Set(scratchWindow.values)
            if let id = saved[sp.name], !taken.contains(id), let w = windows[id], matches(w, sp, checkTitle: false) {
                claimScratchpad(sp.name, id, putAway: parked.contains(id))
            } else if let id = windows.keys.sorted().first(where: { !taken.contains($0) && matches(windows[$0]!, sp) }) {
                claimScratchpad(sp.name, id, putAway: true)
            }
        }
    }

    /// How long a started scratchpad has to show its window.
    static let scratchWait: TimeInterval = 15

    /// `run` started, but no window fit `app` and `title` in time: say so,
    /// with the likely reason (a window of the app is there, with another title).
    func scratchpadDidntAppear(_ name: String) {
        guard scratchPending[name] != nil, scratchWindow[name].flatMap({ windows[$0] }) == nil,
              let sp = scratchpad(named: name) else { return }
        scratchPending[name] = nil
        let ofApp = windows.values.filter { matches($0, sp, checkTitle: false) }
        var why = "no window of \(sp.app) appeared"
        if let t = sp.title, !t.isEmpty, !ofApp.isEmpty {
            why = "\(sp.app) has \(ofApp.count) window(s), but no title contains \"\(t)\" (use a short part, like the file name)"
            Log.info("scratchpad \(name): window titles of \(sp.app): " + ofApp.map { Log.title($0.title) }.joined(separator: ", "))
        }
        scratchProblems[name] = "scratchpad \(name): started, but \(why)"
        Log.info("scratchpad \(name): started \(Int(Self.scratchWait)) s ago, but \(why)")
        updateBar()
    }

    private func beep() { if !headless { NSSound.beep() } }

    /// Show it here if it's away (or on another workspace), put it away if
    /// it's showing here; start it if it isn't open.
    func toggleScratchpad(_ name: String) {
        guard let sp = scratchpad(named: name) else { return }
        syncFocusFromSystem(followHidden: false)
        var id = scratchWindow[name].flatMap { windows[$0] != nil ? $0 : nil }
        if id == nil {
            // Adopt an open window that fits (e.g. after a restart).
            let taken = Set(scratchWindow.values)
            id = windows.first { !taken.contains($0.key) && matches($0.value, sp) }?.key
            if let id {
                scratchWindow[name] = id
                scratchPending[name] = nil
                scratchProblems[name] = nil
            }
        }
        guard let id else {
            guard let run = sp.run else {
                Log.info("scratchpad \(name): no window and nothing to run")
                beep(); return
            }
            // Started a moment ago and its window isn't there yet: don't start
            // it again (each press would open another copy).
            if let started = scratchPending[name], clock.now.timeIntervalSince(started) < Self.scratchWait {
                Log.info("scratchpad \(name): still starting (\(Int(clock.now.timeIntervalSince(started))) s ago), not starting it again")
                beep(); return
            }
            Log.info("scratchpad \(name): starting \(run)")
            scratchPending[name] = clock.now
            scratchProblems[name] = nil
            spawn(run) { [weak self] failure in
                self?.scratchProblems[name] = "scratchpad \(name): run \(failure)"
                self?.updateBar()
            }
            clock.after(Self.scratchWait) { [weak self] in self?.scratchpadDidntAppear(name) }
            return
        }
        let here = ss.currentWorkspaceIndex
        if ss.workspaceIndex(of: id) == here, !scratchParked.contains(id) {
            Log.info("scratchpad \(name): away")
            scratchParked.insert(id)
            // Back to the window you used before the scratchpad.
            let previous = mru.first { $0 != id && !scratchParked.contains($0) && ss.workspaceIndex(of: $0) == here }
            if let previous { ss.focus(previous) } else { ss.focusOther(than: id, excluding: scratchParked) }
            render()
        } else {
            Log.info("scratchpad \(name): here")
            if ss.workspaceIndex(of: id) != here { ss.shift(id, to: here) }
            ss.floating.insert(id)
            showScratchpad(id, sp)
            render()
        }
    }

    /// Where scratchpads show on display `s`: where tiled windows go, so a
    /// scratchpad against an edge lines up with them (the outer padding, none
    /// on the built-in display if so set).
    func scratchpadArea(_ s: Int) -> CGRect {
        let cfg = Config.current, scr = screens[s]
        var pad = CGFloat(cfg.padding ?? cfg.gap)
        if !cfg.builtinPadding, scr.builtin { pad = 0 }
        return scr.visible.insetBy(dx: pad, dy: pad)
    }

    /// Float it at its size and position on the current screen, and focus it.
    func showScratchpad(_ id: WindowID, _ sp: Scratchpad) {
        scratchParked.remove(id)
        guard ss.currentScreen < screens.count, let w = windows[id] else { return }
        w.setFrame(sp.frame(in: scratchpadArea(ss.currentScreen)))
        hidden.remove(id)
        ss.focus(id)
    }

    /// The window you last used (Kachel's own windows don't count), for the
    /// settings window's "from the focused window" buttons.
    func focusedWindowInfo() -> (app: String, title: String)? {
        guard let f = ss.current.focused, let w = windows[f] else { return nil }
        return (w.bundleID ?? appName(of: w), w.title)
    }
}
