import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// The bar menu's side in Kachel: what it lists, what ↩ does, and how your
/// scripts run (for real, from a folder of their own).
final class BarMenuTests: WindowManagerTestCase {
    private var folder: URL!
    private var said: [(from: String, text: String)] = []
    private var copied: [String] = []
    private var lines: [String] = []

    override func setUp() {
        super.setUp()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("kachel-menu-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        Log.sink = nil
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    private func startMenu(_ config: String = "") throws {
        try start(displays: [Self.laptop], config: config)
        wm.copyText = { [unowned self] in self.copied.append($0) }
        wm.onSay = { [unowned self] in self.said.append(($0, $1)) }
    }

    @discardableResult
    private func script(_ name: String, _ body: String, executable: Bool = true) throws -> Launcher.Item {
        let url = folder.appendingPathComponent(name)
        try body.write(to: url, atomically: true, encoding: .utf8)
        if executable { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
        return try XCTUnwrap(WindowManager.scripts(in: [folder.path]).first { $0.script?.path == url.path })
    }

    /// Runs `item` and waits for what it says in the bar.
    private func runAndWait(_ item: Launcher.Item, _ args: [String] = [], timeout: Double = 5) -> (from: String, text: String)? {
        let before = said.count
        wm.runMenuItem(item, arguments: args)
        let deadline = Date().addingTimeInterval(timeout)
        while said.count == before, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return said.count > before ? said[before] : nil
    }

    // MARK: windows

    func testOpenWindowsLastUsedFirst() throws {
        try startMenu()
        let a = sys.open("com.apple.Safari", title: "Docs", pid: 10)
        let b = sys.open("com.apple.mail", title: "Inbox", pid: 11)
        let c = sys.open("com.apple.Terminal", title: "zsh", pid: 12)
        refresh()
        wm.touch(a.id); wm.touch(c.id); wm.touch(b.id)       // b last used
        let items = wm.openWindows()
        XCTAssertEqual(items.map(\.key), ["window:\(b.id)", "window:\(c.id)", "window:\(a.id)"])
        XCTAssertEqual(items[0].title, "com.apple.mail — Inbox", "the app, then its title")
        XCTAssertEqual(items[0].detail, "1", "its workspace beside it")
        let focused = wm.ss.current.focused
        XCTAssertEqual(items.filter(\.isFocusedWindow).map(\.key), ["window:\(focused!)"], "the one you're in is marked")
    }

    func testAPutAwayScratchpadIsntAWindowToGoTo() throws {
        try startMenu("""
        scratchpads:
          - name: note
            app: org.vim.MacVim
            title: quicknote
            run: mvim
        keys: {}

        """)
        let other = sys.open("com.apple.Terminal", title: "zsh", pid: 40)
        let note = sys.open("org.vim.MacVim", title: "quicknote.txt", pid: 50)
        refresh()
        try run("scratchpad note")                       // put away
        XCTAssertTrue(isParked(note))
        XCTAssertEqual(wm.openWindows().map(\.key), ["window:\(other.id)"])
    }

    func testGoingToAWindowOnAnotherWorkspace() throws {
        try startMenu()
        let w = sys.open("com.apple.Safari", title: "Docs", pid: 10)
        let here = sys.open("com.apple.Terminal", title: "zsh", pid: 11)
        refresh()
        wm.ss.focus(w.id)
        try run("shift 3")                               // Safari to workspace 3
        wm.ss.focus(here.id)
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 0)
        let item = try XCTUnwrap(wm.openWindows().first { $0.key == "window:\(w.id)" })
        XCTAssertEqual(item.detail, "3")
        wm.runMenuItem(item, arguments: [])
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 2, "its workspace is here now")
        XCTAssertEqual(wm.ss.current.focused, w.id, "and it has the focus")
    }

    // MARK: commands and sums

    func testCommandsRun() throws {
        try startMenu()
        let w = sys.open("com.apple.Safari", title: "Docs", pid: 10)
        refresh()
        let items = wm.menuCommandsAndScripts()
        let move = try XCTUnwrap(items.first { $0.title == "Move window to workspace 4" })
        wm.runMenuItem(move, arguments: [])
        XCTAssertEqual(wm.ss.workspaceIndex(of: w.id), 3, "the window you're in moved")
        let go = try XCTUnwrap(items.first { $0.title == "Workspace 5" })
        wm.runMenuItem(go, arguments: [])
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 4)
    }

