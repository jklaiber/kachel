import XCTest
@testable import Kachel
@testable import KachelCore

/// What `kachel …` prints and its exit status, from the command line to the
/// window manager and back. Only the socket is left out.
final class CtlClientTests: WindowManagerTestCase {
    /// The command line, talking to this test's Kachel.
    func kachel(_ args: String...) -> Ctl.Outcome {
        Ctl.outcome(args, version: "9.9") { Ctl.wire(self.wm.socketAnswer($0)) }
    }

    /// The command line with nobody listening.
    func notRunning(_ args: String...) -> Ctl.Outcome {
        Ctl.outcome(args, version: "9.9") { _ in nil }
    }

    func json(_ s: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any] }

    func testDone() throws {
        try start()
        refresh()
        XCTAssertEqual(kachel("workspace", "3"), Ctl.Outcome(status: 0))
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 2)
        let q = kachel("query", "focused")
        XCTAssertEqual(q.status, 0)
        XCTAssertTrue(q.stdout.hasSuffix("}\n"))
        XCTAssertEqual((json(q.stdout)["workspace"] as? [String: Any])?["name"] as? String, "3")
    }

    func testRefusedSaysWhyOnStandardError() throws {
        try start()
        refresh()
        let o = kachel("close", "--window", "99999")
        XCTAssertEqual(o.status, 1)
        XCTAssertEqual(o.stdout, "")
        XCTAssertEqual(o.stderr, "kachel: there's no window 99999 (kachel query windows)\n", "the code isn't in the message")
    }

    func testJSONErrors() throws {
        try start()
        refresh()
        let cases: [([String], String)] = [
            (["--json", "close", "--window", "99999"], "no-window"),
            (["--json", "layout", "bsp", "--workspace", "nope"], "no-workspace"),
            (["--json", "frobnicate"], "bad-command"),
            (["--json", "query", "nothing"], "bad-query"),
            (["--json", "next-layout", "--window", "abc"], "bad-option"),
        ]
        for (args, code) in cases {
            let o = Ctl.outcome(args, version: "9.9") { Ctl.wire(self.wm.socketAnswer($0)) }
            XCTAssertEqual(o.status, 1, "\(args)")
            XCTAssertEqual(o.stderr, "", "\(args)")
            XCTAssertEqual(json(o.stdout)["error"] as? String, code, "\(args)")
            XCTAssertFalse((json(o.stdout)["message"] as? String ?? "").isEmpty)
        }
        wm.managing = false
        XCTAssertEqual(json(kachel("--json", "query", "windows").stdout)["error"] as? String, "not-managing")
    }

    func testNotRunning() {
        let o = notRunning("workspace", "2")
        XCTAssertEqual(o.status, 2)
        XCTAssertTrue(o.stderr.hasPrefix("kachel: Kachel isn't running"), o.stderr)
        let j = notRunning("--json", "workspace", "2")
        XCTAssertEqual(j.status, 2)
        XCTAssertEqual(json(j.stdout)["error"] as? String, "not-running")
    }

    func testJSONOnlyInFront() throws {
        XCTAssertEqual(Ctl.options(["--json", "query", "windows"]).json, true)
        XCTAssertEqual(Ctl.options(["--json", "query", "windows"]).args, ["query", "windows"])
        let spawn = Ctl.options(["spawn", "tool", "--json"])
        XCTAssertFalse(spawn.json)
        XCTAssertEqual(spawn.args, ["spawn", "tool", "--json"], "a command's own --json stays")
    }

    func testVersion() throws {
        try start()
        XCTAssertTrue(kachel("version").stdout.hasPrefix("kachel 9.9\nKachel.app "))
        let j = kachel("--json", "version")
        XCTAssertEqual(json(j.stdout)["api"] as? Int, API.version)
        XCTAssertEqual(json(kachel("version", "--json").stdout)["api"] as? Int, API.version)
        let off = notRunning("version")
        XCTAssertEqual(off.stdout, "kachel 9.9\n", "this command's version, even without the app")
        XCTAssertEqual(off.status, 2)
    }

    func testHelp() {
        XCTAssertEqual(notRunning("help").status, 0)
        XCTAssertTrue(notRunning("help").stdout.contains("--window <id>"))
        XCTAssertEqual(notRunning().status, 1)
    }

    func testOldKachelWithoutCodes() {
        let o = Ctl.outcome(["--json", "frobnicate"], version: "9.9") { _ in "error\nno such command" }
        XCTAssertEqual(json(o.stdout)["error"] as? String, "bad-command")
        XCTAssertEqual(json(o.stdout)["message"] as? String, "no such command")
    }

    func testSubscribeToAnEventThereIsnt() {
        XCTAssertNil(Ctl.subscribeProblem("subscribe"))
        XCTAssertNil(Ctl.subscribeProblem("subscribe window-opened config"))
        let p = try! XCTUnwrap(Ctl.subscribeProblem("subscribe window-moved"))
        let (code, message) = Ctl.parseError(p)
        XCTAssertEqual(code, .badOption)
        XCTAssertTrue(message.hasPrefix("no event \"window-moved\""), message)
    }
}
