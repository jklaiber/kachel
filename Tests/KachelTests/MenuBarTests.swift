import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// Kachel's menu (the bar and the menu bar icon): it can pause tiling, and in
/// the icon's workspace style it lists every workspace.
final class MenuBarTests: WindowManagerTestCase {
    func testTheMenuListsEveryWorkspaceWithItsWindows() throws {
        try start()
        _ = sys.open("test.kachel.a", pid: 5000)
        _ = sys.open("test.kachel.b", pid: 5001)
        refresh()
        let entries = wm.workspaceMenuEntries()
        XCTAssertEqual(entries.count, 9)
        XCTAssertEqual(entries.prefix(2).map(\.title), ["Workspace 1", "Workspace 2"])
        XCTAssertEqual(entries.prefix(2).map(\.subtitle), ["2 windows", "Empty"])
        XCTAssertEqual(entries.prefix(3).map(\.checked), [true, false, false])
    }

    func testChoosingAWorkspaceShowsIt() throws {
        try start()
        wm.workspaceMenuEntries()[2].action()
        XCTAssertEqual(wm.ss.current.tag, "3")
        XCTAssertTrue(wm.workspaceMenuEntries()[2].checked)
    }

    func testPauseTilingIsACheckbox() throws {
        try start()
        let pause = { self.wm.menuEntries().first { $0.title == "Pause Tiling" }! }
        XCTAssertFalse(pause().checked)
        pause().action()
        XCTAssertTrue(wm.tilingPaused)
        XCTAssertTrue(pause().checked)
        pause().action()
        XCTAssertFalse(wm.tilingPaused)
    }

    func testOnAnotherDisplayIsSaid() throws {
        try start(screens: [Self.screen1, Self.screen2])
        XCTAssertEqual(wm.workspaceMenuEntries()[1].subtitle, "Empty, on another display")
    }
}
