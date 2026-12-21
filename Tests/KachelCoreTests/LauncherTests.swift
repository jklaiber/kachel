import XCTest
@testable import KachelCore

/// The bar menu: what matches, scripts and their arguments.
final class LauncherTests: XCTestCase {
    private let raycast = """
    #!/bin/bash

    # Required parameters:
    # @raycast.schemaVersion 1
    # @raycast.title Call someone in Teams
    # @raycast.mode silent
    # @raycast.argument1 { "type": "text", "placeholder": "Name" }

    open "msteams://teams.microsoft.com/l/call/0/0?users=$1"
    """

    private func app(_ name: String) -> Launcher.Item { .init(title: name, kind: .app(path: "/Applications/\(name).app")) }
    private var call: Launcher.Item {
        let s = Launcher.script(path: "/s/call.sh", text: raycast)
        return .init(title: s.title, kind: .script(s))
    }

    func testRaycastScript() {
        let s = Launcher.script(path: "/s/call.sh", text: raycast)
        XCTAssertEqual(s.title, "Call someone in Teams")
        XCTAssertEqual(s.keywords, ["call"])
        XCTAssertEqual(s.arguments, [.init(placeholder: "Name", optional: false)])
        XCTAssertEqual(s.interpreter, "/bin/bash")
    }

    func testPlainScriptIsNamedByItsFile() {
        let s = Launcher.script(path: "/s/open-ticket.py", text: "#!/usr/bin/env python3\nprint(1)\n")
        XCTAssertEqual(s.title, "Open ticket")
        XCTAssertEqual(s.keywords, ["open-ticket", "open"])
        XCTAssertEqual(s.arguments, [])
        XCTAssertEqual(s.interpreter, "/usr/bin/env python3")
    }

    func testOptionalAndSeveralArguments() {
        let s = Launcher.script(path: "/s/t.sh", text: """
        // @raycast.title Translate
        // @raycast.argument2 { "type": "text", "placeholder": "to", "optional": true }
        // @raycast.argument1 { "type": "text", "placeholder": "text" }
        """)
        XCTAssertEqual(s.arguments.map(\.placeholder), ["text", "to"])
        XCTAssertEqual(s.arguments.map(\.optional), [false, true])
    }

    func testTypingANameAndAnArgument() throws {
        let items = [app("Calendar"), call]
        let (item, arg) = try XCTUnwrap(Launcher.argumentMode("call sam huber", in: items))
        XCTAssertEqual(item, call)
        XCTAssertEqual(arg, "sam huber")
        XCTAssertNil(Launcher.argumentMode("call", in: items), "not before the space")
        XCTAssertNil(Launcher.argumentMode("cal", in: items))
        XCTAssertNotNil(Launcher.argumentMode("Call Someone In Teams sam", in: items), "the whole title works too")
    }

    func testArgumentsSplit() {
        XCTAssertEqual(Launcher.split("sam huber", into: 1), ["sam huber"])
        XCTAssertEqual(Launcher.split("hello world fr", into: 2), ["hello", "world fr"])
        XCTAssertEqual(Launcher.split("  ", into: 1), [])
    }

    func testMatchesBestFirst() {
        let items = [app("Safari Technology Preview"), app("Mail"), app("Safari"), app("Messages")]
        XCTAssertEqual(Launcher.results("saf", in: items).map(\.title), ["Safari", "Safari Technology Preview"])
        XCTAssertEqual(Launcher.results("zzz", in: items), [])
    }

    func testRecentUseDoesNotBeatAWordStart() {
        let items = [app("System Settings"), app("Terminal"), app("TextEdit"), app("Microsoft Teams")]
        let r = Launcher.results("te", in: items, recent: [app("System Settings").key]).map(\.title)
        XCTAssertEqual(r.last, "System Settings")
        // Among word starts, recent use still lifts.
        XCTAssertEqual(Launcher.results("te", in: items, recent: [app("Microsoft Teams").key]).first?.title, "Microsoft Teams")
    }

