import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// What the watchdog and the next start rely on.
final class RecoveryTests: WindowManagerTestCase {
    /// The watchdog hears about a window before it's moved out of sight, so a
    /// crash in between can't leave it in a corner unknown to the watchdog.
    func testWatchdogHearsBeforeAWindowIsParked() throws {
        try start()
        let a = sys.open("com.apple.Safari")
        let b = sys.open("com.apple.Notes", pid: 1001)
        refresh()
        var stillOnScreenWhenRecorded: [WindowID: Bool] = [:]
        wm.recordParked = { [unowned self] state in
            for e in state.parked where stillOnScreenWhenRecorded[e.window] == nil {
                let f = self.sys.all[e.window]?.frame ?? .zero
                stillOnScreenWhenRecorded[e.window] = Self.screen1.contains(CGPoint(x: f.midX, y: f.midY))
            }
        }
        try run("workspace 2")
        XCTAssertTrue(isParked(a) && isParked(b))
        XCTAssertEqual(stillOnScreenWhenRecorded[a.id], true, "recorded while still on screen")
        XCTAssertEqual(stillOnScreenWhenRecorded[b.id], true)
        XCTAssertFalse(Self.screen1.contains(CGPoint(x: a.frame!.midX, y: a.frame!.midY)), "and then parked")
    }

    /// A damaged state file: Kachel starts afresh, says so, and keeps every window.
    func testDamagedSavedStateStartsAfresh() throws {
        let store = MemoryStateStore()
        store.data = Data("{\"boot\": 1000, \"state\": {\"order\": [1,2".utf8)
        var lines: [String] = []
        Log.sink = { lines.append($0) }
        defer { Log.sink = nil }
        try start(displays: [Self.laptop], store: store)
        let a = sys.open("com.apple.Safari")
        wm.adoptExistingWindows()
        XCTAssertNotNil(workspace(of: a), "the window is managed")
        XCTAssertTrue(lines.contains { $0.contains("couldn't read the saved workspaces") })
    }

    /// Quitting puts the windows of hidden workspaces back on the display
    /// their workspace was last on, at a normal size; floating ones where
    /// they floated; windows in sight stay.
    func testQuitArrangesHiddenWindows() throws {
        try start(screens: [Self.screen1, Self.screen2])
        let a = sys.open("com.apple.Safari")
        let b = sys.open("com.apple.Notes", pid: 1001)
        let f = sys.open("com.apple.finder", pid: 1002, frame: CGRect(x: 300, y: 200, width: 400, height: 300))
        f.hasFullscreenButton = false
        refresh()
        try run("workspace 3")
        let c = sys.open("com.apple.TextEdit", pid: 1003)
        refresh()
        let cTiled = c.frame
        XCTAssertTrue(isParked(a) && isParked(b) && isParked(f))
        // As if workspace 1 was last shown on the second display.
        wm.lastDisplayOfWorkspace[0] = WindowManager.displayKeys(wm.screens)[1]
        wm.arrangeForQuit()
        let v = wm.screens[1].visible
        XCTAssertEqual(a.frame, Layout.restingFrame(index: 0, in: v))
        XCTAssertEqual(b.frame, Layout.restingFrame(index: 1, in: v))
        XCTAssertEqual(f.frame?.size, CGSize(width: 400, height: 300), "floating: its own size")
        XCTAssertTrue(v.contains(f.frame!))
        XCTAssertEqual(c.frame, cTiled, "in sight: stays")
        XCTAssertTrue(wm.hidden.isEmpty)
    }
}
