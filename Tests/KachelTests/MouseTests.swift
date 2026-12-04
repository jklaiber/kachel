import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// Dragging and resizing windows with the mouse, focus follows mouse and
/// trackpad swipes, with a made-up pointer and mouse button.
final class MouseTests: WindowManagerTestCase {
    private func centre(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }

    /// You drag window `w` by its title bar to `to` and let go there.
    private func drag(_ w: FakeWindow, by d: CGVector, dropAt to: CGPoint) {
        sys.mouseButtons = 1
        w.frame = w.frame!.offsetBy(dx: d.dx, dy: d.dy)
        wm.windowMoved(w.id)
        clock.advance(by: 0.2)                           // still holding: nothing happens yet
        sys.pointer = to
        sys.mouseButtons = 0
        clock.advance(by: 0.2)
    }

    private func twoWindows() throws -> (FakeWindow, FakeWindow) {
        let a = sys.open("test.kachel.a", pid: 5000)
        let b = sys.open("test.kachel.b", pid: 5001)
        refresh()
        return (a, b)
    }

    // MARK: drag to swap

    func testDropOntoAnotherWindowSwapsThem() throws {
        try start()
        let (a, b) = try twoWindows()
        let aPlace = try XCTUnwrap(a.frame), bPlace = try XCTUnwrap(b.frame)
        XCTAssertNotEqual(aPlace, bPlace)
        drag(a, by: CGVector(dx: 400, dy: 20), dropAt: centre(bPlace))
        XCTAssertEqual(a.frame, bPlace, "a takes b's place")
        XCTAssertEqual(b.frame, aPlace, "and b a's")
        XCTAssertEqual(wm.ss.current.focused, a.id)
    }

    func testDropOnAnEmptyDisplayMovesTheWindowToItsWorkspace() throws {
        try start(screens: [Self.screen1, Self.screen2])
        let (a, _) = try twoWindows()
        XCTAssertEqual(workspace(of: a), "1")
        drag(a, by: CGVector(dx: 900, dy: 0), dropAt: centre(Self.screen2))
        XCTAssertEqual(workspace(of: a), "2")
        XCTAssertTrue(Self.screen2.contains(a.frame!))
    }

    func testDropOutsideEveryDisplaySnapsBack() throws {
        try start()
        let (a, _) = try twoWindows()
        let place = try XCTUnwrap(a.frame)
        drag(a, by: CGVector(dx: 50, dy: 50), dropAt: CGPoint(x: -500, y: -500))
        XCTAssertEqual(a.frame, place)
        XCTAssertEqual(workspace(of: a), "1")
    }

    func testDropOntoItsOwnPlaceChangesNothing() throws {
        try start()
        let (a, b) = try twoWindows()
        let aPlace = try XCTUnwrap(a.frame), bPlace = try XCTUnwrap(b.frame)
        drag(a, by: CGVector(dx: 30, dy: 10), dropAt: centre(aPlace))
        XCTAssertEqual(a.frame, aPlace)
        XCTAssertEqual(b.frame, bPlace)
    }

    /// Kachel moves windows while the button is still down (a click in the
    /// bar switches workspaces): that's no drag, nothing swaps (#22).
    func testKachelsOwnMovesWhileTheButtonIsDownArentADrag() throws {
        try start()
        let (a, b) = try twoWindows()
        let aPlace = try XCTUnwrap(a.frame), bPlace = try XCTUnwrap(b.frame)
        let focused = wm.ss.current.focused
        sys.mouseButtons = 1
        sys.pointer = centre(aPlace)                     // over a; b is reported moving last
        try run("workspace 2")
        wm.windowMoved(a.id)                             // macOS reports the parking moves
        wm.windowMoved(b.id)
        try run("workspace 1")
        wm.windowMoved(a.id)
        wm.windowMoved(b.id)
        sys.mouseButtons = 0
        clock.advance(by: 0.5)
        XCTAssertEqual(a.frame, aPlace)
        XCTAssertEqual(b.frame, bPlace)
        XCTAssertEqual(wm.ss.current.focused, focused, "focus stays")
    }

