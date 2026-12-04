import XCTest
@testable import Kachel
@testable import KachelCore

/// What the bar's title widget says about the windows.
final class BarTitleTests: WindowManagerTestCase {
    func testWindowTitleByDefault() throws {
        try start(config: "layout: full\n")
        sys.open("test.kachel.chat", title: "general | Team", pid: 3100)
        refresh()
        let c = try XCTUnwrap(wm.barContents().first)
        XCTAssertEqual(c.title, "general | Team")
        XCTAssertEqual(c.windows.map(\.title), ["general | Team"])
    }

    /// `show: app`: only the app's name, for the focused window and the tabs.
    /// (Tests have no running apps, so the name falls back to the bundle ID.)
    func testOnlyTheAppName() throws {
        try start(config: "layout: full\nbar:\n  title:\n    show: app\n")
        sys.open("test.kachel.chat", title: "general | Team", pid: 3100)
        sys.open("test.kachel.browser", title: "Some page", pid: 3101)
        refresh()
        let c = try XCTUnwrap(wm.barContents().first)
        XCTAssertFalse(c.title.contains("|") || c.title.contains("page"))
        XCTAssertEqual(Set(c.windows.map(\.title)), ["test.kachel.chat", "test.kachel.browser"])
    }
}
