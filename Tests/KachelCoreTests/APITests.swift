import XCTest
@testable import KachelCore

/// The pieces of the `kachel` API that don't need a window manager.
final class APITargetTests: XCTestCase {
    func testWindowAndWorkspaceComeOff() throws {
        XCTAssertEqual(try API.target("shift 3 --window 4127"), API.Target(command: "shift 3", window: 4127))
        XCTAssertEqual(try API.target("--window=12 close"), API.Target(command: "close", window: 12))
        XCTAssertEqual(try API.target("layout bsp --workspace web"), API.Target(command: "layout bsp", workspace: "web"))
        XCTAssertEqual(try API.target("workspace 3"), API.Target(command: "workspace 3"))
    }

    func testMistakes() {
        XCTAssertThrowsError(try API.target("close --window")) { XCTAssertEqual(($0 as? API.TargetError)?.code, .badOption) }
        XCTAssertThrowsError(try API.target("close --window safari")) { XCTAssertEqual(($0 as? API.TargetError)?.code, .badOption) }
        XCTAssertThrowsError(try API.target("close --window 1 --workspace 2")) {
            XCTAssertEqual(($0 as? API.TargetError)?.code, .badOption)
        }
    }

    func testShellIsLeftAlone() throws {
        XCTAssertEqual(try API.target("spawn mytool --window 3").command, "spawn mytool --window 3")
        XCTAssertNil(try API.target("spawn mytool --window 3").window)
    }
}

final class APICommandsTests: XCTestCase {
    func testSemicolonsSplit() {
        XCTAssertEqual(API.commands("shift 3; workspace 3"), ["shift 3", "workspace 3"])
        XCTAssertEqual(API.commands(" ;close;; "), ["close"])
        XCTAssertEqual(API.commands(""), [])
    }

    func testSpawnTakesTheRest() {
        XCTAssertEqual(API.commands("workspace 2; spawn echo a; echo b"), ["workspace 2", "spawn echo a; echo b"])
    }
}

final class APIHookTests: XCTestCase {
    func testEnvironment() {
        let line = #"{"event":"window-opened","version":1,"window":{"id":42,"app":"Safari","bundle-id":"com.apple.Safari","floating":false},"visible":["1","2"],"previous":null}"#
        let env = API.environment(event: "window-opened", json: line)
        XCTAssertEqual(env["KACHEL_EVENT"], "window-opened")
        XCTAssertEqual(env["KACHEL_JSON"], line)
        XCTAssertEqual(env["KACHEL_WINDOW_ID"], "42")
        XCTAssertEqual(env["KACHEL_WINDOW_APP"], "Safari")
        XCTAssertEqual(env["KACHEL_WINDOW_BUNDLE_ID"], "com.apple.Safari")
        XCTAssertEqual(env["KACHEL_WINDOW_FLOATING"], "false")
        XCTAssertEqual(env["KACHEL_VISIBLE"], "1 2")
        XCTAssertEqual(env["KACHEL_PREVIOUS"], "")
        XCTAssertEqual(env["KACHEL_VERSION"], "1")
        XCTAssertNil(env["KACHEL_EVENT_EVENT"])
    }

    func testLineQuotesValues() {
        let line = API.hookLine("~/bin/x.sh", environment: ["KACHEL_EVENT": "focus", "KACHEL_WINDOW_TITLE": "it's $HOME; rm"])
        XCTAssertEqual(line, "export PATH=\"\(Launcher.toolPath):$PATH\" " + #"KACHEL_EVENT='focus' KACHEL_WINDOW_TITLE='it'\''s $HOME; rm'; ~/bin/x.sh"#)
    }

    func testTheShellSeesTheValues() throws {
        let line = API.hookLine(#"printf '%s|%s' "$KACHEL_EVENT" "$KACHEL_WINDOW_TITLE""#,
                                environment: ["KACHEL_EVENT": "focus", "KACHEL_WINDOW_TITLE": "it's $HOME; `x`"])
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", line]
        let out = Pipe()
        p.standardOutput = out
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "focus|it's $HOME; `x`")
    }
}