    func testASumIsCopied() throws {
        try startMenu()
        wm.runMenuItem(.init(title: "= 36", kind: .result("36")), arguments: [])
        XCTAssertEqual(copied, ["36"])
        XCTAssertEqual(said.last?.text, "36 copied")
    }

    // MARK: your scripts

    func testTheScriptsFolder() throws {
        try startMenu()
        try "#!/bin/sh\n# @kachel.title Bee\necho b\n".write(to: folder.appendingPathComponent("b.sh"), atomically: true, encoding: .utf8)
        try "#!/usr/bin/env python3\nprint(1)\n".write(to: folder.appendingPathComponent("a.py"), atomically: true, encoding: .utf8)
        try "#!/bin/sh\necho no\n".write(to: folder.appendingPathComponent(".hidden.sh"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("lib"), withIntermediateDirectories: true)
        try Data(count: 600 * 1024).write(to: folder.appendingPathComponent("big.bin"))
        let titles = WindowManager.scripts(in: [folder.path, folder.appendingPathComponent("nowhere").path]).map(\.title)
        XCTAssertEqual(titles, ["A", "Bee"], "dot files, folders, big files and missing folders aside; by file name")
    }

    func testWhatAScriptPrintsLastShowsInTheBar() throws {
        try startMenu()
        let item = try script("hello.sh", """
        #!/bin/sh
        # @kachel.title Say hello
        # @kachel.argument Name
        echo "working"
        printf '\\033[32mHello %s\\033[0m\\n\\n' "$1"
        """)
        let s = try XCTUnwrap(runAndWait(item, ["Sam"]))
        XCTAssertEqual(s.from, "Say hello")
        XCTAssertEqual(s.text, "Hello Sam")
    }

    func testArgumentsArriveAsTyped() throws {
        try startMenu()
        let out = folder.appendingPathComponent("got.txt")
        let item = try script("echo.sh", "#!/bin/sh\n# @kachel.argument Text\nprintf '%s' \"$1\" > '\(out.path)'\necho ok\n")
        let nasty = "it's \"quoted\"; $(touch pwned) `id` $HOME *"
        XCTAssertNotNil(runAndWait(item, [nasty]))
        XCTAssertEqual(try String(contentsOf: out, encoding: .utf8), nasty, "nothing in it ran")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("pwned").path))
    }

    func testAScriptRunsInItsOwnFolderWithHomebrewOnThePath() throws {
        try startMenu()
        let item = try script("where.sh", "#!/bin/sh\ncase \":$PATH:\" in *:/opt/homebrew/bin:*) echo found;; *) echo missing;; esac\n")
        XCTAssertEqual(runAndWait(item)?.text, "found", "Homebrew's tools are found")
        let pwd = try script("pwd.sh", "#!/bin/sh\npwd -P\n")
        let real = try XCTUnwrap(realpath(folder.path, nil).map { p in defer { free(p) }; return String(cString: p) })
        XCTAssertEqual(runAndWait(pwd)?.text, real)
    }

    func testAScriptThatIsntExecutableRunsWithItsInterpreter() throws {
        try startMenu()
        let item = try script("plain.sh", "#!/bin/sh\necho from sh\n", executable: false)
        XCTAssertEqual(runAndWait(item)?.text, "from sh")
    }

    func testSilentSaysNothingButAFailureShows() throws {
        try startMenu()
        let quiet = try script("quiet.sh", "#!/bin/sh\n# @kachel.silent\necho shh\n")
        XCTAssertNil(runAndWait(quiet, timeout: 1.5), "silent")
        let broken = try script("broken.sh", "#!/bin/sh\n# @kachel.silent\necho 'no such port' >&2\nexit 3\n")
        XCTAssertEqual(runAndWait(broken)?.text, "no such port", "what went wrong shows anyway")
        let mute = try script("mute.sh", "#!/bin/sh\nexit 2\n")
        XCTAssertEqual(runAndWait(mute)?.text, "failed (exit 2)")
    }

    func testAScriptThatPrintsNothingSaysNothing() throws {
        try startMenu()
        let item = try script("nothing.sh", "#!/bin/sh\ntrue\n")
        XCTAssertNil(runAndWait(item, timeout: 1.5))
    }

    // MARK: running things

    private func shell(_ line: String, timeout: Double? = nil, wait: Double = 5) -> (status: Int32, out: String, err: String, seconds: Double)? {
        var result: (Int32, String, String)?
        let start = Date()
        MenuShell.run(line, timeout: timeout) { result = ($0, $1, $2) }
        let deadline = Date().addingTimeInterval(wait)
        while result == nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return result.map { ($0.0, $0.1, $0.2, Date().timeIntervalSince(start)) }
    }

    func testOutputAndErrorsAreKeptApart() throws {
        let r = try XCTUnwrap(shell("echo out; echo err >&2; exit 4"))
        XCTAssertEqual(r.status, 4)
        XCTAssertEqual(r.out, "out\n")
        XCTAssertEqual(r.err, "err\n")
    }

    func testAChoicesCommandGetsItsTimeAndNoMore() throws {
        let r = try XCTUnwrap(shell("sleep 20", timeout: 0.5, wait: 4), "it was stopped")
        XCTAssertNotEqual(r.status, 0)
        XCTAssertLessThan(r.seconds, 3)
    }

    func testAProgramItLeavesRunningDoesntHoldItUp() throws {
        let r = try XCTUnwrap(shell("sleep 4 & echo started", wait: 3), "done when the script is, not the program it started")
        XCTAssertEqual(r.out, "started\n")
        XCTAssertLessThan(r.seconds, 2)
    }

    func testLotsOfOutputDoesntStallIt() throws {
        let r = try XCTUnwrap(shell("yes kachel | head -c 2000000; echo; echo last", wait: 10))
        XCTAssertEqual(r.status, 0)
        XCTAssertLessThanOrEqual(r.out.utf8.count, 65536, "kept to 64 KB")
    }

    func testChoicesFromACommandRunInTheScriptsFolder() throws {
        try "Sam Huber\tsam@example.com\nAnna\n".write(to: folder.appendingPathComponent("people.tsv"), atomically: true, encoding: .utf8)
        let s = Launcher.script(path: folder.appendingPathComponent("call.sh").path, text: "# @kachel.argument Who\n# @kachel.choices cat people.tsv\n")
        let r = try XCTUnwrap(shell(Launcher.choicesLine(s, command: try XCTUnwrap(s.arguments.first?.choicesCommand))))
        XCTAssertEqual(Launcher.choices(fromOutput: r.out), [.init(title: "Sam Huber", value: "sam@example.com"), .init(title: "Anna", value: "Anna")])
    }

    // MARK: the log

    func testPickingAWindowKeepsItsTitleOutOfTheLog() throws {
        let secret = "Q3 salary review – Anna.xlsx"
        let line = BarMenu.logLine(.window(id: 7, pid: 1, app: "Microsoft Excel", title: secret, workspace: "2", focused: false))
        XCTAssertFalse(line.contains("salary") || line.contains("Anna"), line)
        XCTAssertTrue(line.contains("Microsoft Excel") && line.contains("title #"), line)
        XCTAssertEqual(BarMenu.logLine(.init(title: "Safari", kind: .app(path: "/Applications/Safari.app"))), "bar menu: Safari")
    }

    func testRunningFromTheMenuLogsNoTitles() throws {
        try startMenu()
        Log.sink = { [unowned self] in self.lines.append($0) }
        let w = sys.open("com.microsoft.Excel", title: "Q3 salary review – Anna.xlsx", pid: 10)
        refresh()
        for item in wm.openWindows() { wm.runMenuItem(item, arguments: []) }
        _ = w
        for line in lines { XCTAssertFalse(line.contains("salary") || line.contains("Anna"), line) }
    }
}

