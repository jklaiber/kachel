import XCTest
@testable import KachelCore

/// kachel:// links: what they run, and what a web page must never be able to.
final class LinkTests: XCTestCase {
    private func text(_ s: String) throws -> String { try KachelLink.commandText(from: XCTUnwrap(URL(string: s))) }
    private func command(_ s: String) throws -> Command {
        try KachelLink.command(from: XCTUnwrap(URL(string: s)), workspaceCount: 9)
    }

    func testEveryPartIsAWord() throws {
        XCTAssertEqual(try text("kachel://workspace/3"), "workspace 3")
        XCTAssertEqual(try text("kachel://layout/three-column"), "layout three-column")
        XCTAssertEqual(try text("kachel://focus/left"), "focus left")
        XCTAssertEqual(try text("kachel://window-search"), "window-search")
        XCTAssertEqual(try text("kachel://next-layout/"), "next-layout", "a trailing slash is nothing")
        XCTAssertEqual(try text("KACHEL://workspace/2"), "workspace 2")
    }

    func testEncodedCharactersStayInTheirWord() throws {
        XCTAssertEqual(try text("kachel://scratchpad/my%20notes"), "scratchpad my notes")
        XCTAssertEqual(try text("kachel://scratchpad/a%2Fb"), "scratchpad a/b")
    }

    func testRunsWindowManagerCommands() throws {
        XCTAssertEqual(try command("kachel://workspace/3"), .greedyView(2))
        XCTAssertEqual(try command("kachel://shift/9"), .shift(8))
        XCTAssertEqual(try command("kachel://layout/full"), .setLayout(.full))
        XCTAssertEqual(try command("kachel://scratchpad/notes"), .scratchpad("notes"))
        XCTAssertEqual(try command("kachel://toggle-tiling"), .toggleTiling)
    }

    /// Any web page can link to kachel://: never a shell command or keystrokes.
    func testNeverRunsShellCommandsOrKeys() {
        XCTAssertThrowsError(try command("kachel://spawn/open%20-a%20Calculator"))
        XCTAssertThrowsError(try command("kachel://send-key/cmd-q"))
        XCTAssertFalse(KachelLink.allowed(.spawn("rm -rf ~")))
        XCTAssertFalse(KachelLink.allowed(.sendKey(KeyChord(modifiers: [.cmd], key: "q"))))
        XCTAssertTrue(KachelLink.allowed(.greedyView(0)))
    }

    func testRefusesWhatIsntACommand() {
        XCTAssertThrowsError(try command("kachel://"))
        XCTAssertThrowsError(try command("kachel://fly/to/the/moon"))
        XCTAssertThrowsError(try command("kachel://workspace/42"))
        XCTAssertThrowsError(try command("https://workspace/3"), "only kachel://")
    }
}