final class HooksConfigTests: XCTestCase {
    func testOneOrMany() throws {
        let s = try Settings.parse("""
        hooks:
          workspace: sketchybar --trigger kachel_workspace
          window-opened:
            - ~/bin/a.sh
            - ~/bin/b.sh
        """)
        XCTAssertEqual(s.hooks["workspace"], ["sketchybar --trigger kachel_workspace"])
        XCTAssertEqual(s.hooks["window-opened"], ["~/bin/a.sh", "~/bin/b.sh"])
    }

    func testUnknownEvent() {
        XCTAssertThrowsError(try Settings.parse("hooks:\n  window-moved: x\n")) {
            XCTAssertTrue("\($0)".contains("there is no event 'window-moved'"), "\($0)")
        }
    }

    func testDefaultHasNone() throws {
        XCTAssertEqual(try Settings.parse("").hooks, [:])
    }
}

final class StackSetOnTests: XCTestCase {
    func testWorksOnAnotherWorkspaceAndComesBack() {
        var ss = StackSet(tags: ["1", "2"], screenCount: 1)
        ss.insert(1); ss.insert(2)
        ss.shift(1, to: 1); ss.shift(2, to: 1)
        ss.insert(3)
        XCTAssertEqual(ss.currentWorkspaceIndex, 0)
        let before = ss.workspaces[1].windows
        ss.on(workspace: 1, window: before.last) { $0.swapMaster() }
        XCTAssertEqual(ss.currentWorkspaceIndex, 0, "still on workspace 1")
        XCTAssertEqual(ss.workspaces[1].windows.first, before.last, "the window is master there now")
        XCTAssertEqual(ss.workspaces[0].windows, [3], "yours untouched")
    }
}

/// The settings window writes hooks and script folders back into config.yaml.
final class HooksEditTests: XCTestCase {
    typealias Hook = Settings.Hook

    func roundTrip(_ text: String, _ hooks: [Hook], file: StaticString = #filePath, line: UInt = #line) throws -> String {
        let out = Settings.setHooks(text, hooks)
        XCTAssertEqual(try Settings.parse(out).hookList, hooks.filter { !$0.command.isEmpty }, out, file: file, line: line)
        return out
    }

    func testIntoTheDefaultConfigAfterTheExample() throws {
        let out = try roundTrip(Settings.defaultYAML, [Hook(event: "workspace", command: "sketchybar --trigger kachel_workspace")])
        XCTAssertTrue(out.contains("#   window-opened: ~/bin/place-window.sh\nhooks:\n  workspace: sketchybar --trigger kachel_workspace\n"), out)
    }

    func testCommandsStayExactlyAsTyped() throws {
        let hard = [
            Hook(event: "focus", command: #"echo "$KACHEL_WINDOW_TITLE" >> ~/focus\ log.txt"#),
            Hook(event: "focus", command: "printf '%s: %s\\n' a b # note"),
            Hook(event: "window-opened", command: "~/bin/place.sh"),
            Hook(event: "config", command: "yes"),
        ]
        _ = try roundTrip("gap: 4\n", hard)
    }

    func testReplacesAndKeepsComments() throws {
        let text = "gap: 4\nhooks:\n  # mine\n  layout: old.sh\nkeys: {}\n"
        let out = try roundTrip(text, [Hook(event: "layout", command: "new.sh"), Hook(event: "layout", command: "two.sh")])
        XCTAssertTrue(out.contains("  # mine"))
        XCTAssertFalse(out.contains("old.sh"))
        XCTAssertTrue(out.hasSuffix("keys: {}\n"), out)
        let none = try roundTrip(out, [])
        XCTAssertTrue(none.contains("hooks: {}"), none)
    }

    func testNoHooksNoSection() {
        XCTAssertEqual(Settings.setHooks("gap: 4\n", []), "gap: 4\n")
    }

    func testMenuScripts() throws {
        let out = Settings.setMenuScripts(Settings.defaultYAML, ["~/.config/kachel/scripts", "~/My Scripts", "~/odd,name"])
        XCTAssertEqual(try Settings.parse(out).menuScripts, ["~/.config/kachel/scripts", "~/My Scripts", "~/odd,name"])
        XCTAssertEqual(out.components(separatedBy: "menu-scripts:").count, 2, "replaced, not added")
    }
}
