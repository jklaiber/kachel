import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// The newer features cost nothing while nothing happens, touch only the
/// windows they're about, and keep what they remember small, however long
/// Kachel runs. Counted, like PerformanceTests, not timed, except the menu,
/// which must keep up with typing.
final class NewFeaturePerformanceTests: WindowManagerTestCase {
    private var writes: Int { sys.all.values.map(\.writes).reduce(0, +) }

    private let project = """
        projects:
          work:
            - workspace: "1"
              open: [com.example.app0, com.example.app1]
              layout: tall
            - workspace: "3"
              open: [com.example.mail]
              layout: column
        """

    /// Three windows on 1, an app's window on 2; settled, you on 1.
    private func settled(config: String = "") throws -> (here: [FakeWindow], away: FakeWindow) {
        try start(config: config)
        let here = (0..<3).map { sys.open("com.example.app\($0)", pid: pid_t(4000 + $0)) }
        let away = sys.open("com.example.chat", title: "Chat", pid: 4100)
        refresh()
        wm.ss.focus(away.id)
        try run("shift 2")
        clock.advance(by: 5)
        wm.pollRefresh()
        return (here, away)
    }

    /// The fastest of a few runs: a busy machine (CI) can slow down one of them,
    /// code that got slower slows them all.
    private func fastest(of runs: Int = 5, _ work: () -> Void) -> TimeInterval {
        (0..<runs).map { _ in
            let t = Date()
            work()
            return Date().timeIntervalSince(t)
        }.min()!
    }

    // MARK: restarted apps

    /// An app on another workspace restarts: its new window goes back there,
    /// out of sight, and the windows you're looking at aren't touched.
    func testARestartTouchesOnlyThatAppsWindow() throws {
        let (here, away) = try settled()
        let before = here.map(\.writes)
        sys.close(away.id)
        refresh()
        clock.advance(by: 3)
        let again = sys.open("com.example.chat", title: "Chat", pid: 4101)
        refresh()
        clock.advance(by: 5)
        wm.pollRefresh()
        XCTAssertEqual(workspace(of: again), "2")
        XCTAssertEqual(here.map(\.writes), before, "the windows on 1 stay as they are")
        XCTAssertLessThanOrEqual(again.writes, 3, "put out of sight once")
    }

    /// Closing windows all day without opening any: the memory stays small.
    func testRestartMemoryStaysSmallAllDay() {
        var r = AppRestarts()
        let start = Date(timeIntervalSince1970: 1_000_000)
        // 50 apps' windows (their titles are hashed when made: not part of closing).
        let made = (0..<50).map { RememberedWindow(bundleID: "com.example.app\($0)", title: "Window \($0)", workspace: 0, floating: false, order: 0) }
        let time = fastest {
            r = AppRestarts()
            for i in 0..<20_000 {
                r.windowClosed(made[i % 50], pid: Int32(i % 50), at: start.addingTimeInterval(Double(i) * 3))
            }
        }
        XCTAssertLessThanOrEqual(r.closed.count, r.most + r.most / 4)
        XCTAssertLessThan(time, 0.5, "each close stays cheap")
        XCTAssertEqual(r.closed.last?.at, start.addingTimeInterval(19_999 * 3), "the newest stay")
    }

    /// A full memory and many new windows at once (logging in): matched quickly.
    func testMatchingAFullMemoryIsQuick() {
        var r = AppRestarts()
        let now = Date(timeIntervalSince1970: 1_000_000)
        for i in 0..<r.most {
            r.windowClosed(RememberedWindow(bundleID: "com.example.app\(i % 30)", title: "Window \(i)", workspace: i % 9, floating: false, order: 0),
                           pid: Int32(i % 30), at: now.addingTimeInterval(-10))
        }
        let windows = (0..<200).map { i in
            AppRestarts.Candidate(WindowMemory.Candidate(id: WindowID(i), bundleID: "com.example.app\(i % 30)", title: "Window \(i)"), pid: Int32(100 + i % 30))
        }
        var found: [WindowID: RememberedWindow] = [:]
        let time = fastest {
            var full = r   // matching uses it up
            found = full.take(windows, now: now, away: nil)
        }
        XCTAssertLessThan(time, 0.25)
        XCTAssertEqual(found.count, 200)
    }

