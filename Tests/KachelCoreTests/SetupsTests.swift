import XCTest
@testable import KachelCore

final class SetupsTests: XCTestCase {
    let builtin = ScreenInfo(name: "Built-in Retina Display", builtin: true, main: true)
    let lg = ScreenInfo(name: "LG ULTRAWIDE", builtin: false, main: false)
    let dell = ScreenInfo(name: "DELL U2723QE", builtin: false, main: true)

    let yaml = """
    layouts: [tall, column, three-column, full]
    workspace-layouts: {"1": tall, "9": tall}
    workspace-screens: {"8": external}
    setups:
      - name: Home office
        displays: [LG ULTRAWIDE, DELL]
        workspace-layouts: {"9": three-column}
        workspace-screens: {"9": LG}
      - name: MacBook
        displays: [builtin]
        workspace-layouts: {"9": full}
    """

    func testParse() throws {
        let s = try Settings.parse(yaml)
        XCTAssertEqual(s.setups.map(\.name), ["Home office", "MacBook"])
        XCTAssertEqual(s.setups[0].displays, ["LG ULTRAWIDE", "DELL"])
        XCTAssertEqual(s.setups[0].workspaceLayouts, ["9": .threeColumn])
        XCTAssertEqual(s.setups[0].workspaceScreens, ["9": "LG"])
        XCTAssertEqual(try Settings.parse(Settings.defaultYAML).setups, [], "none by default")
    }

    func testMistakes() {
        for (bad, why) in [
            ("setups:\n  - displays: [builtin]", "needs a name"),
            ("setups:\n  - name: A", "needs its displays"),
            ("setups:\n  - name: A\n    displays: []", "needs its displays"),
            ("setups:\n  - name: A\n    displays: [builtin]\n  - name: a\n    displays: [DELL]", "used twice"),
            ("setups:\n  - name: A\n    displays: [builtin]\n    workspace-layouts: {\"9\": spiral}", "unknown layout"),
            ("setups:\n  - name: A\n    displays: [builtin]\n    workspace-layouts: {\"12\": full}", "no workspace"),
            ("layouts: [tall, full]\nsetups:\n  - name: A\n    displays: [builtin]\n    workspace-layouts: {\"8\": column}", "isn't in layouts"),
            ("setups:\n  - name: A\n    displays: [builtin]\n    layouts: {\"9\": full}", "unknown key"),
        ] {
            XCTAssertThrowsError(try Settings.parse(bad), why) { e in
                XCTAssertTrue("\(e)".contains(why), "\(e)")
            }
        }
    }

    /// Exactly these displays: not one more, not one less.
    func testExactMatch() throws {
        let s = try Settings.parse(yaml)
        XCTAssertEqual(Setup.active(s.setups, screens: [builtin])?.name, "MacBook")
        XCTAssertEqual(Setup.active(s.setups, screens: [lg, dell])?.name, "Home office", "lid closed")
        XCTAssertEqual(Setup.active(s.setups, screens: [dell, lg])?.name, "Home office", "in any order")
        XCTAssertNil(Setup.active(s.setups, screens: [builtin, lg, dell]), "lid open: a third display")
        XCTAssertNil(Setup.active(s.setups, screens: [lg]), "one missing")
        XCTAssertNil(Setup.active(s.setups, screens: [builtin, dell]))
    }

    /// Two setups for the same displays: the first in the list applies.
    func testFirstMatchWins() throws {
        let s = try Settings.parse(yaml + "\n  - name: Laptop too\n    displays: [laptop]\n")
        XCTAssertEqual(Setup.active(s.setups, screens: [builtin])?.name, "MacBook")
        let swapped = Array(s.setups.reversed())
        XCTAssertEqual(Setup.active(swapped, screens: [builtin])?.name, "Laptop too")
    }

