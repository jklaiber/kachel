import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// The tour: each step moves on when you do what it asks, with your own keys.
final class TourTests: WindowManagerTestCase {
    private var tour: Tour { wm.tour }

    /// Skip ahead to a step, like pressing Skip.
    private func skip(to s: Tour.Step) {
        while tour.step != s { tour.next() }
    }

    func testItRunsOnAnEmptyWorkspaceSoYourWindowsStayPut() throws {
        try start()
        let a = sys.open("test.kachel.a", pid: 5000)
        refresh()
        try run("tour")
        XCTAssertTrue(tour.isRunning)
        XCTAssertEqual(tour.step, .windows)
        XCTAssertEqual(wm.ss.current.tag, "2", "the first empty workspace")
        XCTAssertEqual(workspace(of: a), "1")
        XCTAssertEqual(tour.startedFromTag, "1")
    }

    func testOpeningTwoWindowsFinishesTheFirstStep() throws {
        try start()
        try run("tour")
        _ = sys.open("test.kachel.a", pid: 5000)
        refresh()
        XCTAssertFalse(tour.stepDone, "one isn't enough")
        _ = sys.open("test.kachel.b", pid: 5001)
        refresh()
        XCTAssertTrue(tour.stepDone)
        XCTAssertEqual(tour.step, .windows, "the check shows for a moment")
        clock.advance(by: 1)
        XCTAssertEqual(tour.step, .focus)
    }

    func testYourKeysFinishTheSteps() throws {
        try start()
        _ = sys.open("test.kachel.a", pid: 5000)
        _ = sys.open("test.kachel.b", pid: 5001)
        refresh()
        try run("tour")
        skip(to: .focus)
        try run("layout full")
        XCTAssertFalse(tour.stepDone, "not what the step asks")
        try run("focus-down")
        XCTAssertTrue(tour.stepDone)
        clock.advance(by: 1)
        try run("swap-master")
        clock.advance(by: 1)
        XCTAssertEqual(tour.step, .layout)
        try run("next-layout")
        clock.advance(by: 1)
        XCTAssertEqual(tour.step, .workspaces)
    }

    func testOtherWorkspacesMeansGoingAwayAndComingBack() throws {
        try start()
        try run("tour")                                  // on 1: it's empty
        skip(to: .workspaces)
        try run("workspace 3")
        XCTAssertFalse(tour.stepDone)
        try run("workspace 1")
        XCTAssertTrue(tour.stepDone)
    }

    func testPauseMeansPausingAndResuming() throws {
        try start()
        try run("tour")
        skip(to: .pause)
        try run("toggle-tiling")
        XCTAssertFalse(tour.stepDone, "paused: now switch it back on")
        try run("toggle-tiling")
        XCTAssertTrue(tour.stepDone)
    }

    func testWhatFinishesWhat() {
        XCTAssertTrue(Tour.finishes(.send, .barDrop))
        XCTAssertTrue(Tour.finishes(.send, .command(.shift(2))))
        XCTAssertTrue(Tour.finishes(.bar, .barClick))
        XCTAssertTrue(Tour.finishes(.overview, .overview))
        XCTAssertTrue(Tour.finishes(.search, .command(.windowSearch)))
        XCTAssertFalse(Tour.finishes(.search, .command(.focusDown)))
        XCTAssertFalse(Tour.finishes(.windows, .barClick))
    }

    func testCardsShowTheKeys() throws {
        try start()
        try run("tour")
        skip(to: .focus)
        XCTAssertEqual(tour.card.keys, ["⌥J", "⌥K"])
        skip(to: .workspaces)
        XCTAssertEqual(tour.card.keys, ["⌥2", "⌥1"], "another workspace, then back to the tour's")
    }

    func testCardsShowYourOwnKeysAndLeaveOutUnboundOnes() throws {
        try start(config: "keys:\n  mod-n: focus-down\n")
        try run("tour")
        skip(to: .focus)
        XCTAssertEqual(tour.card.keys, ["⌥N"], "focus-up has no key here")
    }

    func testDoneTakesYouBackToWhereYouWere() throws {
        try start()
        _ = sys.open("test.kachel.a", pid: 5000)
        refresh()
        try run("tour")
        XCTAssertEqual(wm.ss.current.tag, "2")
        skip(to: .finish)
        tour.endAndGoBack()
        XCTAssertFalse(tour.isRunning)
        XCTAssertEqual(wm.ss.current.tag, "1")
    }

    func testTheCommandAgainEndsIt() throws {
        try start()
        try run("tour")
        try run("tour")
        XCTAssertFalse(tour.isRunning)
    }

    func testEveryStepIsSpoken() throws {
        try start()
        var said: [String] = []
        wm.announce = { said.append($0) }
        try run("tour")
        tour.next()
        XCTAssertTrue(said.contains { $0.hasPrefix("Open a few windows.") })
        XCTAssertTrue(said.contains { $0.hasPrefix("Move between windows.") })
    }

    func testALinkStartsIt() throws {
        XCTAssertEqual(try KachelLink.command(from: URL(string: "kachel://tour")!, workspaceCount: 9), .tour)
    }
}
