import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// A project's own commands: a browser window with a page, a new terminal
/// window. The window the command opens goes on the project's workspace; the
/// app's other windows stay where they are.
final class ProjectCommandTests: WindowManagerTestCase {
    let chrome = "com.google.Chrome"
    let config = """
        projects:
          on-call:
            - workspace: 8
              open:
                - run: open -na "Google Chrome" --args --new-window https://grafana.example.com
                  app: com.google.Chrome
            - workspace: 7
              open:
                - run: osascript -e 'tell application "iTerm" to create window with default profile'
                  app: com.googlecode.iterm2
                - run: shortcuts run "Do Not Disturb on"
        """

    func testTheCommandsRun() throws {
        try start(config: config)
        try run("up on-call")
        XCTAssertEqual(commandsRun, [#"open -na "Google Chrome" --args --new-window https://grafana.example.com"#,
                                     #"osascript -e 'tell application "iTerm" to create window with default profile'"#,
                                     #"shortcuts run "Do Not Disturb on""#])
    }

    /// Chrome is open with your work: only the new window goes to 8.
    func testOnlyTheNewWindowGoesThere() throws {
        try start(config: config)
        let mine = sys.open(chrome, title: "Docs", pid: 1001)
        refresh()
        try run("up on-call")
        clock.advance(by: 2)
        let grafana = sys.open(chrome, title: "Grafana", pid: 1001)
        refresh()
        XCTAssertEqual(workspace(of: grafana), "8")
        XCTAssertEqual(workspace(of: mine), "1", "your Chrome window stays")
        XCTAssertEqual(wm.ss.current.tag, "1", "you stay where you are")
        // The next one you open yourself opens here.
        let later = sys.open(chrome, title: "New Tab", pid: 1001)
        refresh()
        XCTAssertEqual(workspace(of: later), "1")
    }

    /// A running app gets 10 seconds; after that its windows open where you are.
    func testARunningAppsWindowIsWaitedForBriefly() throws {
        try start(config: config)
        _ = sys.open(chrome, title: "Docs", pid: 1001)
        refresh()
        try run("up on-call")
        clock.advance(by: 11)
        let late = sys.open(chrome, title: "Grafana", pid: 1001)
        refresh()
        XCTAssertEqual(workspace(of: late), "1")
    }

    /// An app that has to start first gets a minute.
    func testAStartingAppGetsAMinute() throws {
        try start(config: config)
        try run("up on-call")
        clock.advance(by: 40)
        let term = sys.open("com.googlecode.iterm2", title: "zsh", pid: 1002)
        refresh()
        XCTAssertEqual(workspace(of: term), "7")
    }

    /// Two commands for the same app: a window each.
    func testTwoWindowsOfOneApp() throws {
        try start(config: """
            projects:
              on-call:
                - workspace: 8
                  open:
                    - run: open -na "Google Chrome" --args --new-window https://a.example.com
                      app: com.google.Chrome
                - workspace: 9
                  open:
                    - run: open -na "Google Chrome" --args --new-window https://b.example.com
                      app: com.google.Chrome
            """)
        _ = sys.open(chrome, title: "Docs", pid: 1001)
        refresh()
        try run("up on-call")
        let a = sys.open(chrome, title: "A", pid: 1001)
        refresh()
        let b = sys.open(chrome, title: "B", pid: 1001)
        refresh()
        XCTAssertEqual([workspace(of: a), workspace(of: b)], ["8", "9"])
    }

    /// A command that opens no window (a launcher that drops its arguments,
    /// a typo): the wait ends, and the bar says so.
    func testNoWindowCameIsSaid() throws {
        try start(config: config)
        _ = sys.open(chrome, title: "Docs", pid: 1001)
        refresh()
        var said: [String] = []
        wm.onSay = { _, text in said.append(text) }
        try run("up on-call")
        clock.advance(by: 11)
        XCTAssertFalse(wm.projectPending.contains { $0.app == chrome }, "no longer waited for")
        XCTAssertTrue(said.contains { $0.contains("no new com.google.Chrome window came") }, "\(said)")
        // iTerm, which had to start, still has its minute: nothing said about it yet.
        XCTAssertFalse(said.contains { $0.contains("no new com.googlecode.iterm2") })
    }

    /// Opening it twice runs the commands again: two more windows, both placed.
    func testTwiceRunsTheCommandsAgain() throws {
        try start(config: config)
        _ = sys.open(chrome, title: "Docs", pid: 1001)
        refresh()
        try run("up on-call")
        let a = sys.open(chrome, title: "Grafana", pid: 1001)
        refresh()
        try run("up on-call")
        let b = sys.open(chrome, title: "Grafana", pid: 1001)
        refresh()
        XCTAssertEqual([workspace(of: a), workspace(of: b)], ["8", "8"])
        XCTAssertEqual(commandsRun.count, 6)
    }
}
