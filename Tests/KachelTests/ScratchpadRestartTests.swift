import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// A scratchpad stays one when Kachel or the Mac restarts: its window isn't
/// tiled on some workspace until you press its key again.
final class ScratchpadRestartTests: WindowManagerTestCase {
    private let store = MemoryStateStore()
    private let config = """
    scratchpads:
      - name: note
        app: org.vim.MacVim
        title: quicknote
        run: mvim ~/quicknote.txt
    keys: {}

    """

    private func note(pid: pid_t = 50) -> FakeWindow {
        sys.open("org.vim.MacVim", title: "quicknote.txt (~) - VIM", pid: pid)
    }

    private func isTiled(_ w: FakeWindow) -> Bool {
        wm.ss.workspaceIndex(of: w.id) != nil && !wm.ss.floating.contains(w.id)
    }

    /// Kachel restarts (the Mac doesn't): the same window, put away as before.
    private func restartKachel() throws {
        wm.rememberWindows()
        wm.saveSnapshot()
        let windowsBefore = sys.all
        try start(displays: [Self.laptop], config: config, store: store, bootTime: 1_000)
        for (_, w) in windowsBefore { sys.adopt(w) }
        wm.adoptExistingWindows()
    }

    func testPutAwayStaysAwayAfterKachelRestarts() throws {
        try start(displays: [Self.laptop], config: config, store: store, bootTime: 1_000)
        let other = sys.open("com.apple.Terminal", title: "zsh", pid: 40)
        let w = note()
        refresh()                                        // it's the scratchpad, showing
        try run("scratchpad note")                       // away
        XCTAssertTrue(isParked(w))
        try restartKachel()
        XCTAssertEqual(wm.scratchWindow["note"], w.id)
        XCTAssertTrue(isParked(w), "still put away")
        XCTAssertFalse(isTiled(w), "not tiled on a workspace")
        XCTAssertEqual(wm.ss.current.focused, other.id)
        try run("scratchpad note")
        XCTAssertFalse(isParked(w), "one press brings it")
        XCTAssertEqual(wm.ss.current.focused, w.id)
        XCTAssertTrue(sys.ran.isEmpty, "nothing started")
    }

    func testShowingStaysShowingAfterKachelRestarts() throws {
        try start(displays: [Self.laptop], config: config, store: store, bootTime: 1_000)
        let w = note()
        refresh()                                        // it's the scratchpad, showing
        try restartKachel()
        XCTAssertFalse(isParked(w))
        XCTAssertTrue(wm.ss.floating.contains(w.id), "floats, like a scratchpad")
        try run("scratchpad note")
        XCTAssertTrue(isParked(w), "one press puts it away")
    }

    /// The Mac restarted (window IDs are new): an open window that fits is the
    /// scratchpad again, put away.
    func testAfterTheMacRestartsAnOpenWindowIsTheScratchpad() throws {
        try start(displays: [Self.laptop], config: config, store: store, bootTime: 1_000)
        wm.rememberWindows()
        wm.saveSnapshot()
        try start(displays: [Self.laptop], config: config, store: store, bootTime: 2_000)
        let w = note()
        wm.adoptExistingWindows()
        XCTAssertEqual(wm.scratchWindow["note"], w.id)
        XCTAssertTrue(isParked(w))
        XCTAssertFalse(isTiled(w))
        try run("scratchpad note")
        XCTAssertFalse(isParked(w))
        XCTAssertTrue(sys.ran.isEmpty)
    }

    /// MacVim opens its window again a while after the Mac started.
    func testWindowThatComesBackLaterIsPutAway() throws {
        try start(displays: [Self.laptop], config: config, store: store, bootTime: 1_000)
        wm.rememberWindows()
        wm.saveSnapshot()
        try start(displays: [Self.laptop], config: config, store: store, bootTime: 2_000)
        wm.adoptExistingWindows()
        clock.advance(by: 30)
        let w = note()
        refresh()
        XCTAssertEqual(wm.scratchWindow["note"], w.id)
        XCTAssertTrue(isParked(w))
        XCTAssertFalse(isTiled(w))
    }

    /// Opened by you (not right after a restart): it's the scratchpad, showing.
    func testWindowYouOpenIsTheScratchpad() throws {
        try start(displays: [Self.laptop], config: config, store: store, bootTime: 1_000)
        wm.adoptExistingWindows()
        let w = note()
        refresh()
        XCTAssertEqual(wm.scratchWindow["note"], w.id)
        XCTAssertFalse(isParked(w))
        XCTAssertTrue(wm.ss.floating.contains(w.id))
        try run("scratchpad note")
        XCTAssertTrue(isParked(w))
    }

    /// Other windows of the app are just windows.
    func testOtherWindowsOfTheAppAreTiled() throws {
        try start(displays: [Self.laptop], config: config, store: store, bootTime: 1_000)
        wm.adoptExistingWindows()
        let w = sys.open("org.vim.MacVim", title: "main.go (~/src) - VIM", pid: 50)
        refresh()
        XCTAssertNil(wm.scratchWindow["note"])
        XCTAssertTrue(isTiled(w))
    }
}

/// A scratchpad against an edge lines up with the tiled windows.
final class ScratchpadPositionTests: WindowManagerTestCase {
    func testCornerLinesUpWithTiledWindows() throws {
        try start(config: """
        padding: 12
        scratchpads:
          - name: note
            app: org.vim.MacVim
            size: [0.5, 0.5]
            position: bottom-right
        keys: {}

        """)
        let tiled = sys.open("com.apple.Terminal", title: "zsh", pid: 40)
        refresh()
        let note = sys.open("org.vim.MacVim", title: "notes", pid: 50)
        refresh()
        let t = try XCTUnwrap(tiled.frame), n = try XCTUnwrap(note.frame)
        XCTAssertEqual(n.maxX, t.maxX, accuracy: 1, "same right edge as the tiled window")
        XCTAssertEqual(n.maxY, t.maxY, accuracy: 1, "same bottom edge")
    }
}
