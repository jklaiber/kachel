import XCTest
@testable import Kachel
@testable import KachelCore

/// `log: verbose` (#29): the log also says what Kachel does itself, and the
/// log starts over before it grows without end.
final class VerboseLogTests: WindowManagerTestCase {
    private var lines: [String] = []

    override func tearDown() {
        Log.sink = nil
        Log.verbose = false
        super.tearDown()
    }

    private func capture() { Log.sink = { [unowned self] in self.lines.append($0) } }

    func testTheSetting() throws {
        XCTAssertEqual(try Settings.parse("").log, .normal)
        XCTAssertEqual(try Settings.parse("log: verbose").log, .verbose)
        XCTAssertThrowsError(try Settings.parse("log: debug")) { e in
            XCTAssertTrue("\(e)".contains("normal or verbose"), "\(e)")
        }
    }

    func testDetailOnlyWhenVerbose() {
        capture()
        Log.detail("hidden")
        Log.verbose = true
        Log.detail("shown")
        XCTAssertEqual(lines, ["shown"])
    }

    /// A workspace switch: what was in front when it began, where windows
    /// went, and (with the config) the switch on and off.
    func testVerboseSaysWhatKachelDid() throws {
        try start(config: "log: verbose\n")
        XCTAssertTrue(Log.verbose)
        let a = sys.open("test.kachel.a", pid: 7000)
        let b = sys.open("test.kachel.b", pid: 7001)
        refresh()
        capture()
        try run("workspace 2")
        XCTAssertTrue(lines.contains { $0.hasPrefix("switching from workspace 1 to 2:") }, "\(lines)")
        XCTAssertTrue(lines.contains { $0.hasPrefix("parking window \(a.id) ") }, "\(lines)")
        XCTAssertTrue(lines.contains { $0.hasPrefix("parking window \(b.id) ") }, "\(lines)")
        lines = []
        try run("workspace 1")
        XCTAssertTrue(lines.contains { $0.hasPrefix("tiling window \(a.id) ") && $0.contains("on workspace 1 to ") }, "\(lines)")
        clock.advance(by: 0.5)
        XCTAssertTrue(lines.contains { $0.hasPrefix("focus on window") }, "whether the focus took: \(lines)")

        Config.use(try Settings.parse("gap: 0\nmouse-follows-focus: off\nborder:\n  enabled: false\n"))
        wm.applySettings()
        XCTAssertFalse(Log.verbose)
        lines = []
        try run("workspace 2")
        XCTAssertFalse(lines.contains { $0.hasPrefix("parking window") }, "normal again: \(lines)")
        XCTAssertTrue(lines.contains { $0.hasPrefix("command ") }, "the usual lines stay")
    }

    func testTheLogStartsOverPastItsSize() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = dir.appendingPathComponent("Kachel.log"), old = dir.appendingPathComponent("Kachel.old.log")

        try Data(count: 100).write(to: log)
        XCTAssertFalse(Log.rotate(log, to: old, over: 1000), "small: stays")
        XCTAssertTrue(FileManager.default.fileExists(atPath: log.path))

        try Data(repeating: 1, count: 50).write(to: old)
        try Data(count: 2000).write(to: log)
        XCTAssertTrue(Log.rotate(log, to: old, over: 1000))
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.path), "a new log begins")
        XCTAssertEqual(try Data(contentsOf: old).count, 2000, "only the last one is kept")

        XCTAssertFalse(Log.rotate(log, to: old, over: 1000), "no log yet: nothing to do")
    }
}
