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

    // MARK: order

    let term = "com.googlecode.iterm2"
    /// Chrome first, then iTerm, in Tall.
    private func ordered(_ extra: String = "") -> String {
        """
        \(extra)
        projects:
          p:
            - workspace: 8
              layout: tall
              open:
                - run: open chrome
                  app: com.google.Chrome
                - run: open iterm
                  app: com.googlecode.iterm2
                - com.apple.mail
        """
    }
    private var on8: [WindowID] { wm.ss.workspaces[7].windows }

    /// The first in the list is the master, whichever window is faster.
    func testTheFirstInTheListIsTheMaster() throws {
        for order in [[0, 1, 2], [1, 0, 2], [2, 1, 0], [1, 2, 0]] {
            try start(config: ordered())
            try run("up p")
            var w: [Int: FakeWindow] = [:]
            for i in order {
                w[i] = sys.open([chrome, term, "com.apple.mail"][i], pid: pid_t(1001 + i))
                refresh()
            }
            XCTAssertEqual(on8, [w[0]!.id, w[1]!.id, w[2]!.id], "appeared as \(order)")
        }
    }

    /// On screen too: iTerm first, alone; then Chrome takes the left side.
    func testTheMasterIsOnTheLeft() throws {
        try start(config: ordered())
        try run("workspace 8")
        try run("up p")
        let i = sys.open(term, pid: 1002)
        refresh()
        let c = sys.open(chrome, pid: 1001)
        refresh()
        clock.advance(by: 1)
        XCTAssertLessThan(try XCTUnwrap(c.frame).minX, try XCTUnwrap(i.frame).minX)
    }

    /// Windows already there that the project doesn't name keep their place.
    func testWindowsAlreadyThereStayInFront() throws {
        try start(config: ordered())
        let mine = sys.open("com.apple.Notes", pid: 1005)
        refresh()
        try run("shift 8")
        try run("up p")
        let i = sys.open(term, pid: 1002)
        refresh()
        let c = sys.open(chrome, pid: 1001)
        refresh()
        XCTAssertEqual(on8, [mine.id, c.id, i.id])
    }

    /// `new-windows: master`: the project's windows in front, still in its order.
    func testNewWindowsMasterKeepsTheOrder() throws {
        try start(config: ordered("new-windows: master"))
        let mine = sys.open("com.apple.Notes", pid: 1005)
        refresh()
        try run("shift 8")
        try run("up p")
        let c = sys.open(chrome, pid: 1001)
        refresh()
        let i = sys.open(term, pid: 1002)
        refresh()
        XCTAssertEqual(on8, [c.id, i.id, mine.id])
    }

    /// An app that's open is moved there and has its place in the list too.
    func testAnOpenAppHasItsPlaceToo() throws {
        try start(config: ordered())
        let mail = sys.open("com.apple.mail", pid: 1003)
        refresh()
        try run("up p")
        XCTAssertEqual(on8, [mail.id])
        let i = sys.open(term, pid: 1002)
        refresh()
        let c = sys.open(chrome, pid: 1001)
        refresh()
        XCTAssertEqual(on8, [c.id, i.id, mail.id])
    }

    /// What you arrange afterwards stays: later windows don't sort it again.
    func testYourOwnOrderStaysAfterwards() throws {
        try start(config: ordered())
        try run("up p")
        let c = sys.open(chrome, pid: 1001)
        _ = sys.open(term, pid: 1002)
        _ = sys.open("com.apple.mail", pid: 1003)
        refresh()
        try run("workspace 8")
        clock.advance(by: 70)
        XCTAssertEqual(on8.first, c.id)
        try run("swap-master")
        let mine = on8
        XCTAssertNotEqual(mine.first, c.id, "you made another one the master")
        let later = sys.open(chrome, title: "Later", pid: 1001)
        refresh()
        XCTAssertEqual(on8, mine + [later.id])
    }

    func testClosedWindowsAreForgotten() throws {
        try start(config: ordered())
        try run("up p")
        let c = sys.open(chrome, pid: 1001)
        refresh()
        XCTAssertEqual(wm.projectOrder.count, 1)
        sys.close(c.id)
        refresh()
        XCTAssertTrue(wm.projectOrder.isEmpty)
    }
}