    private func window(_ app: String, _ title: String, id: WindowID, focused: Bool = false) -> Launcher.Item {
        .window(id: id, pid: 1, app: app, title: title, workspace: "3", focused: focused)
    }

    func testWindowsComeBeforeTheirApp() {
        let items = [app("Slack"), window("Slack", "#team", id: 7), app("Safari")]
        XCTAssertEqual(Launcher.results("slack", in: items).map(\.title), ["Slack — #team", "Slack"])
        XCTAssertEqual(Launcher.results("team", in: items).first?.title, "Slack — #team", "by the window's title too")
        XCTAssertEqual(items[1].detail, "3")
    }

    func testTheWindowYoureInGoesLast() {
        let items = [window("Mail", "Inbox", id: 1, focused: true), window("Music", "", id: 2), app("Maps")]
        XCTAssertEqual(Launcher.results("m", in: items).last?.title, "Mail — Inbox")
        XCTAssertEqual(Launcher.results("", in: items).map(\.title), ["Music", "Maps", "Mail — Inbox"])
    }

    func testWindowActions() {
        let items = Launcher.commands(workspaces: ["1", "2", "3", "4"], scratchpads: [], layouts: [], screens: 2)
        XCTAssertEqual(Launcher.results("move 4", in: items).first?.title, "Move window to workspace 4")
        XCTAssertNotNil(items.first { $0.title == "Close window" })
        XCTAssertNotNil(items.first { $0.title == "Move window to next display" })
        XCTAssertNil(Launcher.commands(workspaces: ["1"], scratchpads: [], layouts: []).first { $0.title == "Move window to next display" },
                     "one display: nowhere to move to")
    }

    func testKeepAwakeCommand() throws {
        func parse(_ s: String) throws -> Command { try Settings.parseCommand(s, workspaceCount: 9, context: "t") }
        XCTAssertEqual(try parse("keep-awake 8h"), .keepAwake(minutes: 480))
        XCTAssertEqual(try parse("caffeinate 1h30m"), .keepAwake(minutes: 90))
        XCTAssertEqual(try parse("keep-awake"), .keepAwake(minutes: nil))
        XCTAssertEqual(try parse("keep-awake off"), .keepAwakeOff)
        XCTAssertEqual(try parse("decaffeinate"), .keepAwakeOff)
        XCTAssertThrowsError(try parse("keep-awake forever"))
        for c in [Command.keepAwake(minutes: 90), .keepAwake(minutes: nil), .keepAwakeOff] {
            XCTAssertEqual(try parse(c.configText), c, "configText reads back")
        }
        XCTAssertTrue(KachelLink.allowed(.keepAwake(minutes: 480)), "kachel://keep-awake/8h works")
    }

    /// Like Raycast's caffeinate: "caffeinate 8 hours", "decaffeinate".
    func testKeepAwakeInTheMenu() {
        let items = Launcher.commands(workspaces: ["1", "2"], scratchpads: [], layouts: [], keepAwake: [60, 480])
        XCTAssertEqual(Launcher.results("caffeinate 8", in: items).first?.kind, .command("keep-awake 8h"))
        XCTAssertEqual(Launcher.results("keep awake 8 hours", in: items).first?.kind, .command("keep-awake 8h"))
        XCTAssertEqual(Launcher.results("decaffeinate", in: items).first?.kind, .command("keep-awake off"))
        XCTAssertEqual(Launcher.results("caffeinate off", in: items).first?.kind, .command("keep-awake off"))
        XCTAssertNotNil(items.first { $0.kind == .command("keep-awake") }, "until turned off")
        XCTAssertNil(items.first { $0.kind == .command("keep-awake 2h") }, "only your times")

        // Any time you type, also ones that aren't in the list.
        XCTAssertEqual(Launcher.keepAwake("caffeinate 3 hours")?.kind, .command("keep-awake 3h"))
        XCTAssertEqual(Launcher.keepAwake("Caffeinate for 1 hour 30 minutes")?.kind, .command("keep-awake 1h30m"))
        XCTAssertEqual(Launcher.keepAwake("keep awake 45 min")?.kind, .command("keep-awake 45m"))
        XCTAssertEqual(Launcher.keepAwake("caffeinate 8")?.kind, .command("keep-awake 8h"), "a bare number is hours")
        XCTAssertEqual(Launcher.keepAwake("caffeinate 3 hours")?.title, "Keep awake for 3 hours")
        for not in ["caffeinate", "caffeinate off", "caffeinate soon", "safari 3h", "caffeinate 9 days"] {
            XCTAssertNil(Launcher.keepAwake(not), not)
        }
    }

