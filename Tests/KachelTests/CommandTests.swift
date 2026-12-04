import XCTest
@testable import Kachel
@testable import KachelCore

/// The `kachel` command: what it runs, and the JSON its queries answer.
/// Scripts and other bars read that JSON, so its keys are a promise: a test
/// here failing after a rename means scripts out there break too.
final class CommandTests: WindowManagerTestCase {
    private func json(_ what: String) throws -> Any {
        let r = wm.ctl("query \(what)")
        XCTAssertTrue(r.ok, r.output)
        return try JSONSerialization.jsonObject(with: Data(r.output.utf8))
    }

    private func setup() throws -> (FakeWindow, FakeWindow) {
        try start(screens: [Self.screen1, Self.screen2])
        let a = sys.open("test.kachel.a", title: "Alpha", pid: 6000)
        let f = sys.open("com.apple.finder", title: "Files", pid: 6001, frame: CGRect(x: 300, y: 200, width: 400, height: 300))
        f.hasFullscreenButton = false
        refresh()
        return (a, f)
    }

    // MARK: running commands

    func testRunsACommand() throws {
        let (a, _) = try setup()
        try run("focus-master")
        let r = wm.ctl("shift 3")
        XCTAssertTrue(r.ok, r.output)
        XCTAssertEqual(r.output, "")
        XCTAssertEqual(workspace(of: a), "3")
    }

    func testRefusesWhatItDoesntKnow() throws {
        _ = try setup()
        let r = wm.ctl("fly-to-the-moon")
        XCTAssertFalse(r.ok)
        XCTAssertFalse(r.output.isEmpty, "says what's wrong")
        XCTAssertFalse(wm.ctl("workspace 42").ok, "only workspaces that exist")
    }

    func testVersionAndDump() throws {
        _ = try setup()
        let v = wm.ctl("version")
        XCTAssertTrue(v.ok)
        XCTAssertTrue(v.output.hasPrefix("Kachel.app "))
        XCTAssertTrue(wm.ctl("dump").ok)
    }

    // MARK: queries

    func testQueryWorkspaces() throws {
        _ = try setup()
        let list = try XCTUnwrap(try json("workspaces") as? [[String: Any]])
        XCTAssertEqual(list.count, 9)
        XCTAssertEqual(Set(list[0].keys), ["index", "name", "layout", "screen", "visible", "focused", "windows", "focused-window"])
        XCTAssertEqual(list[0]["index"] as? Int, 1)
        XCTAssertEqual(list[0]["screen"] as? Int, 1)
        XCTAssertEqual(list[0]["focused"] as? Bool, true)
        XCTAssertEqual((list[0]["windows"] as? [Int])?.count, 2)
        XCTAssertEqual(list[1]["screen"] as? Int, 2, "workspace 2 on the second display")
        XCTAssertTrue(list[2]["screen"] is NSNull, "workspace 3 isn't showing")
        XCTAssertTrue(list[2]["focused-window"] is NSNull)
    }

    func testQueryWindows() throws {
        let (a, f) = try setup()
        try run("workspace 3")
        let list = try XCTUnwrap(try json("windows") as? [[String: Any]])
        XCTAssertEqual(list.count, 2)
        let byID = Dictionary(uniqueKeysWithValues: list.map { (($0["id"] as? Int) ?? -1, $0) })
        let wa = try XCTUnwrap(byID[Int(a.id)]), wf = try XCTUnwrap(byID[Int(f.id)])
        XCTAssertEqual(Set(wa.keys), ["id", "app", "bundle-id", "title", "pid", "workspace", "floating", "visible", "focused", "frame"])
        XCTAssertEqual(wa["bundle-id"] as? String, "test.kachel.a")
        XCTAssertEqual(wa["title"] as? String, "Alpha")
        XCTAssertEqual(wa["pid"] as? Int, 6000)
        XCTAssertEqual(wa["workspace"] as? String, "1")
        XCTAssertEqual(wa["visible"] as? Bool, false, "parked: workspace 1 isn't showing")
        XCTAssertEqual(wf["floating"] as? Bool, true)
        XCTAssertEqual(wa["floating"] as? Bool, false)
        XCTAssertEqual(Set((wa["frame"] as? [String: Any])?.keys ?? [:].keys), ["x", "y", "width", "height"])
    }

    func testQueryScreens() throws {
        _ = try setup()
        let list = try XCTUnwrap(try json("screens") as? [[String: Any]])
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(Set(list[0].keys), ["index", "name", "builtin", "focused", "workspace", "frame"])
        XCTAssertEqual(list[0]["focused"] as? Bool, true)
        XCTAssertEqual(list[1]["workspace"] as? String, "2")
        let frame = try XCTUnwrap(list[1]["frame"] as? [String: Double])
        XCTAssertEqual(frame["x"], Double(Self.screen2.minX))
        XCTAssertEqual(frame["width"], Double(Self.screen2.width))
    }

    func testQueryFocused() throws {
        let (a, _) = try setup()
        try run("focus-master")
        let d = try XCTUnwrap(try json("focused") as? [String: Any])
        XCTAssertEqual(Set(d.keys), ["workspace", "window"])
        XCTAssertEqual((d["window"] as? [String: Any])?["id"] as? Int, Int(a.id))
        XCTAssertEqual((d["workspace"] as? [String: Any])?["name"] as? String, "1")
        try run("workspace 3")
        let empty = try XCTUnwrap(try json("focused") as? [String: Any])
        XCTAssertTrue(empty["window"] is NSNull, "an empty workspace has no focused window")
    }

    func testQueryNeedsAKnownSubjectAndPermission() throws {
        _ = try setup()
        XCTAssertFalse(wm.ctl("query").ok)
        XCTAssertFalse(wm.ctl("query everything").ok)
        wm.managing = false
        let r = wm.ctl("query windows")
        XCTAssertFalse(r.ok)
        XCTAssertTrue(r.output.contains("Accessibility"))
    }
}