/// `kachel menu`: what goes over the socket, both ways.
final class MenuPickProtocolTests: XCTestCase {
    func testTheLinesGetThere() throws {
        let request = try XCTUnwrap(Ctl.pickRequest(prompt: "Call", input: "Anna Keller\n\n  Ben Walter  \r\nSam \"Huber\"\n"))
        XCTAssertTrue(request.hasPrefix("menu-pick ") && request.hasSuffix("\n"))
        XCTAssertFalse(request.dropLast().contains("\n"), "one line")
        let (prompt, lines) = try XCTUnwrap(Ctl.pickPayload(String(request.dropFirst("menu-pick ".count).dropLast())))
        XCTAssertEqual(prompt, "Call")
        XCTAssertEqual(lines, ["Anna Keller", "Ben Walter", "Sam \"Huber\""])
    }

    func testNoPromptNoLines() throws {
        let request = try XCTUnwrap(Ctl.pickRequest(prompt: "", input: ""))
        let (prompt, lines) = try XCTUnwrap(Ctl.pickPayload(String(request.dropFirst("menu-pick ".count).dropLast())))
        XCTAssertEqual(prompt, "", "the magnifying glass")
        XCTAssertEqual(lines, [])
    }

    func testTheAnswerComesBack() {
        XCTAssertEqual(Ctl.pickResult(Ctl.pickReply("Ben Walter")), .picked("Ben Walter"))
        XCTAssertEqual(Ctl.pickResult(Ctl.pickReply("")), .picked(""), "an empty line you typed is still an answer")
        XCTAssertEqual(Ctl.pickResult(Ctl.pickReply(nil)), .none(""), "esc: nothing, and no message")
        XCTAssertEqual(Ctl.pickResult("error\nnot a menu this Kachel understands"), .none("not a menu this Kachel understands"))
    }