    func testSilentScripts() {
        XCTAssertTrue(Launcher.script(path: "/s/call.sh", text: raycast).silent)
        XCTAssertFalse(Launcher.script(path: "/s/x.sh", text: "# @raycast.mode compact\n").silent)
    }

    func testDropdownChoices() {
        let s = Launcher.script(path: "/s/call.sh", text: """
        # @raycast.argument1 { "type": "dropdown", "placeholder": "Who", "data": [{"title": "Sam Huber", "value": "sam@x.ch"}, {"title": "Anna", "value": "anna@x.ch"}] }
        """)
        XCTAssertEqual(s.arguments.first?.choices, [.init(title: "Sam Huber", value: "sam@x.ch"), .init(title: "Anna", value: "anna@x.ch")])
    }

    func testKachelsOwnLines() {
        let s = Launcher.script(path: "/s/call.sh", text: """
        #!/bin/bash
        # @kachel.title Call in Teams
        # @kachel.argument Who
        # @kachel.choices cat people.tsv
        # @kachel.argument Note (optional)
        # @kachel.silent
        """)
        XCTAssertEqual(s.title, "Call in Teams")
        XCTAssertEqual(s.keywords, ["call"])
        XCTAssertEqual(s.arguments, [.init(placeholder: "Who", optional: false, choicesCommand: "cat people.tsv"),
                                     .init(placeholder: "Note", optional: true)])
        XCTAssertTrue(s.silent)
        XCTAssertEqual(Launcher.script(path: "/s/x.py", text: "# @kachel.choices ./people.sh\n").arguments.first?.choicesCommand,
                       "./people.sh", "choices alone: for a first argument")
    }

    func testChoicesFromACommand() {
        XCTAssertEqual(Launcher.choices(fromOutput: "Sam Huber\tsam@x.ch\nAnna\n\n"),
                       [.init(title: "Sam Huber", value: "sam@x.ch"), .init(title: "Anna", value: "Anna")])
        let s = Launcher.script(path: "/s/call.sh", text: "# @kachel.argument Who\n")
        XCTAssertTrue(Launcher.choicesLine(s, command: "./people.sh").hasSuffix("cd '/s' && ./people.sh"))
    }

    private let who = Launcher.Argument(placeholder: "Who", optional: false)
    private let note = Launcher.Argument(placeholder: "Note", optional: true)
    private let text = Launcher.Argument(placeholder: "Text", optional: false)

    func testAChoiceTakesThePlaceOfWhatYouTyped() {
        XCTAssertEqual(Launcher.enter("sa", choice: "sam.huber@example.com", arguments: [who]), .run(["sam.huber@example.com"]))
        XCTAssertEqual(Launcher.enter("", choice: "sam", arguments: [who]), .run(["sam"]), "nothing typed: the first choice")
        // A choice with spaces stays one argument, even before another.
        XCTAssertEqual(Launcher.enter("sa", choice: "Sam Huber", arguments: [who, text]), .typeMore("Sam Huber "),
                       "another argument is needed: type it")
        XCTAssertEqual(Launcher.enter("hello sv", choice: "Sven Roth", arguments: [text, who]), .run(["hello", "Sven Roth"]))
        XCTAssertEqual(Launcher.enter("sa", choice: "sam", arguments: [who, note]), .run(["sam"]), "the optional one can wait")
    }

