import XCTest
@testable import Kachel
@testable import KachelCore

/// config.yaml on disk: loading, changes from Settings, rolling back a bad
/// change, and Settings' undo. Each test has a file of its own.
final class ConfigFileTests: XCTestCase {
    private var dir: URL!
    private var file: URL { dir.appendingPathComponent("kachel/config.yaml") }

    override func setUp() {
        Log.enabled = false
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("kachel-config-\(UUID().uuidString)")
        Config.url = dir.appendingPathComponent("kachel/config.yaml")
        try? FileManager.default.createDirectory(at: Config.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        Config.reload = { Config.load(force: true) }
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        Config.url = Config.defaultURL
        Config.reload = { WindowManager.shared.reload() }
        Config.use(.defaults)
    }

    private func text() -> String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }
    private func write(_ t: String) { try! t.write(to: file, atomically: true, encoding: .utf8) }

    // MARK: loading

    func testFirstStartWritesTheCommentedDefaults() {
        XCTAssertTrue(Config.load(force: true))
        XCTAssertEqual(text(), Settings.defaultYAML)
        XCTAssertNil(Config.error)
    }

    func testReloadsOnlyWhenTheFileChanged() throws {
        Config.load(force: true)
        XCTAssertFalse(Config.load(), "unchanged")
        write(text() + "\n# a comment\n")
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: file.path)
        XCTAssertTrue(Config.load())
    }

    func testABrokenFileKeepsThePreviousSettings() {
        write("gap: 17\n")
        Config.load(force: true)
        XCTAssertEqual(Config.current.gap, 17)
        write("gap: [nonsense\n")
        Config.load(force: true)
        XCTAssertNotNil(Config.error)
        XCTAssertEqual(Config.current.gap, 17)
    }

    // MARK: changes from Settings and the bar

    func testAChangeKeepsTheRestOfTheFile() {
        write("# mine\ngap: 4   # small\nlayout: tall\n")
        Config.load(force: true)
        XCTAssertNil(Config.edit { Settings.setTopLevel($0, key: "gap", value: "12") })
        XCTAssertTrue(text().contains("# mine"))
        XCTAssertTrue(text().contains("layout: tall"))
        XCTAssertEqual(Config.current.gap, 12)
    }

    func testAChangeThatWouldntLoadIsRolledBack() {
        write("gap: 4\n")
        Config.load(force: true)
        let error = Config.edit { $0 + "workspaces: [unclosed\n" }
        XCTAssertNotNil(error)
        XCTAssertEqual(text(), "gap: 4\n")
        XCTAssertEqual(Config.current.gap, 4)
    }

    func testBarWidgetsAndRulesAreWrittenInPlace() {
        write("# mine\nbar:\n  left: [workspaces, layout, title]\n")
        Config.load(force: true)
        Config.toggleWidget(.layout)
        Config.load(force: true)
        XCTAssertEqual(Config.current.bar.left, [.workspaces, .title])
        Config.setRule(app: "com.example.app", rule: Rule(app: "com.example.app", workspace: "3"), comment: nil)
        Config.load(force: true)
        XCTAssertNil(Config.error)
        XCTAssertTrue(text().contains("# mine"))
        XCTAssertTrue(text().contains("com.example.app"))
    }

    // MARK: Settings → Scripting

    func testHooksFromSettings() {
        typealias Hook = KSettings.Hook
        write("gap: 4  # mine\nkeys: {}\n")
        Config.load(force: true)
        let m = SettingsModel()
        m.addHook(Hook(event: "window-opened", command: "~/bin/place.sh"))
        m.addHook(Hook(event: "workspace", command: #"echo "$KACHEL_WORKSPACE" >> ~/ws\ log"#))
        m.addHook(Hook(event: "config", command: "   "))
        // Listed in the order of the events, whatever order they were added in.
        XCTAssertEqual(Config.current.hookList, [Hook(event: "workspace", command: #"echo "$KACHEL_WORKSPACE" >> ~/ws\ log"#),
                                                 Hook(event: "window-opened", command: "~/bin/place.sh")])
        XCTAssertTrue(text().hasPrefix("gap: 4  # mine\n"), "comments stay")

        m.setHook(at: 1, to: Hook(event: "window-closed", command: "~/bin/place.sh"))
        XCTAssertEqual(Config.current.hooks["window-closed"], ["~/bin/place.sh"])
        XCTAssertNil(Config.current.hooks["window-opened"])

        m.setHook(at: 0, to: Hook(event: "workspace", command: ""))      // the field emptied
        XCTAssertEqual(Config.current.hookList.map(\.event), ["window-closed"])
        m.setHook(at: 0, to: nil)                                         // the bin
        XCTAssertEqual(Config.current.hooks, [:])
        m.setHook(at: 5, to: nil)                                         // gone already: nothing happens

        m.undo()
        XCTAssertEqual(Config.current.hooks["window-closed"], ["~/bin/place.sh"], "undo works here too")
    }

    func testScriptFoldersFromSettings() {
        write("gap: 4\nkeys: {}\n")
        Config.load(force: true)
        let m = SettingsModel()
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        m.addScriptFolder(home + "/My Scripts")
        m.addScriptFolder("/opt/tools, odd")
        m.addScriptFolder(home + "/My Scripts")                          // twice: once
        XCTAssertEqual(Config.current.menuScripts, ["~/.config/kachel/scripts", "~/My Scripts", "/opt/tools, odd"])
        m.removeScriptFolder(at: 0)
        XCTAssertEqual(Config.current.menuScripts, ["~/My Scripts", "/opt/tools, odd"])
        m.removeScriptFolder(at: 9)
        XCTAssertEqual(Config.current.menuScripts.count, 2)
    }

    // MARK: Settings' undo (#19)

    func testUndoAndRedo() {
        write("gap: 4\n")
        Config.load(force: true)
        let m = SettingsModel()
        m.top("gap", "12")
        XCTAssertTrue(m.canUndo)
        m.undo()
        XCTAssertEqual(Config.current.gap, 4)
        XCTAssertTrue(m.canRedo)
        m.redo()
        XCTAssertEqual(Config.current.gap, 12)
    }

    /// The file changed in an editor after a change in Settings: undo would
    /// bring back the old file over that edit, so it's forgotten instead.
    func testUndoNeverOverwritesAnEditMadeElsewhere() {
        write("gap: 4\n")
        Config.load(force: true)
        let m = SettingsModel()
        m.top("gap", "12")
        write("gap: 12\nlayout: wide\n")                 // your editor
        m.undo()
        XCTAssertEqual(text(), "gap: 12\nlayout: wide\n")
        XCTAssertFalse(m.canUndo)
        XCTAssertFalse(m.canRedo)
    }

    /// A change in Settings after an edit elsewhere: undo goes back to the
    /// edited file, not further.
    func testUndoStopsAtAnEditMadeElsewhere() {
        write("gap: 4\n")
        Config.load(force: true)
        let m = SettingsModel()
        m.top("gap", "12")
        write("gap: 12\nlayout: wide\n")
        Config.load(force: true)
        m.top("gap", "20")
        m.undo()
        XCTAssertEqual(text(), "gap: 12\nlayout: wide\n")
        XCTAssertFalse(m.canUndo, "nothing from before the edit")
    }
}