    func testGarbageIsntAMenu() {
        XCTAssertNil(Ctl.pickPayload("not base64!"))
        XCTAssertNil(Ctl.pickPayload(Data("{\"prompt\": 1}".utf8).base64EncodedString()))
    }
}

/// The menu itself: one open at a time, and everyone who opened one hears how it ended.
final class BarMenuOpeningTests: XCTestCase {
    private func host() -> BarMenu.Host {
        BarMenu.Host(frame: NSRect(x: 0, y: 0, width: 600, height: 30), appearance: nil, fill: .blur, fontSize: 13) { _ in }
    }

    func testASecondMenuCancelsTheFirstAndBothHearIt() {
        _ = NSApplication.shared
        let menu = BarMenu()
        menu.activates = false
        var first: [String] = [], second: [String] = []
        func name(_ o: BarMenu.Outcome) -> String {
            switch o { case .cancelled: "cancelled"; case .text(let t): "text \(t)"; case .run(let i, _): "run \(i.title)"; case .bring(let i): "bring \(i.title)" }
        }
        menu.open(items: [.init(title: "Anna", kind: .choice)], prompt: "Call", recent: [], picking: true, host: host()) { first.append(name($0)) }
        XCTAssertTrue(menu.isOpen)
        menu.open(items: [.init(title: "Ben", kind: .choice)], prompt: "", recent: [], picking: true, host: host()) { second.append(name($0)) }
        XCTAssertEqual(first, ["cancelled"], "the first kachel menu gets its answer: none")
        XCTAssertEqual(second, [], "the second is still open")
        menu.close()
        XCTAssertEqual(second, ["cancelled"])
        XCTAssertEqual(first, ["cancelled"], "told once")
        XCTAssertFalse(menu.isOpen)
    }

    func testTheMatchesStandBesideWhatYouTypeAndDontJump() {
        let strip = MenuStrip(frame: NSRect(x: 0, y: 0, width: 900, height: 30))
        strip.makeRoom(for: "")
        let empty = strip.fieldWidth
        strip.makeRoom(for: "no")
        XCTAssertEqual(strip.fieldWidth, empty, "a letter or two moves nothing")
        XCTAssertLessThan(empty, 70, "no hole after what you typed")
        strip.makeRoom(for: "microsoft teams")
        XCTAssertGreaterThan(strip.fieldWidth, empty)
        strip.makeRoom(for: String(repeating: "long ", count: 80))
        XCTAssertLessThanOrEqual(strip.fieldWidth, 360, "the matches keep their room")
    }

