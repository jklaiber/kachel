import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// window-back, marks and projects.
final class MarksAndProjectsTests: WindowManagerTestCase {
    func testWindowBackGoesToTheLastWindowAndBack() throws {
        try start()
        let a = sys.open("com.apple.Safari", pid: 1001)
        let b = sys.open("com.apple.Notes", pid: 1002)
        refresh()
        wm.ss.focus(b.id)
        try run("shift 3")
        try run("workspace 3")
        wm.touch(b.id)
        try run("workspace 1")
        wm.ss.focus(a.id)
        wm.touch(a.id)
        try run("window-back")
        XCTAssertEqual(wm.ss.current.tag, "3")
        XCTAssertEqual(wm.ss.current.focused, b.id)
        wm.touch(b.id)
        try run("window-back")
        XCTAssertEqual(wm.ss.current.tag, "1")
        XCTAssertEqual(wm.ss.current.focused, a.id)
    }

    func testAMarkTakesYouToItsWindowWhereverItIs() throws {
        try start()
        let editor = sys.open("com.microsoft.VSCode", pid: 1001)
        let other = sys.open("com.apple.Safari", pid: 1002)
        refresh()
        wm.ss.focus(editor.id)
        try run("mark e")
        try run("shift 4")
        wm.ss.focus(other.id)
        try run("jump-to-mark e")
        XCTAssertEqual(wm.ss.current.tag, "4")
        XCTAssertEqual(wm.ss.current.focused, editor.id)
    }

    func testAWindowHasOneMarkAndClosedWindowsLoseTheirs() throws {
        try start()
        let a = sys.open("com.apple.Safari", pid: 1001)
        refresh()
        wm.ss.focus(a.id)
        try run("mark a")
        try run("mark b")
        XCTAssertEqual(wm.marks, ["b": a.id])
        sys.close(a.id)
        refresh()
        XCTAssertTrue(wm.marks.isEmpty)
    }

    func testMarkLetters() {
        XCTAssertEqual(WindowManager.markLetter("A"), "a")
        XCTAssertEqual(WindowManager.markLetter("e  Code — main.swift"), "e")
        XCTAssertNil(WindowManager.markLetter("3"))
    }

    let project = """
    projects:
      work:
        - workspace: "2"
          open: [com.apple.Safari, Notes]
          layout: full
        - workspace: "5"
          open: [com.tinyspeck.slackmacgap]

    """

    func testAProjectPutsItsAppsOnTheirWorkspaces() throws {
        try start(config: project)
        let safari = sys.open("com.apple.Safari", pid: 1001)
        refresh()
        XCTAssertEqual(workspace(of: safari), "1")
        try run("up work")
        XCTAssertEqual(workspace(of: safari), "2", "open already: moved there")
        XCTAssertEqual(wm.ss.workspaces[1].layout, .full)
        // Slack wasn't running: its window goes to 5 when it appears.
        let slack = sys.open("com.tinyspeck.slackmacgap", pid: 1003)
        refresh()
        XCTAssertEqual(workspace(of: slack), "5")
        XCTAssertEqual(wm.ss.current.tag, "1", "you stay where you are")
        // Much later, Slack's new windows open where you are again.
        clock.advance(by: 120)
        let later = sys.open("com.tinyspeck.slackmacgap", pid: 1003)
        refresh()
        XCTAssertEqual(workspace(of: later), "1")
    }

    func testProjectsInTheConfig() throws {
        let s = try Settings.parse(project)
        XCTAssertEqual(s.project(named: "Work")?.places.count, 2)
        XCTAssertEqual(s.project(named: "work")?.places[0].open, ["com.apple.Safari", "Notes"])
        XCTAssertEqual(s.project(named: "work")?.places[0].layout, .full)
        XCTAssertThrowsError(try Settings.parse("projects:\n  work:\n    - workspace: \"12\"\n      open: [Safari]\n"))
        XCTAssertEqual(try Settings.parse("projects:\n  work:\n    - workspace: 1\n      open: [Safari]\n").project(named: "work")?.places[0].workspace,
                       "1", "a number unquoted, as in the docs")
        XCTAssertThrowsError(try Settings.parse("projects:\n  work:\n    - workspace: \"1\"\n      app: Safari\n"))
        XCTAssertEqual(try Settings.parseCommand("up work", workspaceCount: 9, context: "t"), .project("work"))
        XCTAssertThrowsError(try Settings.parseCommand("mark ab", workspaceCount: 9, context: "t"))
    }
}