    /// A floating window you move stays where you put it.
    func testFloatingWindowStaysWhereYouDropIt() throws {
        try start()
        let f = sys.open("com.apple.finder", pid: 5002, frame: CGRect(x: 300, y: 200, width: 400, height: 300))
        f.hasFullscreenButton = false
        refresh()
        drag(f, by: CGVector(dx: 120, dy: 40), dropAt: CGPoint(x: 600, y: 300))
        XCTAssertEqual(f.frame, CGRect(x: 420, y: 240, width: 400, height: 300))
    }

    // MARK: resizing

    /// Dragging the edge between master and stack moves the split.
    func testResizingTheMasterMovesTheSplit() throws {
        try start()
        let (a, b) = try twoWindows()
        let before = wm.ss.current.ratio
        sys.mouseButtons = 1
        a.frame!.size.width += 120
        wm.windowResized(a.id)
        sys.mouseButtons = 0
        clock.advance(by: 0.2)
        XCTAssertGreaterThan(wm.ss.current.ratio, before)
        XCTAssertEqual(b.frame!.minX, a.frame!.maxX, accuracy: 1, "the stack makes room")
    }

    /// An app that changes its window's size by itself doesn't move the split:
    /// the window is put back.
    func testAppResizingItsWindowIsPutBack() throws {
        try start()
        let (a, _) = try twoWindows()
        let place = try XCTUnwrap(a.frame)
        let ratio = wm.ss.current.ratio
        a.frame!.size.width -= 100
        wm.windowResized(a.id)
        clock.advance(by: 0.5)
        XCTAssertEqual(wm.ss.current.ratio, ratio)
        XCTAssertEqual(a.frame, place)
    }

    // MARK: focus follows mouse

    func testWindowUnderTheRestingPointerGetsFocus() throws {
        try start(config: "focus-follows-mouse: true\n")
        let (a, b) = try twoWindows()
        wm.ss.focus(a.id)
        sys.pointer = centre(b.frame!)
        wm.pointerMoved()
        XCTAssertEqual(wm.ss.current.focused, a.id, "not before the pointer rests")
        clock.advance(by: 0.2)
        XCTAssertEqual(wm.ss.current.focused, b.id)
        XCTAssertEqual(sys.focused, b.id)
    }

    /// Passing over a window on the way doesn't focus it.
    func testPassingOverAWindowDoesntFocusIt() throws {
        try start(config: "focus-follows-mouse: true\n")
        let (a, b) = try twoWindows()
        wm.ss.focus(a.id)
        sys.focusHistory = []
        sys.pointer = centre(b.frame!)
        wm.pointerMoved()
        clock.advance(by: 0.05)
        sys.pointer = centre(a.frame!)
        wm.pointerMoved()
        clock.advance(by: 0.2)
        XCTAssertEqual(wm.ss.current.focused, a.id)
        XCTAssertFalse(sys.focusHistory.contains(b.id), "b was never focused")
    }

    func testNoFocusFollowsMouseWhileAButtonIsDownOrWhenOff() throws {
        try start(config: "focus-follows-mouse: true\n")
        let (a, b) = try twoWindows()
        wm.ss.focus(a.id)
        sys.pointer = centre(b.frame!)
        sys.mouseButtons = 1
        wm.pointerMoved()
        clock.advance(by: 0.2)
        XCTAssertEqual(wm.ss.current.focused, a.id, "button down")
        sys.mouseButtons = 0
        try run("toggle-focus-follows-mouse")
        wm.pointerMoved()
        clock.advance(by: 0.2)
        XCTAssertEqual(wm.ss.current.focused, a.id, "turned off")
    }

    /// The window in front decides: one of another app covering a tiled
    /// window keeps focus where it is.
    func testOnlyTheFrontWindowUnderThePointerCounts() throws {
        try start(config: "focus-follows-mouse: true\n")
        let (a, b) = try twoWindows()
        let cover = sys.open("test.kachel.unmanaged", pid: 5003, frame: b.frame!)
        wm.ss.focus(a.id)
        cover.raise()                                    // not refreshed: Kachel doesn't manage it
        sys.pointer = centre(b.frame!)
        wm.pointerMoved()
        clock.advance(by: 0.2)
        XCTAssertEqual(wm.ss.current.focused, a.id)
    }