    func testNothingShowsUntilYouTypeOrAskForIt() {
        _ = NSApplication.shared
        let menu = BarMenu()
        menu.activates = false
        let items = ["Notes", "Safari"].map { Launcher.Item(title: $0, kind: .app(path: "/Applications/\($0).app")) }
        var ended = 0
        func press(_ key: Selector) { _ = menu.control(NSTextField(), textView: NSTextView(), doCommandBy: key) }
        menu.open(items: items, prompt: "", recent: [], picking: false, host: host()) { _ in ended += 1 }
        XCTAssertEqual(menu.shown, [], "only the prompt")
        press(#selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(ended, 0, "↩ runs nothing you can't see")
        XCTAssertTrue(menu.isOpen)
        press(#selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(menu.shown.map(\.title), ["Notes", "Safari"], "⇥ brings the list")
        menu.close()
        menu.open(items: items, prompt: "", recent: [], picking: false, host: host()) { _ in }
        XCTAssertEqual(menu.shown, [], "empty again the next time")
        menu.close()
    }

    func testKachelMenuShowsItsLinesAtOnce() {
        _ = NSApplication.shared
        let menu = BarMenu()
        menu.activates = false
        menu.open(items: ["Anna", "Ben"].map { .init(title: $0, kind: .choice) }, prompt: "Call", recent: [], picking: true, host: host()) { _ in }
        XCTAssertEqual(menu.shown.map(\.title), ["Anna", "Ben"])
        menu.close()
    }

    private func cmdKey(_ chars: String, keyCode: UInt16) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                         characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: keyCode)!
    }

    private func items() -> [Launcher.Item] {
        [.window(id: 7, pid: 1, app: "Safari", title: "Docs", workspace: "3", focused: false),
         Launcher.Item(title: "Notes", kind: .app(path: "/Applications/Notes.app")),
         Launcher.Item(title: "Safari Technology Preview", kind: .app(path: "/Applications/Safari Technology Preview.app"))]
    }

    func testCommandReturnBringsTheWindowHere() {
        _ = NSApplication.shared
        let menu = BarMenu()
        menu.activates = false
        var outcome: BarMenu.Outcome?
        menu.open(items: items(), prompt: "", recent: [], picking: false, host: host()) { outcome = $0 }
        menu.type("saf")
        XCTAssertTrue(menu.key(cmdKey("\r", keyCode: 36)))
        guard case .bring(let item)? = outcome, case .window(let id, _, _, _, _) = item.kind else { return XCTFail("\(String(describing: outcome))") }
        XCTAssertEqual(id, 7)
    }

    func testCommandNumberRunsThatMatch() {
        _ = NSApplication.shared
        let menu = BarMenu()
        menu.activates = false
        var outcome: BarMenu.Outcome?
        menu.open(items: items(), prompt: "", recent: [], picking: false, host: host()) { outcome = $0 }
        menu.type("saf")
        XCTAssertEqual(menu.shown.count, 2)
        XCTAssertTrue(menu.key(cmdKey("2", keyCode: 19)))
        guard case .run(let item, _)? = outcome else { return XCTFail() }
        XCTAssertEqual(item.title, "Safari Technology Preview")
    }

    func testNothingMatchesOffersTheWebAndTheShell() {
        _ = NSApplication.shared
        let menu = BarMenu()
        menu.activates = false
        menu.open(items: items(), prompt: "", recent: [], picking: false, host: host()) { _ in }
        menu.type("uptime")
        XCTAssertEqual(menu.shown.map(\.kind), [.webSearch("uptime"), .shell("uptime")])
        menu.close()
    }

    func testAMarkTakesTheFirstKey() {
        _ = NSApplication.shared
        let menu = BarMenu()
        menu.activates = false
        var got: String?
        menu.open(items: [], prompt: "Mark as", recent: [], picking: true, oneKey: true, host: host()) {
            if case .text(let t) = $0 { got = t }
        }
        menu.type("e")
        XCTAssertEqual(got, "e")
        XCTAssertFalse(menu.isOpen)
    }
}