    func testEnterWithoutAChoice() {
        XCTAssertEqual(Launcher.enter("sam huber", choice: nil, arguments: [who]), .run(["sam huber"]))
        XCTAssertEqual(Launcher.enter("", choice: nil, arguments: [who]), .missing)
        XCTAssertEqual(Launcher.enter("  ", choice: nil, arguments: [who]), .missing)
        XCTAssertEqual(Launcher.enter("sam", choice: nil, arguments: [who, text]), .missing)
        XCTAssertEqual(Launcher.enter("sam", choice: nil, arguments: [who, note]), .run(["sam"]))
        XCTAssertEqual(Launcher.enter("", choice: nil, arguments: [note]), .run([]))
    }

    func testWhatAScriptSaid() {
        XCTAssertEqual(Launcher.lastLine("working\nCalling Sam\n\n  \n"), "Calling Sam")
        XCTAssertEqual(Launcher.lastLine("\u{1B}[32m✓ done\u{1B}[0m\n"), "✓ done", "colours aside")
        XCTAssertEqual(Launcher.lastLine("\u{1B}[?25lhidden cursor\n"), "hidden cursor")
        XCTAssertEqual(Launcher.lastLine("a\r\nb\r\n"), "b")
        XCTAssertEqual(Launcher.lastLine(""), "")
        XCTAssertEqual(Launcher.lastLine("\n\n"), "")
    }

    func testArgumentPosition() {
        XCTAssertEqual(Launcher.argumentPosition("sam hu", count: 1).part, "sam hu")
        let p = Launcher.argumentPosition("hello wor", count: 2)
        XCTAssertEqual(p.index, 1); XCTAssertEqual(p.part, "wor"); XCTAssertEqual(p.before, "hello ")
        XCTAssertEqual(Launcher.argumentPosition("hello", count: 2).index, 0)
        XCTAssertEqual(Launcher.argumentPosition("hello ", count: 2).part, "")
    }

    func testRecentComesFirst() {
        let items = [app("Mail"), app("Music"), app("Messages")]
        XCTAssertEqual(Launcher.results("", in: items, recent: [app("Music").key]).map(\.title), ["Music", "Mail", "Messages"])
        XCTAssertEqual(Launcher.results("m", in: items, recent: [app("Messages").key]).first?.title, "Messages")
    }

    /// `kachel menu` lines keep their order.
    func testChoicesKeepTheirOrder() {
        let items = ["Zoe", "Anna", "Ben"].map { Launcher.Item(title: $0, kind: .choice) }
        XCTAssertEqual(Launcher.results("", in: items).map(\.title), ["Zoe", "Anna", "Ben"])
    }

    func testScriptsMatchByKeyword() {
        XCTAssertEqual(Launcher.results("call", in: [app("Calculator"), call]).first, call)
    }

    func testShellLine() {
        let s = Launcher.script(path: "/Users/me/My Scripts/call.sh", text: raycast)
        let line = Launcher.shellLine(s, arguments: ["Sam O'Neil"], executable: true)
        XCTAssertTrue(line.hasSuffix("cd '/Users/me/My Scripts' && exec '/Users/me/My Scripts/call.sh' 'Sam O'\\''Neil'"), line)
        XCTAssertTrue(line.contains("/opt/homebrew/bin"))
        let viaShebang = Launcher.shellLine(s, arguments: [], executable: false)
        XCTAssertTrue(viaShebang.hasSuffix("exec /bin/bash '/Users/me/My Scripts/call.sh'"), viaShebang)
    }