    // MARK: swipes

    /// A swipe acts on the display under the pointer.
    func testSwipeActsOnTheDisplayUnderThePointer() throws {
        try start(screens: [Self.screen1, Self.screen2], config: "gestures:\n  direction: natural\n  skip-empty: false\n")
        XCTAssertEqual(wm.ss.currentScreen, 0)
        sys.pointer = centre(Self.screen2)
        let before = wm.ss.screenWorkspace[1]
        wm.swiped(.left)                                 // workspace-next
        XCTAssertEqual(wm.ss.currentScreen, 1)
        XCTAssertNotEqual(wm.ss.screenWorkspace[1], before)
        XCTAssertEqual(wm.ss.screenWorkspace[0], 0, "the other display keeps its workspace")
    }

    // MARK: drop onto the bar

    /// Where the bar's workspace 3 pill is, in these tests.
    private static let pill3 = CGPoint(x: 60, y: 795)

    private func barWithPills() {
        wm.barWorkspace = { $0 == Self.pill3 ? 2 : $0 == CGPoint(x: 20, y: 795) ? 0 : nil }
    }

    func testDropOnAWorkspaceInTheBarSendsTheWindowThere() throws {
        try start()
        barWithPills()
        let (a, b) = try twoWindows()
        drag(a, by: CGVector(dx: 0, dy: 600), dropAt: Self.pill3)
        XCTAssertEqual(workspace(of: a), "3")
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 0, "you stay where you are")
        XCTAssertEqual(wm.ss.current.focused, b.id)
        XCTAssertEqual(b.frame, Self.screen1, "b has the display to itself")
    }

    func testWithFollowMovedWindowsYouGoAlong() throws {
        try start(config: "follow-moved-windows: true\n")
        barWithPills()
        let (a, _) = try twoWindows()
        drag(a, by: CGVector(dx: 0, dy: 600), dropAt: Self.pill3)
        XCTAssertEqual(wm.ss.current.tag, "3")
        XCTAssertEqual(wm.ss.current.focused, a.id)
    }

    func testDropOnItsOwnWorkspaceInTheBarSnapsBack() throws {
        try start()
        barWithPills()
        let (a, _) = try twoWindows()
        let place = try XCTUnwrap(a.frame)
        drag(a, by: CGVector(dx: 0, dy: 600), dropAt: CGPoint(x: 20, y: 795))
        XCTAssertEqual(workspace(of: a), "1")
        XCTAssertEqual(a.frame, place)
    }

    func testWhileYouHoldTheWindowThePreviewShowsWhereItWouldGo() throws {
        try start()
        barWithPills()
        let (a, b) = try twoWindows()
        var seen: [WindowManager.DropTarget?] = []
        wm.showDrop = { t, dragged, _ in XCTAssertEqual(dragged, a.id); seen.append(t) }
        sys.mouseButtons = 1
        sys.pointer = centre(b.frame!)
        a.frame = a.frame!.offsetBy(dx: 300, dy: 0)
        wm.windowMoved(a.id)
        XCTAssertEqual(seen.last, .swap(b.id), "over b: swap with b")
        sys.pointer = Self.pill3
        clock.advance(by: 0.1)
        XCTAssertEqual(seen.last, .workspace(2), "over a workspace in the bar")
        sys.pointer = centre(a.frame!.offsetBy(dx: -300, dy: 0))
        clock.advance(by: 0.1)
        XCTAssertEqual(seen.last, .some(nil), "over its own place: nothing")
        sys.pointer = Self.pill3
        sys.mouseButtons = 0
        clock.advance(by: 0.1)
        XCTAssertEqual(seen.last, .some(nil), "let go: the preview goes away")
        XCTAssertEqual(workspace(of: a), "3")
    }
}
