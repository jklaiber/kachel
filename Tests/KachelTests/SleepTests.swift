import XCTest
@testable import Kachel
@testable import KachelCore

/// Sleep, wake, lock and unlock: macOS hides windows and displays for a
/// while, and moves sent meanwhile can get lost.
final class SleepTests: WindowManagerTestCase {
    private func parkedAway(_ w: FakeWindow) -> Bool {
        isParked(w) && !Self.screen1.contains(CGPoint(x: w.frame!.midX, y: w.frame!.midY))
    }

    /// The lock screen hides every window from Accessibility: they're kept,
    /// not taken for closed.
    func testLockedScreenKeepsEveryWindow() throws {
        try start()
        let a = sys.open("test.kachel.a", pid: 7000)
        refresh()
        wm.screenLocked()
        sys.axHidden = [a.id]
        refresh()
        XCTAssertEqual(workspace(of: a), "1")
        sys.axHidden = []
        wm.screenUnlocked()
        refresh()
        XCTAssertEqual(workspace(of: a), "1")
    }

    /// Asleep, the display list means nothing (a closed lid has none): the
    /// workspaces stay put until Kachel is awake again.
    func testDisplaysAreIgnoredWhileAsleep() throws {
        try start(screens: [Self.screen1, Self.screen2])
        try run("workspace 3")
        let before = wm.ss.screenWorkspace
        let displays = sys.displays
        wm.willSleep()
        connect([])
        XCTAssertEqual(wm.ss.screenWorkspace, before)
        connect(displays)
        wm.didWake()
        clock.advance(by: 1)
        XCTAssertTrue(wm.asleep, "a moment for displays and apps to come back")
        clock.advance(by: 3)
        XCTAssertFalse(wm.asleep)
        XCTAssertEqual(wm.ss.screenWorkspace, before)
    }

    /// Going to sleep saves the workspaces, in case the Mac doesn't wake.
    func testSleepAndLockSaveTheWorkspaces() throws {
        let store = MemoryStateStore()
        try start(displays: [Screen.fake(Self.screen1, name: "A", main: true)], store: store)
        sys.open("test.kachel.a", pid: 7001)
        refresh()
        store.data = nil
        wm.willSleep()
        XCTAssertNotNil(store.data)
        store.data = nil
        wm.screenLocked()
        XCTAssertNotNil(store.data)
    }

    /// A park lost while the Mac was asleep is redone soon after waking (#21).
    func testParkLostDuringSleepIsRedoneAfterWaking() throws {
        try start()
        let a = sys.open("test.kachel.a", pid: 7002)
        refresh()
        let tiled = try XCTUnwrap(a.frame)
        try run("workspace 2")
        wm.willSleep()
        a.frame = tiled                                  // macOS put it back, or the move never arrived
        wm.pollRefresh()
        XCTAssertFalse(parkedAway(a), "nothing happens while asleep")
        wm.didWake()
        clock.advance(by: 3.5)
        wm.pollRefresh()
        XCTAssertTrue(parkedAway(a))
    }

    /// Woken up to the lock screen: Kachel waits for the unlock (#21).
    func testWakingToTheLockScreenWaitsForTheUnlock() throws {
        try start()
        let a = sys.open("test.kachel.a", pid: 7003)
        refresh()
        let tiled = try XCTUnwrap(a.frame)
        try run("workspace 2")
        wm.willSleep()
        wm.screenLocked()
        wm.didWake()
        clock.advance(by: 3.5)
        a.frame = tiled
        wm.pollRefresh()
        XCTAssertFalse(parkedAway(a), "locked: nothing is moved")
        wm.screenUnlocked()
        wm.pollRefresh()
        XCTAssertTrue(parkedAway(a))
    }

    /// The lock screen takes focus and macOS doesn't always give it back.
    func testUnlockGivesFocusBack() throws {
        try start()
        let a = sys.open("test.kachel.a", pid: 7004)
        let b = sys.open("test.kachel.b", pid: 7005)
        refresh()
        try run("focus-master")
        let focused = try XCTUnwrap(wm.ss.current.focused)
        XCTAssertTrue([a.id, b.id].contains(focused))
        wm.screenLocked()
        sys.focused = nil
        wm.screenUnlocked()
        clock.advance(by: 2)
        XCTAssertEqual(sys.focused, focused)
    }

    /// A key of yours means the screen is unlocked, also if the notification
    /// went missing.
    func testAKeyMeansUnlocked() throws {
        try start()
        wm.screenLocked()
        try run("workspace 2")
        XCTAssertFalse(wm.locked)
    }
}