    /// spawn, the terminal, scratchpads and bar widgets find Homebrew's and
    /// Nix's tools like scripts and hooks do, before the system's.
    func testToolEnvironment() {
        let env = Launcher.toolEnvironment(["HOME": "/Users/me", "USER": "me", "PATH": "/usr/bin:/bin:/opt/homebrew/bin", "LANG": "de_CH.UTF-8"])
        XCTAssertEqual(env["PATH"], "/opt/homebrew/bin:/usr/local/bin:/Users/me/.nix-profile/bin:/etc/profiles/per-user/me/bin:/run/current-system/sw/bin:/usr/bin:/bin")
        XCTAssertEqual(env["LANG"], "de_CH.UTF-8")
        XCTAssertEqual(env["HOME"], "/Users/me")
        XCTAssertTrue(Launcher.toolEnvironment(["HOME": "/Users/me", "USER": "me"])["PATH"]!.hasSuffix(":/usr/bin:/bin:/usr/sbin:/sbin"))
    }

    func testKachelCommands() {
        let c = Launcher.commands(workspaces: ["1", "web"], scratchpads: ["notes"], layouts: [.tall])
        let byTitle = Dictionary(c.map { ($0.title, $0.kind) }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(byTitle["Workspace web"], .command("workspace 2"))
        XCTAssertEqual(byTitle["Scratchpad notes"], .command("scratchpad notes"))
        XCTAssertEqual(byTitle["Layout: Tall"], .command("layout tall"))
        XCTAssertEqual(byTitle["Kachel Settings"], .command("settings"))
        for item in c {
            guard case .command(let text) = item.kind else { continue }
            XCTAssertNoThrow(try Settings.parseCommand(text, workspaceCount: 2, context: "test"), text)
        }
    }

    func testConfig() throws {
        let s = try Settings.parse("menu-scripts: [~/scripts, ~/raycast]\nkeys:\n  mod-d: menu\n")
        XCTAssertEqual(s.menuScripts, ["~/scripts", "~/raycast"])
        XCTAssertEqual(s.keys.values.first, .menu)
        XCTAssertEqual(try Settings.parse("").menuScripts, ["~/.config/kachel/scripts"])
        XCTAssertEqual(Command.menu.configText, "menu")
    }
}

/// How a match reads in the menu.
final class LauncherLookTests: XCTestCase {
    private func win(_ id: WindowID, _ app: String, _ title: String, _ ws: String = "1") -> Launcher.Item {
        .window(id: id, pid: 1, app: app, title: title, workspace: ws, focused: false)
    }
    private func app(_ name: String) -> Launcher.Item { .init(title: name, kind: .app(path: "/Applications/\(name).app")) }

    func testAWindowIsItsAppUntilYouType() {
        let items = [win(1, "Notes", "Ideas", "3")]
        XCTAssertEqual(Launcher.looks(items, query: ""), [.init(name: "Notes", badge: "3")])
        XCTAssertEqual(Launcher.looks(items, query: "no"), [.init(name: "Notes", nameLetters: [0, 1], title: "Ideas", badge: "3")])
    }

    func testTwoWindowsOfAnAppAreToldApart() {
        let l = Launcher.looks([win(1, "Terminal", "zsh"), win(2, "Terminal", "server"), win(3, "Mail", "Inbox")], query: "")
        XCTAssertEqual(l.map(\.title), ["zsh", "server", nil])
    }

    func testATitleThatOnlyRepeatsTheAppIsLeftOut() {
        XCTAssertNil(Launcher.looks([win(1, "Claude", "Claude")], query: "cl")[0].title)
        XCTAssertNil(Launcher.looks([win(1, "Claude", "")], query: "cl")[0].title)
    }

    func testOpenOnlyWhereTheNameMeansTwoThings() {
        let l = Launcher.looks([win(1, "Notes", "Ideas"), app("Notes"), app("Numbers")], query: "n")
        XCTAssertEqual(l.map(\.verb), [nil, "Open", nil])
        XCTAssertEqual(l[1].spoken, "Open Notes")
        XCTAssertEqual(l[0].spoken, "Notes, Ideas, workspace 1")
    }