    func testRemember() throws {
        let s = try Settings.parse(yaml.replacingOccurrences(of: "workspace-screens: {\"9\": LG}", with: "workspace-screens: {\"9\": LG}\n    remember: true"))
        XCTAssertTrue(s.setups[0].remember)
        XCTAssertFalse(s.setups[1].remember, "off unless asked for")
        let written = Settings.setSetups("setups: []\n", s.setups)
        XCTAssertTrue(written.contains("    remember: true"), written)
        XCTAssertEqual(try Settings.parse(written).setups, s.setups)
        XCTAssertThrowsError(try Settings.parse("setups:\n  - name: A\n    displays: [builtin]\n    remember: maybe"))

        var renamed = s.setups[0]; renamed.name = "Desk"; renamed.remember = false
        XCTAssertEqual(renamed.definition, s.setups[0].definition, "a name or remember isn't what it sets up")
        renamed.workspaceLayouts["9"] = .full
        XCTAssertNotEqual(renamed.definition, s.setups[0].definition)
    }

    func testTwoOfTheSameModel() {
        let a = ScreenInfo(name: "DELL U2723QE", builtin: false, main: true)
        let b = ScreenInfo(name: "DELL U2723QE", builtin: false, main: false)
        let twin = Setup(name: "Twins", displays: ["DELL U2723QE", "DELL U2723QE"])
        XCTAssertTrue(twin.matches([a, b]))
        XCTAssertFalse(twin.matches([a, lg]))
        XCTAssertFalse(Setup(name: "x", displays: ["Built-in"]).matches([lg]), "a name never matches the built-in one")
        XCTAssertFalse(Setup(name: "x", displays: ["Retina"]).matches([builtin]), "builtin is spelled builtin")
    }

    /// The setup's layouts and pins win for its workspaces; the others keep the top-level ones.
    func testApplyingASetup() throws {
        let s = try Settings.parse(yaml)
        let home = s.applying(s.setups[0])
        XCTAssertEqual(home.configuredLayout(forWorkspace: 8), .threeColumn)
        XCTAssertEqual(home.configuredLayout(forWorkspace: 0), .tall, "not in the setup: top level")
        XCTAssertEqual(home.configuredScreen(forWorkspace: 8), "LG")
        XCTAssertEqual(home.configuredScreen(forWorkspace: 7), "external")
        XCTAssertEqual(s.applying(s.setups[1]).configuredLayout(forWorkspace: 8), .full)
        XCTAssertEqual(s.applying(nil).configuredLayout(forWorkspace: 8), .tall, "no setup: top level")

        // A workspace named in one place and numbered in the other is the same one.
        let named = try Settings.parse("workspaces: [web, code, x3, x4, x5, x6, x7, x8, x9]\nlayouts: [tall, full]\nworkspace-layouts: {web: tall}\nsetups:\n  - name: A\n    displays: [builtin]\n    workspace-layouts: {\"1\": full}")
        XCTAssertEqual(named.applying(named.setups[0]).configuredLayout(forWorkspace: 0), .full)
    }

    func testWrittenBackAndReadAgain() throws {
        let setups = [
            Setup(name: "Home office", displays: ["LG ULTRAWIDE", "DELL U2723QE"],
                  workspaceLayouts: ["9": .threeColumn, "1": .full], workspaceScreens: ["9": "LG ULTRAWIDE"]),
            Setup(name: "MacBook", displays: ["builtin"]),
        ]
        let text = Settings.setSetups(Settings.defaultYAML, setups)
        XCTAssertTrue(text.contains("    workspace-layouts: {\"1\": full, \"9\": three-column}"), "in workspace order")
        let back = try Settings.parse(text)
        XCTAssertEqual(back.setups, setups)
        XCTAssertEqual(back.keys.count, try Settings.parse(Settings.defaultYAML).keys.count, "the rest stays")
        XCTAssertTrue(text.contains("# Setups: layouts and pins for one set of displays."), "the comment stays")
        // Again, and back to none.
        XCTAssertEqual(try Settings.parse(Settings.setSetups(text, [setups[1]])).setups, [setups[1]])
        let none = Settings.setSetups(text, [])
        XCTAssertEqual(try Settings.parse(none).setups, [])
        XCTAssertTrue(none.contains("setups: []"))
        // A config without the section gets one.
        XCTAssertEqual(try Settings.parse(Settings.setSetups("gap: 4\n", setups)).setups, setups)
    }

    func testDisplaysOfTheScreensConnectedNow() {
        XCTAssertEqual(Setup.displays(of: [builtin, lg]), ["builtin", "LG ULTRAWIDE"])
        XCTAssertTrue(Setup(name: "Now", displays: Setup.displays(of: [builtin, lg])).matches([lg, builtin]))
    }
}
