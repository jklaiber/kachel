import AppKit
import ApplicationServices
import KachelCore

extension WindowManager {
    // MARK: - state across restarts

    static let stateURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Kachel/state.json")

    func saveSnapshot() {
        do {
            try store.save(JSONEncoder().encode(SavedState(boot: system.bootTime, state: ss.snapshot, memory: lastMemory,
                                                           scratchpads: scratchWindow, scratchParked: Array(scratchParked),
                                                           setups: setupMemory)))
        } catch {
            Log.info("could not save state: \(error)")
        }
    }

    func loadSaved() -> SavedState? {
        guard let data = store.load() else { return nil }
        do {
            return try JSONDecoder().decode(SavedState.self, from: data)
        } catch {
            // Starts afresh: every window joins the workspace on its display.
            Log.info("couldn't read the saved workspaces (\(error.localizedDescription)): starting afresh")
            return nil
        }
    }

    struct SavedState: Codable {
        var boot: Double
        var state: StackSet.Snapshot
        /// Older saved states lack it.
        var memory: [RememberedWindow]?
        /// Which window each scratchpad is, and which are put away (window IDs:
        /// only good while the Mac hasn't restarted). Older saved states lack them.
        var scratchpads: [String: WindowID]?
        var scratchParked: [WindowID]?
        /// How you left each setup with `remember`. Older saved states lack it.
        var setups: [String: SetupMemory]?
    }

    /// Where every managed window is, by app and (hashed) title.
    func rememberWindows() {
        var out: [RememberedWindow] = []
        for (i, ws) in ss.workspaces.enumerated() {
            for (order, id) in ws.windows.enumerated() {
                guard let w = windows[id], let app = w.bundleID, !scratchWindow.values.contains(id) else { continue }
                out.append(RememberedWindow(bundleID: app, title: w.title, workspace: i,
                                            floating: ss.floating.contains(id), order: order))
            }
        }
        lastMemory = out
    }

    /// After a restart: which of these windows had a place before.
    func takeRemembered(_ found: [WindowID: AppWindow]) -> [WindowID: RememberedWindow] {
        guard !remembered.isEmpty, !found.isEmpty else { return [:] }
        guard clock.now < rememberUntil else {
            Log.info("after a restart: \(remembered.count) remembered windows didn't come back")
            remembered = []
            return [:]
        }
        let candidates = found.compactMap { id, w in
            w.bundleID.map { WindowMemory.Candidate(id: id, bundleID: $0, title: w.title) }
        }
        return WindowMemory.match(candidates, in: &remembered)
    }

    /// A window back on the workspace it was on before the restart, in its old place.
    func putBack(_ id: WindowID, _ m: RememberedWindow, why: String = "the restart") {
        let ws = min(m.workspace, ss.workspaces.count - 1)
        if m.floating { ss.floating.insert(id) }
        ss.insert(id, into: ws)
        restoredOrder[id] = m.order
        ss.order(workspace: ws) { self.restoredOrder[$0] }
        Log.info("window \(id) (\(windows[id].map(appName) ?? m.bundleID)) back on workspace \(ss.workspaces[ws].tag) after \(why)")
    }

    /// Last resort when Kachel is crashing: put parked windows back on screen
    /// (AeroSpace does the same). Not async-signal-safe, but it's the end anyway.
    func emergencyRestore() {
        restoreAllWindows()
        AppResponsiveness.shared.flush(timeout: 1.0)
    }

    /// Quitting for good: windows of workspaces that aren't showing come back
    /// on the display their workspace was last on (or the main one), at a
    /// normal size, as if no tiling had been going on; floating ones where they
    /// floated. Windows in sight stay where they are.
    func arrangeForQuit() {
        for (_, m) in minimizedByUs { m.window.setMinimized(false) }
        minimizedByUs.removeAll()
        guard !screens.isEmpty else { restoreAllWindows(); return }
        let keys = Self.displayKeys(screens)
        let main = screens.firstIndex(where: \.main) ?? 0
        var count: [Int: Int] = [:]
        for (wsIndex, ws) in ss.workspaces.enumerated() {
            let s = lastDisplayOfWorkspace[wsIndex].flatMap { keys.firstIndex(of: $0) } ?? main
            let v = screens[s].visible
            for id in ws.windows where hidden.contains(id) {
                guard let w = windows[id] else { continue }
                if floatsNow(id), let rel = floatRel[id] {
                    var f = rel.offsetBy(dx: v.minX, dy: v.minY)
                    f.origin.x = min(max(f.minX, v.minX), v.maxX - min(f.width, v.width))
                    f.origin.y = min(max(f.minY, v.minY), v.maxY - min(f.height, v.height))
                    w.setFrame(f)
                } else {
                    w.setFrame(Layout.restingFrame(index: count[s, default: 0], in: v))
                    count[s, default: 0] += 1
                }
                hidden.remove(id)
            }
        }
        restoreAllWindows()                         // anything else still out of sight
    }

    /// Never leave windows stranded in a corner when we exit.
    func restoreAllWindows() {
        for (_, m) in minimizedByUs { m.window.setMinimized(false) }
        minimizedByUs.removeAll()
        guard let scr = screens.first else { return }
        var offset: CGFloat = 0
        for id in hidden {
            guard let w = windows[id] else { continue }
            w.move(to: CGPoint(x: scr.visible.minX + 40 + offset, y: scr.visible.minY + 40 + offset))
            offset = (offset + 24).truncatingRemainder(dividingBy: 240)
        }
        hidden.removeAll()
    }
}
