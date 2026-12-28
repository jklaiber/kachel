import XCTest
@testable import KachelCore

final class AppRestartsTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let claude = "com.anthropic.claudefordesktop"

    func remembered(_ title: String, ws: Int, order: Int = 0, app: String? = nil) -> RememberedWindow {
        RememberedWindow(bundleID: app ?? claude, title: title, workspace: ws, floating: false, order: order)
    }
    func candidate(_ id: WindowID, _ title: String, pid: Int32, app: String? = nil) -> AppRestarts.Candidate {
        .init(.init(id: id, bundleID: app ?? claude, title: title), pid: pid)
    }

    func testAnAppThatRestartsAtOnceGetsItsWorkspaceBack() {
        var r = AppRestarts()
        r.windowClosed(remembered("Claude", ws: 0), pid: 100, at: t0)
        let back = r.take([candidate(7, "Claude", pid: 200)], now: t0.addingTimeInterval(8), away: nil)
        XCTAssertEqual(back[7]?.workspace, 0)
        XCTAssertTrue(r.closed.isEmpty, "used once")
    }

    func testARunningAppsNewWindowOpensWhereYouAre() {
        var r = AppRestarts()
        r.windowClosed(remembered("Notes", ws: 2), pid: 100, at: t0)
        XCTAssertEqual(r.take([candidate(7, "Notes", pid: 100)], now: t0.addingTimeInterval(3), away: nil), [:])
    }

    func testTooLateWhileYouWereHere() {
        var r = AppRestarts()
        r.windowClosed(remembered("Claude", ws: 0), pid: 100, at: t0)
        XCTAssertEqual(r.take([candidate(7, "Claude", pid: 200)], now: t0.addingTimeInterval(45), away: nil), [:])
        XCTAssertTrue(r.closed.isEmpty, "forgotten")
    }

    func testRestartedOvernightWhileLocked() {
        var r = AppRestarts()
        // Locked at 23:00; the app updated itself at 3:00; you unlock at 8:00.
        let locked = t0
        r.windowClosed(remembered("Claude", ws: 0), pid: 100, at: t0.addingTimeInterval(4 * 3600))
        let back = r.take([candidate(9, "Claude", pid: 300)], now: t0.addingTimeInterval(9 * 3600), away: locked.addingTimeInterval(4 * 3600 + 5))
        XCTAssertEqual(back[9]?.workspace, 0)
    }

    func testQuitBeforeLockingCountsToo() {
        var r = AppRestarts()
        r.windowClosed(remembered("Claude", ws: 1), pid: 100, at: t0)
        let back = r.take([candidate(9, "Claude", pid: 300)], now: t0.addingTimeInterval(3600), away: t0.addingTimeInterval(10))
        XCTAssertEqual(back[9]?.workspace, 1)
    }

    func testNotTheNextDay() {
        var r = AppRestarts()
        r.windowClosed(remembered("Claude", ws: 1), pid: 100, at: t0)
        XCTAssertEqual(r.take([candidate(9, "Claude", pid: 300)], now: t0.addingTimeInterval(20 * 3600), away: t0.addingTimeInterval(60)), [:])
    }

    func testSeveralWindowsByTitle() {
        var r = AppRestarts()
        let app = "com.googlecode.iterm2"
        r.windowClosed(remembered("build", ws: 3, app: app), pid: 50, at: t0)
        r.windowClosed(remembered("server", ws: 5, app: app), pid: 50, at: t0)
        let back = r.take([candidate(21, "server", pid: 51, app: app), candidate(22, "build", pid: 51, app: app)],
                          now: t0.addingTimeInterval(5), away: nil)
        XCTAssertEqual(back[21]?.workspace, 5)
        XCTAssertEqual(back[22]?.workspace, 3)
    }

    func testAnotherAppIsntTaken() {
        var r = AppRestarts()
        r.windowClosed(remembered("Claude", ws: 0), pid: 100, at: t0)
        XCTAssertEqual(r.take([candidate(7, "Claude", pid: 200, app: "com.other")], now: t0.addingTimeInterval(2), away: nil), [:])
        XCTAssertEqual(r.closed.count, 1)
    }

    func testOpeningItYourselfOpensItHere() {
        var r = AppRestarts()
        r.windowClosed(remembered("Claude", ws: 0), pid: 100, at: t0)
        r.forget(bundleID: claude)
        XCTAssertEqual(r.take([candidate(7, "Claude", pid: 200)], now: t0.addingTimeInterval(2), away: nil), [:])
    }

    func testANewTitleStillGoesBackWhenAllWereOnOneWorkspace() {
        var r = AppRestarts()
        r.windowClosed(remembered("Chat about lunch", ws: 0), pid: 100, at: t0)
        let back = r.take([candidate(7, "Claude", pid: 200)], now: t0.addingTimeInterval(4), away: nil)
        XCTAssertEqual(back[7]?.workspace, 0)
    }

    func testClosedInSightDoesntGoBack() {
        for away in [nil, t0.addingTimeInterval(4)] {
            var r = AppRestarts()
            r.windowClosed(remembered("Claude", ws: 0), pid: 100, at: t0, inSight: true)
            XCTAssertEqual(r.take([candidate(7, "Claude", pid: 200)], now: t0.addingTimeInterval(8), away: away), [:])
            XCTAssertTrue(r.closed.isEmpty, "used once")
        }
    }

    /// Windows in sight on 1 and out of sight on 4: each new one is matched to its own.
    func testOnlyTheOnesOutOfSightGoBack() {
        var r = AppRestarts()
        r.windowClosed(remembered("mail", ws: 0), pid: 100, at: t0, inSight: true)
        r.windowClosed(remembered("docs", ws: 3), pid: 100, at: t0)
        let back = r.take([candidate(7, "mail", pid: 200), candidate(8, "docs", pid: 200)], now: t0.addingTimeInterval(5), away: nil)
        XCTAssertEqual(back.mapValues(\.workspace), [8: 3])
    }

    func testAnUnknownTitleIsntSentOutOfSight() {
        var r = AppRestarts()
        r.windowClosed(remembered("mail", ws: 0), pid: 100, at: t0, inSight: true)
        r.windowClosed(remembered("docs", ws: 3), pid: 100, at: t0)
        XCTAssertEqual(r.take([candidate(7, "New Tab", pid: 200)], now: t0.addingTimeInterval(5), away: nil), [:])
    }
}