    /// Only the last few seconds of "put away by itself" are kept.
    func testQuietlyPlacedWindowsDontPileUp() throws {
        try start()
        for i in 0..<1000 {
            wm.quietly(WindowID(90_000 + i))
            clock.advance(by: 1)
        }
        XCTAssertLessThanOrEqual(wm.placedQuietly.count, 11)
    }

    // MARK: projects and marks

    /// With projects, marks and window-back used, idle Kachel still does
    /// nothing: no window moved, apps asked only by the 10-second look.
    func testIdleWithProjectsAndMarksDoesNothing() throws {
        let (here, _) = try settled(config: project)
        wm.ss.focus(here[0].id)
        try run("mark a")
        try run("up work")
        try run("window-back")
        try run("workspace 1")
        clock.advance(by: 5)
        wm.pollRefresh()
        let w = writes, listings = sys.windowListings
        for _ in 0..<30 { clock.advance(by: 2); wm.pollRefresh(); wm.updateBar() }   // a minute
        XCTAssertEqual(writes, w, "no window moved")
        XCTAssertLessThanOrEqual(sys.windowListings - listings, 6, "the apps asked every 10 s, no more")
    }

    /// A project opening moves only the windows it's about.
    func testAProjectMovesOnlyItsWindows() throws {
        try start(config: project)
        let mine = sys.open("com.example.app0", pid: 4000)
        let others = (0..<4).map { sys.open("com.example.other\($0)", pid: pid_t(4200 + $0)) }
        refresh()
        try run("workspace 3")
        clock.advance(by: 5)
        wm.pollRefresh()
        let before = others.map(\.writes)
        try run("up work")
        clock.advance(by: 5)
        wm.pollRefresh()
        XCTAssertEqual(workspace(of: mine), "1")
        for (o, b) in zip(others, before) {
            XCTAssertLessThanOrEqual(o.writes - b, 1, "the others on 1: placed again once at most, as 1 has one less")
        }
    }

    /// Waiting for a project's apps ends: after a minute, nothing is kept.
    func testProjectWaitingEnds() throws {
        try start(config: project)
        try run("up work")
        XCTAssertFalse(wm.projectPending.isEmpty)
        clock.advance(by: 61)
        _ = sys.open("com.example.new", pid: 4300)
        refresh()
        XCTAssertTrue(wm.projectPending.isEmpty)
    }

    /// Marks go with their windows: closing many leaves nothing behind.
    func testMarksGoWithTheirWindows() throws {
        try start()
        let ws = (0..<26).map { sys.open("com.example.app\($0)", pid: pid_t(4400 + $0)) }
        refresh()
        for (w, letter) in zip(ws, "abcdefghijklmnopqrstuvwxyz") {
            wm.ss.focus(w.id)
            try run("mark \(letter)")
        }
        XCTAssertEqual(wm.marks.count, 26)
        for w in ws { sys.close(w.id) }
        refresh()
        XCTAssertTrue(wm.marks.isEmpty)
    }

    // MARK: the bar menu keeps up with typing

    /// Each key searches everything again: with far more than anyone has open
    /// (400 windows, 300 apps, every command), one key takes a few milliseconds
    /// (about 20 in a debug build: the limit leaves room for slower Macs).
    func testTypingInABusyMenuIsQuick() {
        var items = (0..<400).map { i in
            Launcher.Item.window(id: WindowID(i), pid: Int32(i % 40), app: "App \(i % 40)", title: "Document number \(i) about things",
                                 workspace: "\(i % 9 + 1)", focused: i == 0)
        }
        items += (0..<300).map { Launcher.Item(title: "Application \($0)", kind: .app(path: "/Applications/A\($0).app")) }
        items += Launcher.commands(workspaces: (1...9).map(String.init), scratchpads: ["notes"], layouts: LayoutKind.allCases, projects: ["work"])
        var slowest: TimeInterval = 0
        for query in ["d", "do", "doc", "docu", "docum", "document 1", "zzzz nothing"] {
            slowest = max(slowest, fastest {
                let shown = Launcher.results(query, in: items)
                let extra = shown.isEmpty ? Launcher.fallbacks(query) : []
                _ = Launcher.completion(query, first: (shown + extra).first)
                _ = Launcher.looks(Array(shown.prefix(12)), query: query)
            })
        }
        XCTAssertLessThan(slowest, 0.1, "slowest key: \(Int(slowest * 1000)) ms")
    }
}
