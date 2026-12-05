import AppKit
import ApplicationServices
import KachelCore

extension WindowManager {
    // MARK: - mouse resize of the master split

    func waitForMouseUp() {
        guard !waitingForMouseUp else { return }
        waitingForMouseUp = true
        func check() {
            clock.after(0.08) { [unowned self] in
                guard self.system.mouseButtons & 1 == 0 else {
                    if let id = self.mouseMoved, self.mouseResized == nil { self.previewDrop(id) }
                    check()
                    return
                }
                self.waitingForMouseUp = false
                if self.mouseMoved != nil { self.showDrop?(nil, self.mouseMoved!, self.system.pointer) }
                // Resizing from the left/top edge also moves the window: a resize wins.
                if let id = self.mouseResized { self.applyMouseResize(id) }
                else if let id = self.mouseMoved { self.applyMouseMove(id) }
                self.mouseResized = nil
                self.mouseMoved = nil
            }
        }
        check()
    }

    /// Turn the window's new size into the workspace's master ratio, then
    /// re-tile so the other windows make room. Anything that isn't a split
    /// (Full, Column, floating) just snaps back.
    func applyMouseResize(_ id: WindowID) {
        guard let wsIndex = ss.workspaceIndex(of: id), !floatsNow(id),
              let s = ss.screen(ofWorkspace: wsIndex), s < screens.count,
              let frame = windows[id]?.frame else { return }
        let ws = ss.workspaces[wsIndex]
        let tiled = tiledWindows(ws)
        guard let i = tiled.firstIndex(of: id) else { render(); return }
        let kind = ws.effectiveLayout
        let (area, gap) = tileArea(s, count: tiled.count)
        let before = expected[id] ?? frame
        expected[id] = nil                          // you moved it: send its place again
        let dw = abs(frame.width - before.width), dh = abs(frame.height - before.height)
        // Which way the split runs vs. which way windows share a column.
        let splitChanged = kind == .mirrorTall ? dh > 4 : dw > 4
        let columnChanged = (kind == .mirrorTall || kind == .column) ? dw > 4 : dh > 4
        if splitChanged, let r = Layout.ratio(afterResizing: frame, index: i, count: tiled.count, kind: kind,
                                              in: area, nMaster: ws.nMaster, gap: gap) {
            Log.info("mouse resize: workspace \(ws.tag) ratio \(String(format: "%.2f", ws.ratio)) → \(String(format: "%.2f", r))")
            ss.setRatio(r, workspace: wsIndex)
            Haptics.tap()
        }
        if columnChanged, let w = Layout.weights(afterResizing: frame, index: i, count: tiled.count, kind: kind,
                                                 in: area, nMaster: ws.nMaster, ratio: ss.workspaces[wsIndex].ratio,
                                                 gap: gap, weights: tiled.map { ws.weights[$0] ?? 1 }) {
            Log.info("mouse resize: window \(id) share \(String(format: "%.2f", w[i])) in its column")
            ss.setWeights(Dictionary(uniqueKeysWithValues: zip(tiled, w)), workspace: wsIndex)
        }
        render()
    }

    // MARK: - trackpad swipes

    func updateGestures() {
        let g = Config.current.gestures
        let g2 = Gestures.shared
        g2.onSwipe = { [unowned self] dir in self.swiped(dir) }
        if managing && g.enabled { g2.start(fingers: g.fingers) } else { g2.stop() }
    }

    /// A swipe acts on the screen under the pointer, like the macOS one.
    func swiped(_ dir: Gestures.Direction) {
        guard managing, !switcher.isOpen, !rulePicker.isOpen else { return }
        Haptics.tap()
        let g = Config.current.gestures
        // With natural scrolling off, macOS flips its Spaces swipe; so do we.
        let natural = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
        let flip = g.direction == .reversed || (g.direction == .auto && !natural)
        var dir = dir
        if flip {
            switch dir {
            case .left: dir = .right
            case .right: dir = .left
            case .up: dir = .down
            case .down: dir = .up
            }
        }
        let cmd: Command?
        switch dir {
        case .left: cmd = g.left
        case .right: cmd = g.right
        case .up: cmd = g.up
        case .down: cmd = g.down
        }
        guard let cmd else { return }
        syncFocusFromSystem(followHidden: false)
        if let s = screenIndex(containing: system.pointer) { ss.focusScreen(s) }
        switch cmd {
        case .workspaceNext, .workspacePrev:
            let d = cmd == .workspaceNext ? +1 : -1
            let here = ss.currentScreen
            guard let target = ss.cycleTarget(d, skipEmpty: g.skipEmpty,
                                              allowed: { self.assignedScreen(of: $0).map { $0 == here } ?? true }) else {
                Log.info("swipe \(dir.rawValue): no other workspace to go to")
                return
            }
            Log.info("swipe \(dir.rawValue): workspace \(ss.workspaces[target].tag) on screen \(ss.currentScreen)")
            ss.greedyView(target)
            render()
        default:
            Log.info("swipe \(dir.rawValue): \(cmd)")
            perform(cmd)
        }
    }

