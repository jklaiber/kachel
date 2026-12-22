import SwiftUI
import XCTest
@testable import Kachel
@testable import KachelCore

/// The parts of the settings pages that decide something.
final class SettingsControlsTests: XCTestCase {
    func testAPastedCommandBecomesOneLine() {
        XCTAssertEqual(BoxedField.oneLine(old: "", new: "open -a Notes\n"), "open -a Notes")
        XCTAssertEqual(BoxedField.oneLine(old: "a", new: "a\n b\r\nc"), "a  b c")
        XCTAssertNil(BoxedField.oneLine(old: "a", new: "ab"), "nothing to change")
        XCTAssertNil(BoxedField.oneLine(old: "a\nb", new: "a\nbc"), "a script of several lines keeps them")
    }

    func testTheWindowFitsTheDisplay() {
        XCTAssertEqual(SettingsWindow.startSize(on: NSSize(width: 2560, height: 1400)), NSSize(width: 1000, height: 740))
        XCTAssertEqual(SettingsWindow.startSize(on: NSSize(width: 1280, height: 720)), NSSize(width: 1000, height: 640))
        XCTAssertEqual(SettingsWindow.startSize(on: NSSize(width: 800, height: 500)), SettingsWindow.minSize)
        XCTAssertEqual(SettingsWindow.startSize(on: nil), NSSize(width: 1000, height: 740))
    }

    func testARulesLine() {
        XCTAssertEqual(RuleRow.summary(Rule(app: "a", workspace: "3")), "Workspace 3")
        var r = Rule(app: "a")
        XCTAssertEqual(RuleRow.summary(r), "Does nothing yet")
        r.float = true; r.hide = .minimize; r.titleNot = ["x"]
        XCTAssertEqual(RuleRow.summary(r), "Floats, minimized when out of sight, only some windows")
    }

    /// Removing a rule keeps the ones after it open, now one place up.
    func testOpenRulesFollowARemoval() {
        XCTAssertEqual(RulesPane.after(removing: 1, [0, 1, 3]), [0, 2])
        XCTAssertEqual(RulesPane.after(removing: 4, [0, 1]), [0, 1])
    }

    func testOpenRulesFollowAMove() {
        XCTAssertEqual(RulesPane.after(moving: 1, by: 1, [1]), [2])
        XCTAssertEqual(RulesPane.after(moving: 1, by: -1, [0, 3]), [1, 3])
        XCTAssertEqual(RulesPane.after(moving: 0, by: 1, [0, 1]), [0, 1], "both open: both stay open")
    }

    func testFindingAShortcut() {
        let c = KeyChord(modifiers: [.alt, .shift], key: "3")
        XCTAssertTrue(ShortcutsPane.matches("", c, .shift(2)))
        XCTAssertTrue(ShortcutsPane.matches("move 3", c, .shift(2)))
        XCTAssertTrue(ShortcutsPane.matches("⌥⇧3", c, .shift(2)))
        XCTAssertTrue(ShortcutsPane.matches("grafana", c, .spawn("open https://grafana.example.com")))
        XCTAssertFalse(ShortcutsPane.matches("move layout", c, .shift(2)))
    }

    func testTheMasterIsTheFirstEntryWithAWindow() {
        let quiet = Project.Item.run(.init("shortcuts run x")), chrome = Project.Item.run(.init("open", app: "Google Chrome"))
        XCTAssertEqual(PlaceRow.master([quiet, chrome, .app("Slack")]), 1)
        XCTAssertEqual(PlaceRow.master([.app("Slack"), chrome]), 0)
        XCTAssertNil(PlaceRow.master([quiet]))
    }

    func testADateFormatShowsAnExample() {
        XCTAssertEqual(BarPane.example("yyyy", or: "HH", now: Screenshots.demoNow), "Shows 2026")
        XCTAssertEqual(BarPane.example("", or: "yyyy", now: Screenshots.demoNow), "Shows 2026", "empty: the standard one")
    }

    // MARK: typing

    private final class Typed: ObservableObject { @Published var text = ""; var commits: [String] = [] }
    private struct Host: View {
        @ObservedObject var t: Typed
        var command: Bool
        var onlyOnReturn: Bool
        var body: some View {
            BoxedField(title: "x", text: $t.text, prompt: "example", command: command, onlyOnReturn: onlyOnReturn) { t.commits.append(t.text) }
                .padding().frame(width: 300)
        }
    }
    private final class KeyWindow: NSWindow { override var isKeyWindow: Bool { true }; override var canBecomeKey: Bool { true } }