    func testLettersAreMarkedWhereTheyMatched() {
        let l = Launcher.looks([win(1, "Slack", "design team")], query: "sl des")[0]
        XCTAssertEqual(l.nameLetters, [0, 1])
        XCTAssertEqual(l.titleLetters, [0, 1, 2])
        // Found by another word than its name: nothing to mark.
        let awake = Launcher.Item(title: "Keep awake", kind: .command("keep-awake"), aliases: ["caffeinate"])
        XCTAssertEqual(Launcher.looks([awake], query: "caff")[0].nameLetters, [])
        // A sum isn't a match of what you typed.
        XCTAssertEqual(Launcher.looks([.init(title: "= 36", kind: .result("36"))], query: "3")[0].nameLetters, [])
    }

    func testALongTitleShowsThePartYouTyped() {
        let title = "A very long page title about everything and then the budget for next year, all of it"
        let plain = Launcher.looks([win(1, "Safari", title)], query: "saf")[0]
        XCTAssertEqual(plain.title, "A very long page title about …")
        let l = Launcher.looks([win(1, "Safari", title)], query: "budget")[0]
        let shown = Array(l.title!)
        XCTAssertEqual(shown.count, 30)
        XCTAssertEqual(shown.first, "…")
        XCTAssertEqual(String(l.titleLetters.map { shown[$0] }), "budget")
    }

    func testExcerptAtTheEnds() {
        XCTAssertEqual(Launcher.excerpt("short", letters: [1], limit: 5).text, "short")
        let end = Launcher.excerpt("0123456789abcdefghij", letters: [18, 19], limit: 8)
        XCTAssertEqual(end.text, "…defghij")
        XCTAssertEqual(end.letters, [6, 7])
        // Letters too far apart for the room: what fits is marked, nothing outside.
        let wide = Launcher.excerpt("a123456789123456789z", letters: [0, 19], limit: 8)
        XCTAssertEqual(wide.text.count, 8)
        XCTAssertTrue(wide.letters.allSatisfy { $0 < 8 })
    }
}

final class LauncherCompletionTests: XCTestCase {
    func testTheRestOfTheFirstMatch() {
        let safari = Launcher.Item(title: "Safari", kind: .app(path: "/Applications/Safari.app"))
        XCTAssertEqual(Launcher.completion("saf", first: safari), "ari")
        XCTAssertEqual(Launcher.completion("SAF", first: safari), "ari")
        XCTAssertEqual(Launcher.completion("sfr", first: safari), "", "only when it starts that way")
        XCTAssertEqual(Launcher.completion("", first: safari), "")
        XCTAssertEqual(Launcher.completion("safari", first: safari), "")
        XCTAssertEqual(Launcher.completion("= 8", first: Launcher.Item(title: "= 84", kind: .result("84"))), "")
        let notes = Launcher.Item.window(id: 1, pid: 1, app: "Notes", title: "Ideas", workspace: "3", focused: false)
        XCTAssertEqual(Launcher.completion("no", first: notes), "tes", "a window: its app's name, not its title")
    }

    func testFallbacks() {
        XCTAssertEqual(Launcher.fallbacks("  ").count, 0)
        XCTAssertEqual(Launcher.fallbacks("uptime ").map(\.kind), [.webSearch("uptime"), .shell("uptime")])
        XCTAssertEqual(Launcher.searchURL("a&b c")?.absoluteString, "https://www.google.com/search?q=a%26b%20c")
    }

    func testMarksAndProjectsAreInTheMenu() {
        let titles = Launcher.commands(workspaces: ["1"], scratchpads: [], layouts: [], projects: ["work"]).map(\.title)
        XCTAssertTrue(titles.contains("Project work"))
        XCTAssertTrue(titles.contains("Go to a marked window"))
        XCTAssertTrue(titles.contains("Previous window (back and forth)"))
    }
}
