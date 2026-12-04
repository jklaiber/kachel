import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// An app that didn't answer may have missed what Kachel asked of it.
final class HungAppTests: WindowManagerTestCase {
    /// Kachel parked the window while the app was frozen, but the app never
    /// got the move: when it answers again, it's parked once more.
    func testLostParkIsRedoneWhenTheAppAnswersAgain() throws {
        try start()
        let a = sys.open("test.kachel.hanger", pid: 4000)
        refresh()
        let tiled = try XCTUnwrap(a.frame)
        try run("workspace 2")
        XCTAssertTrue(isParked(a))
        a.frame = tiled                                  // the move was lost
        wm.appAnswersAgain(4000)
        XCTAssertTrue(isParked(a))
        XCTAssertFalse(Self.screen1.insetBy(dx: 2, dy: 2).contains(a.frame!), "out of sight again")
    }

    /// A floating window that did get parked keeps its remembered place: the
    /// corner must not become where it shows up next time.
    func testParkedFloatingWindowKeepsItsPlace() throws {
        try start()
        let f = sys.open("com.apple.finder", pid: 4001, frame: CGRect(x: 300, y: 200, width: 400, height: 300))
        f.hasFullscreenButton = false
        refresh()
        try run("workspace 2")
        let remembered = wm.floatRel[f.id]
        wm.appAnswersAgain(4001)
        XCTAssertEqual(wm.floatRel[f.id], remembered)
        try run("workspace 1")
        XCTAssertEqual(f.frame, CGRect(x: 300, y: 200, width: 400, height: 300))
    }

    /// An app that's just starting may not answer for a moment, and its first
    /// window isn't listed. When it answers again, Kachel looks once more.
    func testWindowOpenedWhileTheAppDidNotAnswerIsFound() throws {
        try start()
        let a = sys.open("test.kachel.launching", pid: 4002)
        sys.axHidden.insert(a.id)                        // not answering yet
        refresh()
        XCTAssertNil(workspace(of: a))
        sys.axHidden.remove(a.id)
        wm.appAnswersAgain(4002)
        clock.advance(by: 0.1)
        XCTAssertEqual(workspace(of: a), "1")
    }

    /// A move into the corner that got lost (the Mac waking up, the screen
    /// locked): the poll sees the window in sight and parks it again.
    func testLostParkIsRedoneByThePoll() throws {
        try start()
        let a = sys.open("test.kachel.sleepy", pid: 4003)
        refresh()
        let tiled = try XCTUnwrap(a.frame)
        try run("workspace 2")
        a.frame = tiled                                  // the move was lost
        wm.pollRefresh()
        XCTAssertTrue(isParked(a))
        XCTAssertFalse(Self.screen1.insetBy(dx: 2, dy: 2).contains(a.frame!), "out of sight again")
    }

    /// A window that keeps coming back isn't fought forever.
    func testWindowThatKeepsComingBackIsLeftAfterAFewTries() throws {
        try start()
        let a = sys.open("test.kachel.stubborn", pid: 4004)
        refresh()
        let tiled = try XCTUnwrap(a.frame)
        try run("workspace 2")
        let parked = a.timesParked
        for _ in 0..<6 {
            a.frame = tiled
            wm.pollRefresh()
        }
        XCTAssertEqual(a.timesParked - parked, 3)
    }

    /// A window moving while the mouse button is down is only a drag if
    /// Kachel didn't put it there (clicking the bar switches workspaces on
    /// the way, and those moves must not swap windows).
    func testOwnMovesAreNotTakenForADrag() throws {
        try start()
        let a = sys.open("test.kachel.one", pid: 4005)
        let b = sys.open("test.kachel.two", pid: 4006)
        refresh()
        XCTAssertTrue(wm.movedByKachel(a.id), "where Kachel tiled it")
        a.frame = a.frame!.offsetBy(dx: 60, dy: 30)
        XCTAssertFalse(wm.movedByKachel(a.id), "you moved it")
        try run("workspace 2")
        XCTAssertTrue(wm.movedByKachel(b.id), "parked by Kachel")
    }
}

/// Apps that don't answer for a while, with the fake's `busy`: what Kachel
/// asks of them meanwhile is lost, and it catches up when they answer.
final class BusyAppTests: WindowManagerTestCase {
    private func answers(_ pid: pid_t) {
        sys.busy.remove(pid)
        wm.appAnswersAgain(pid)
        clock.advance(by: 0.1)
    }

    /// A busy app keeps its windows on their workspaces.
    func testBusyAppKeepsItsWindows() throws {
        try start()
        let a = sys.open("test.kachel.busy", pid: 8000)
        refresh()
        try run("shift 4")
        sys.busy.insert(8000)
        refresh()
        clock.advance(by: 15)
        XCTAssertEqual(workspace(of: a), "4")
        answers(8000)
        XCTAssertEqual(workspace(of: a), "4")
    }

    /// Switching workspaces while it's busy: its window can't be parked, and
    /// is once it answers.
    func testParkingCatchesUpWhenTheAppAnswers() throws {
        try start()
        let a = sys.open("test.kachel.busy", pid: 8001)
        refresh()
        let tiled = a.frame
        sys.busy.insert(8001)
        try run("workspace 2")
        XCTAssertEqual(a.frame, tiled, "the move was lost")
        answers(8001)
        XCTAssertFalse(Self.screen1.contains(CGPoint(x: a.frame!.midX, y: a.frame!.midY)))
    }

    /// Tiling sent while it was busy (another window opened) is sent again.
    func testTilingCatchesUpWhenTheAppAnswers() throws {
        try start()
        let a = sys.open("test.kachel.busy", pid: 8002)
        refresh()
        let alone = try XCTUnwrap(a.frame)
        sys.busy.insert(8002)
        let b = sys.open("test.kachel.other", pid: 8003)
        refresh()
        XCTAssertEqual(a.frame, alone, "a didn't get its new size")
        XCTAssertLessThan(b.frame!.width, alone.width, "the other app is tiled meanwhile")
        answers(8002)
        XCTAssertEqual(a.frame!.width + b.frame!.width, alone.width, accuracy: 1)
    }

    /// A window an app opened while busy (just starting) is found when it
    /// answers (#20).
    func testWindowOpenedWhileBusyIsFound() throws {
        try start()
        sys.busy.insert(8004)
        let a = sys.open("test.kachel.starting", pid: 8004)
        refresh()
        XCTAssertNil(workspace(of: a))
        answers(8004)
        XCTAssertEqual(workspace(of: a), "1")
    }

    /// One busy app holds up nobody else.
    func testOtherAppsCarryOn() throws {
        try start()
        let a = sys.open("test.kachel.busy", pid: 8005)
        refresh()
        sys.busy.insert(8005)
        let b = sys.open("test.kachel.other", pid: 8006)
        refresh()
        try run("workspace 2")
        let c = sys.open("test.kachel.third", pid: 8007)
        refresh()
        XCTAssertEqual(workspace(of: b), "1")
        XCTAssertEqual(workspace(of: c), "2")
        XCTAssertTrue(isParked(b))
        XCTAssertEqual(workspace(of: a), "1")
    }
}