    /// Where a window dragged to `drop` goes (Amethyst's mouse-swaps-windows,
    /// plus the bar): onto a workspace in the bar, it moves there; onto
    /// another tiled window, the two swap (also across screens); onto an
    /// empty part of another screen, it moves to that screen's workspace.
    /// nil: it snaps back.
    func dropTarget(for id: WindowID, at drop: CGPoint) -> DropTarget? {
        guard let from = ss.workspaceIndex(of: id), !floatsNow(id) else { return nil }
        if let ws = barWorkspace?(drop) { return ws == from ? nil : .workspace(ws) }
        guard let s = screenIndex(containing: drop), s < ss.screenWorkspace.count else { return nil }
        let wsIndex = ss.screenWorkspace[s]
        if let t = ss.workspaces[wsIndex].windows.first(where: { t in
            t != id && !floatsNow(t) && (expected[t] ?? windows[t]?.frame)?.contains(drop) == true
        }) { return .swap(t) }
        return wsIndex != from ? .screen(wsIndex) : nil
    }

    /// While the window is still held: show where it would go.
    func previewDrop(_ id: WindowID) {
        let p = system.pointer
        showDrop?(dropTarget(for: id, at: p), id, p)
    }

    /// The preview itself: a workspace lights up in the bar, or a box shows
    /// the window it would swap with or the display it would move to.
    func drawDrop(_ target: DropTarget?, dragged: WindowID, pointer: CGPoint) {
        bar.highlightDrop(target?.workspace, at: pointer, dragging: system.mouseButtons & 1 != 0)
        switch target {
        case .swap(let t):
            if let f = expected[t] ?? windows[t]?.frame { dropPreview.show(f, above: t, dragged: dragged) }
            else { dropPreview.hide() }
        case .screen(let ws):
            if let s = ss.screen(ofWorkspace: ws), s < screens.count {
                let g = CGFloat(Config.current.gap)
                dropPreview.show(screens[s].visible.insetBy(dx: g, dy: g), above: nil, dragged: dragged)
            } else { dropPreview.hide() }
        case .workspace, nil:
            dropPreview.hide()
        }
    }

    /// A tiled window was dragged and dropped: see dropTarget.
    func applyMouseMove(_ id: WindowID) {
        guard ss.workspaceIndex(of: id) != nil, !floatsNow(id) else { return }
        let drop = system.pointer
        let target = dropTarget(for: id, at: drop)
        expected[id] = nil                          // you moved it: send its place again
        if target != nil { Haptics.tap() }
        switch target {
        case .workspace(let ws):
            Log.info("mouse drag: window \(id) → workspace \(ss.workspaces[ws].tag) (bar)")
            ss.shift(id, to: ws)
            tour.saw(.barDrop)
            if Config.current.followMovedWindows {
                show(ws)                    // go with it, like the shift command
                ss.focus(id)
            }
        case .swap(let t):
            Log.info("mouse drag: swap window \(id) with \(t)")
            ss.swap(id, t)
            ss.focus(id)
        case .screen(let ws):
            Log.info("mouse drag: window \(id) → workspace \(ss.workspaces[ws].tag)")
            ss.shift(id, to: ws)
            ss.focus(id)
        case nil:
            if screenIndex(containing: drop) != nil { ss.focus(id) }
        }
        render()
    }

    // MARK: - focus follows mouse


    /// The pointer moved: once it rests (120 ms), focus the window under it.
    /// Resting avoids focusing every window the pointer passes over.
    func pointerMoved() {
        guard Config.current.focusFollowsMouse else { return }
        hoverGeneration += 1
        let mine = hoverGeneration
        clock.after(0.12) { [unowned self] in
            guard self.hoverGeneration == mine else { return }     // it moved on meanwhile
            self.focusWindowUnderPointer()
        }
    }

    func focusWindowUnderPointer() {
        guard managing, system.mouseButtons == 0, !switcher.isOpen, !rulePicker.isOpen, !asleep, !locked else { return }
        let p = system.pointer
        // Only inside the tiling area: not over the bar, the menu bar or the Dock.
        guard screens.contains(where: { $0.visible.contains(p) }) else { return }
        // The topmost normal window under the pointer, front to back.
        for info in system.onScreenWindows() where info.frame.contains(p) {
            let n = info.id
            // The first window there decides: if it isn't one of ours, leave focus alone.
            guard let w = windows[n], ss.workspaceIndex(of: n) != nil, !hidden.contains(n),
                  n != ss.current.focused || focusedSystemWindow() != n else { return }
            ss.focus(n)
            touch(n)
            ignoreFocusEventsUntil = clock.now.addingTimeInterval(0.3)
            w.focus()
            updateBar()
            updateBorder()
            return
        }
    }
}
