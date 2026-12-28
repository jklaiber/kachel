import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// An app quits and comes back by itself (an update, a crash, overnight):
/// its windows go back to their workspaces, and you stay where you are.
final class AppRestartTests: WindowManagerTestCase {
    let claude = "com.anthropic.claudefordesktop"

    /// Claude on workspace 2, you on 1.
    private func claudeOnTwo() throws -> FakeWindow {
        try start()
        let c = sys.open(claude, title: "Claude", pid: 7000)
        refresh()
        wm.ss.focus(c.id)
        try run("shift 2")
        XCTAssertEqual(workspace(of: c), "2")
        return c
    }

    func testAnAppThatRestartsGoesBackToItsWorkspace() throws {
        let c = try claudeOnTwo()
        sys.close(c.id)
        refresh()
        clock.advance(by: 6)
        let again = sys.open(claude, title: "Claude", pid: 7001)
        refresh()
        XCTAssertEqual(workspace(of: again), "2")
        XCTAssertEqual(wm.ss.current.tag, "1", "you stay where you are")
        XCTAssertTrue(isParked(again), "out of sight, like the rest of workspace 2")
    }

    func testARunningAppsNewWindowOpensHere() throws {
        let c = try claudeOnTwo()
        sys.close(c.id)
        refresh()
        let another = sys.open(claude, title: "Claude", pid: 7000)
        refresh()
        XCTAssertEqual(workspace(of: another), "1")
    }

    func testMuchLaterItOpensHere() throws {
        let c = try claudeOnTwo()
        sys.close(c.id)
        refresh()
        clock.advance(by: 120)
        let again = sys.open(claude, title: "Claude", pid: 7001)
        refresh()
        XCTAssertEqual(workspace(of: again), "1")
    }

    func testRestartedWhileTheScreenWasLocked() throws {
        let c = try claudeOnTwo()
        wm.screenLocked()
        clock.advance(by: 3 * 3600)
        sys.close(c.id)
        let again = sys.open(claude, title: "Claude", pid: 7001)
        clock.advance(by: 5 * 3600)
        wm.screenUnlocked()
        refresh()
        XCTAssertEqual(workspace(of: again), "2")
        XCTAssertEqual(wm.ss.current.tag, "1")
    }

    func testItsComingToTheFrontDoesntTakeYouThere() throws {
        let c = try claudeOnTwo()
        sys.close(c.id)
        refresh()
        let again = sys.open(claude, title: "Claude", pid: 7001)
        refresh()
        sys.focused = again.id
        wm.followHiddenFocus(again.id)
        clock.advance(by: 0.5)
        XCTAssertEqual(wm.ss.current.tag, "1")
        XCTAssertEqual(workspace(of: again), "2")
    }

    func testARuleStillWins() throws {
        try start(config: "rules:\n  - app: \(claude)\n    workspace: \"5\"\n")
        let c = sys.open(claude, title: "Claude", pid: 7000)
        refresh()
        wm.ss.focus(c.id)
        try run("shift 2")
        sys.close(c.id)
        refresh()
        let again = sys.open(claude, title: "Claude", pid: 7001)
        refresh()
        XCTAssertEqual(workspace(of: again), "5")
    }

    /// System Settings shows a first window, closes it, and opens the real one
    /// from a new process, while you've gone on to another workspace.
    func testAWindowReplacedWhileItsAppStartsOpensHere() throws {
        try start()
        let settings = "com.apple.systempreferences"
        let first = sys.open(settings, title: "", pid: 7000)
        refresh()
        clock.advance(by: 3)
        sys.close(first.id)
        refresh()
        try run("workspace 2")
        try run("workspace 3")
        clock.advance(by: 5)
        let real = sys.open(settings, title: "System Settings", pid: 7001)
        refresh()
        XCTAssertEqual(workspace(of: real), "3")
        XCTAssertFalse(isParked(real))
    }

    func testQuitAndOpenedAgainOpensHere() throws {
        try start()
        let c = sys.open(claude, title: "Claude", pid: 7000)
        refresh()
        clock.advance(by: 3600)
        sys.close(c.id)
        refresh()
        try run("workspace 4")
        clock.advance(by: 5)
        let again = sys.open(claude, title: "Claude", pid: 7001)
        refresh()
        XCTAssertEqual(workspace(of: again), "4")
        XCTAssertFalse(isParked(again))
    }

    /// Its workspace was showing, but you weren't there: closed while the Mac
    /// was locked or asleep, noticed once you're back.
    func testClosedInFrontOfNobodyGoesBack() throws {
        for sleep in [false, true] {
            try start()
            let c = sys.open(claude, title: "Claude", pid: 7000)
            refresh()
            if sleep { wm.willSleep() } else { wm.screenLocked() }
            clock.advance(by: 3 * 3600)
            sys.close(c.id)
            clock.advance(by: 3600)
            if sleep { wm.didWake(); clock.advance(by: 3.5) } else { wm.screenUnlocked() }
            refresh()
            try run("workspace 2")
            clock.advance(by: 5)
            let again = sys.open(claude, title: "Claude", pid: 7001)
            refresh()
            XCTAssertEqual(workspace(of: again), "1", sleep ? "asleep" : "locked")
        }
    }
}