    /// A real field in a window: click into it, type, then Return or leave.
    @MainActor private func type(_ keys: String, command: Bool, onlyOnReturn: Bool = false, thenReturn: Bool) throws -> Typed {
        _ = NSApplication.shared
        let t = Typed()
        let w = KeyWindow(contentRect: NSRect(x: -9000, y: -9000, width: 340, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: Host(t: t, command: command, onlyOnReturn: onlyOnReturn))
        w.orderFrontRegardless()
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        settle()
        func find(_ v: NSView) -> NSView? { v is NSTextField || v is NSTextView ? v : v.subviews.lazy.compactMap(find).first }
        let field = try XCTUnwrap(find(XCTUnwrap(w.contentView)))
        w.makeFirstResponder(field)
        settle()
        let editor = try XCTUnwrap(w.firstResponder as? NSTextView)
        editor.insertText(keys, replacementRange: editor.selectedRange())
        settle()
        if thenReturn { editor.doCommand(by: #selector(NSResponder.insertNewline(_:))) } else { w.makeFirstResponder(nil) }
        settle()
        w.orderOut(nil)
        return t
    }

    @MainActor func testReturnApplies() throws {
        for command in [false, true] {
            let t = try type("open -a Notes", command: command, thenReturn: true)
            XCTAssertEqual(t.text, "open -a Notes", "Return doesn't add a line")
            XCTAssertEqual(t.commits.first, "open -a Notes")
        }
    }

    @MainActor func testLeavingApplies() throws {
        for command in [false, true] {
            XCTAssertEqual(try type("abc", command: command, thenReturn: false).commits.first, "abc")
        }
    }

    /// Adding an app by name: leaving the box isn't a yes.
    @MainActor func testAddingNeedsReturn() throws {
        XCTAssertEqual(try type("Slack", command: false, onlyOnReturn: true, thenReturn: false).commits, [])
        XCTAssertEqual(try type("Slack", command: false, onlyOnReturn: true, thenReturn: true).commits, ["Slack"])
    }

    // MARK: saving commands

    private let hard = [#"sed 's/\d\+//' ~/x.txt"#, #"echo "a\tb" 'c'"#, "echo one\necho \"two\"", #"C:\new"#, "it's # not a comment"]

    func testScratchpadAndTerminalCommandsSurviveSaving() throws {
        for c in hard {
            var p = Scratchpad(name: "term", app: "a")
            p.title = #"\d"#; p.run = c
            let t = Settings.setScratchpads(Settings.defaultYAML, [p])
            let pad = try XCTUnwrap(Settings.parse(t).scratchpads.first)
            XCTAssertEqual(pad.run, c)
            XCTAssertEqual(pad.title, #"\d"#)
            XCTAssertEqual(try Settings.parse("terminal: \(Settings.yamlScalar(c))\n").terminal, c)
        }
    }

    func testWidgetProjectAndHookCommandsSurviveSaving() throws {
        for c in hard {
            var t = Settings.setBarWidgets(Settings.defaultYAML, ["w": CustomWidget(run: c)])
            XCTAssertEqual(try Settings.parse(t).bar.custom["w"]?.run, c)
            t = Settings.setProjects(Settings.defaultYAML, [Project(name: "p", places: [.init(workspace: "1", items: [.run(.init(c, app: "A"))])])])
            XCTAssertEqual(try Settings.parse(t).project(named: "p")?.places[0].run.first?.command, c)
            t = Settings.setHooks(Settings.defaultYAML, [Settings.Hook(event: "workspace", command: c)])
            XCTAssertEqual(try Settings.parse(t).hookList.first?.command, c)
        }
    }

    func testAShortcutsCommandSurvivesSaving() throws {
        let s = try Settings.parse(Settings.defaultYAML)
        let chord = KeyChord(modifiers: [.alt, .ctrl], key: "g")
        for c in hard + ["curl -H \"Accept: text/plain\" x"] {
            let t = Settings.setKey(Settings.defaultYAML, chord: chord, chordText: "ctrl-alt-g", command: Command.spawn(c).configText, mod: s.mod)
            XCTAssertEqual(try Settings.parse(t).keys[chord], .spawn(c), c)
            let g = Settings.setNested(Settings.defaultYAML, section: "gestures", key: "swipe-up",
                                       value: Settings.commandScalar(Command.spawn(c).configText))
            XCTAssertEqual(try Settings.parse(g).gestures.up, .spawn(c), c)
        }
    }
}
