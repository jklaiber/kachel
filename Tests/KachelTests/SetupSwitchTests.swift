import XCTest
@testable import Kachel
@testable import KachelCore

/// Display setups: plugging in or out changes which one applies, and coming
/// into a setup sets its layouts again (issue #23).
final class SetupSwitchTests: WindowManagerTestCase {
    static let lg = Screen.fake(CGRect(x: 4072, y: 0, width: 3440, height: 1440), name: "LG ULTRAWIDE")

    let config = """
    layouts: [tall, column, three-column, full]
    setups:
      - name: MacBook
        displays: [builtin]
        workspace-layouts: {"9": full}
      - name: Home office
        displays: [DELL, LG]
        workspace-layouts: {"9": column}
        workspace-screens: {"9": LG, "8": DELL}

    """

    func layout(_ tag: String) -> String? {
        wm.ss.workspaces.first { $0.tag == tag }?.effectiveLayout.configName
    }

    /// The example from the issue, step by step.
    func testEachSwitchAppliesTheSetupAgain() throws {
        try start(displays: [Self.laptop], config: config)
        XCTAssertEqual(wm.activeSetup?.name, "MacBook")
        XCTAssertEqual(layout("9"), "full")

        connect([Self.dell, Self.lg])                       // docked, lid closed
        XCTAssertEqual(wm.activeSetup?.name, "Home office")
        XCTAssertEqual(layout("9"), "column")

        connect([Self.laptop])                              // unplugged
        XCTAssertEqual(wm.activeSetup?.name, "MacBook")
        XCTAssertEqual(layout("9"), "full")

        try run("workspace 9")
        try run("layout tall")                              // changed by hand…
        connect([Self.laptop])                              // (a display change that isn't a switch)
        XCTAssertEqual(layout("9"), "tall", "…stays while you're in the same setup")

        connect([Self.dell, Self.lg])                       // docked again
        XCTAssertEqual(layout("9"), "column", "the setup's layout again")
    }

    /// Only the desk names workspace 8's layout: unplugging gives it back.
    func testLeavingASetupUndoesItsLayouts() throws {
        try start(displays: [Self.laptop], config: config
            .replacingOccurrences(of: #"{"9": column}"#, with: #"{"9": column, "8": three-column}"#))
        XCTAssertEqual(layout("8"), "tall")
        connect([Self.dell, Self.lg])
        XCTAssertEqual(layout("8"), "three-column")
        connect([Self.laptop])
        XCTAssertEqual(layout("8"), "tall", "the MacBook says nothing about 8: the first layout again")
    }

    /// A dock often brings its displays one at a time, and only the last
    /// makes the setup fit: then each display shows its pinned workspace,
    /// as if they had all come at once.
    func testDockingOneDisplayAtATimeStillShowsThePins() throws {
        try start(displays: [Self.laptop], config: config)
        connect([Self.laptop, Self.lg])
        connect([Self.laptop, Self.lg, Self.dell])
        connect([Self.lg, Self.dell])                       // lid closed
        XCTAssertEqual(wm.activeSetup?.name, "Home office")
        let shows = Dictionary(uniqueKeysWithValues: zip(wm.screens.map(\.name), wm.ss.screenWorkspace.map { wm.ss.workspaces[$0].tag }))
        XCTAssertEqual(shows["LG ULTRAWIDE"], "9")
        XCTAssertEqual(shows["DELL U2720Q"], "8")
        XCTAssertEqual(layout("9"), "column")
    }

    /// Within a setup, a display keeps what you put on it.
    func testWithinASetupDisplaysKeepTheirWorkspace() throws {
        try start(displays: [Self.dell, Self.lg], config: config)
        try run("workspace 3")
        let before = wm.ss.screenWorkspace
        connect([Self.dell, Self.lg])                       // rearranged, same displays
        XCTAssertEqual(wm.ss.screenWorkspace, before)
    }

    func testPinsComeWithTheSetup() throws {
        try start(displays: [Self.laptop], config: config)
        connect([Self.dell, Self.lg])
        let tags = wm.ss.screenWorkspace.map { wm.ss.workspaces[$0].tag }
        XCTAssertTrue(tags.contains("8") || tags.contains("9"), "a new display shows its pinned workspace: \(tags)")
        XCTAssertEqual(wm.assignedScreen(of: 8).map { sys.displays[$0].name }, "LG ULTRAWIDE")
        XCTAssertEqual(wm.assignedScreen(of: 7).map { sys.displays[$0].name }, "DELL U2720Q")
        try run("workspace 9")
        XCTAssertEqual(wm.ss.screenWorkspace[wm.assignedScreen(of: 8)!], 8, "9 shows on the LG")

        connect([Self.laptop])
        XCTAssertNil(wm.assignedScreen(of: 8), "MacBook pins nothing")
    }

    func testNoSetupFitsUsesTheTopLevelSettings() throws {
        try start(displays: [Self.laptop], config: config + "workspace-layouts: {\"9\": tall}\n")
        XCTAssertEqual(layout("9"), "full", "the setup wins over the top level")
        connect([Self.laptop, Self.dell])                   // lid open and one display: no setup
        XCTAssertNil(wm.activeSetup)
        XCTAssertEqual(layout("9"), "tall")
    }

    /// Making a setup for the displays connected now (Settings → Setups) applies it at once.
    func testANewSetupForTheseDisplaysAppliesAtOnce() throws {
        try start(displays: [Self.laptop, Self.dell], config: config)
        XCTAssertNil(wm.activeSetup)
        Config.use(try Settings.parse("gap: 0\nmouse-follows-focus: off\nborder:\n  enabled: false\n" + """
        layouts: [tall, column, three-column, full]
        setups:
          - name: Desk
            displays: [builtin, DELL]
            workspace-layouts: {"3": three-column}

        """))
        wm.applySettings()
        XCTAssertEqual(wm.activeSetup?.name, "Desk")
        XCTAssertEqual(layout("3"), "three-column")
    }

    /// Lid closed, docked while asleep: nothing happens until a few seconds
    /// after waking, and the empty display list while asleep isn't taken for
    /// "no setup fits".
    func testDockedWhileAsleepAppliesAfterWaking() throws {
        try start(displays: [Self.laptop], config: config)
        var got: [String] = []
        _ = wm.currentEvents()
        wm.onEvent = { kind, line in if kind == "setup" { got.append(line) } }
        wm.willSleep()
        connect([])                                         // lid closed
        connect([Self.lg, Self.dell])                       // docked
        XCTAssertEqual(wm.activeSetup?.name, "MacBook", "nothing while asleep")
        XCTAssertEqual(layout("9"), "full")
        XCTAssertTrue(got.isEmpty)
        wm.didWake()
        clock.advance(by: 1)
        XCTAssertEqual(wm.activeSetup?.name, "MacBook", "a moment for the displays to come back")
        clock.advance(by: 3)
        XCTAssertEqual(wm.activeSetup?.name, "Home office")
        XCTAssertEqual(layout("9"), "column")
        XCTAssertEqual(wm.ss.screenWorkspace[wm.assignedScreen(of: 8)!], 8, "the LG shows 9")
        XCTAssertEqual(got.count, 1, "one switch, straight from MacBook: \(got)")

        wm.willSleep()                                      // undocked while asleep
        connect([])
        connect([Self.laptop])
        wm.didWake()
        clock.advance(by: 4)
        XCTAssertEqual(wm.activeSetup?.name, "MacBook")
        XCTAssertEqual(layout("9"), "full")
        XCTAssertEqual(got.count, 2)
    }

    /// Locked, displays still count: the setup applies at once, and is
    /// there when you unlock.
    func testDockedWhileLockedAppliesAtOnce() throws {
        try start(displays: [Self.laptop], config: config)
        wm.screenLocked()
        connect([Self.dell, Self.lg])
        XCTAssertEqual(wm.activeSetup?.name, "Home office")
        XCTAssertEqual(layout("9"), "column")
        wm.screenUnlocked()
        refresh()
        XCTAssertEqual(wm.activeSetup?.name, "Home office")
        XCTAssertEqual(layout("9"), "column")
        XCTAssertEqual(wm.ss.screenWorkspace[wm.assignedScreen(of: 8)!], 8)
    }

    // MARK: remember (#24)

    var remembering: String {
        config.replacingOccurrences(of: "workspace-screens: {\"9\": LG, \"8\": DELL}",
                                    with: "workspace-screens: {\"9\": LG, \"8\": DELL}\n    remember: true")
    }

    func shows() -> [String: String] {
        Dictionary(uniqueKeysWithValues: zip(wm.screens.map(\.name), wm.ss.screenWorkspace.map { wm.ss.workspaces[$0].tag }))
    }

    func dell() -> Int { wm.screens.firstIndex { $0.name.hasPrefix("DELL") }! }

    /// The issue's day: change things at the desk, unplug, plug in again.
    func testRememberBringsTheSetupBackAsYouLeftIt() throws {
        try start(displays: [Self.laptop], config: remembering)
        connect([Self.dell, Self.lg])
        XCTAssertEqual(layout("9"), "column", "the first time: its definition")
        XCTAssertEqual(shows(), ["LG ULTRAWIDE": "9", "DELL U2720Q": "8"])

        try run("workspace 9")
        try run("layout tall")                              // by hand
        wm.ss.focusScreen(dell())
        try run("workspace 3")                              // the Dell shows 3
        XCTAssertEqual(shows()["DELL U2720Q"], "3")

        connect([Self.laptop])                              // unplugged: MacBook, as defined
        XCTAssertEqual(layout("9"), "full")
        connect([Self.dell, Self.lg])                       // back at the desk
        XCTAssertEqual(layout("9"), "tall", "as you left it")
        XCTAssertEqual(shows(), ["LG ULTRAWIDE": "9", "DELL U2720Q": "3"])
    }

    /// Without remember, the setup's definition every time (as before).
    func testWithoutRememberTheDefinitionComesBack() throws {
        try start(displays: [Self.laptop], config: config)
        connect([Self.dell, Self.lg])
        try run("workspace 9")
        try run("layout tall")
        connect([Self.laptop])
        connect([Self.dell, Self.lg])
        XCTAssertEqual(layout("9"), "column")
    }

    /// Changing the setup (Settings, Take from Now, the config) counts more
    /// than how it was left.
    func testAChangedSetupForgetsHowItWasLeft() throws {
        try start(displays: [Self.laptop], config: remembering)
        connect([Self.dell, Self.lg])
        try run("workspace 9")
        try run("layout tall")
        connect([Self.laptop])
        Config.use(try Settings.parse("gap: 0\nmouse-follows-focus: off\nborder:\n  enabled: false\n"
            + remembering.replacingOccurrences(of: "{\"9\": column}", with: "{\"9\": three-column}")))
        wm.applySettings()
        connect([Self.dell, Self.lg])
        XCTAssertEqual(layout("9"), "three-column")
        XCTAssertNil(wm.setupMemory["Home office"])
    }

    /// How a setup was left is saved with the workspaces, and read back.
    func testRememberedSetupsSurviveARestart() throws {
        let store = MemoryStateStore()
        try start(displays: [Self.laptop], config: remembering, store: store)
        connect([Self.dell, Self.lg])
        try run("workspace 9")
        try run("layout tall")
        connect([Self.laptop])
        wm.saveSnapshot()
        let saved = try JSONDecoder().decode(WindowManager.SavedState.self, from: XCTUnwrap(store.data))
        XCTAssertEqual(saved.setups?["Home office"]?.layouts["9"], "tall")

        try start(displays: [Self.laptop], config: remembering, store: store)
        wm.adoptExistingWindows()                           // as at launch: reads the saved state
        XCTAssertEqual(wm.setupMemory["Home office"]?.layouts["9"], "tall")
        connect([Self.dell, Self.lg])
        XCTAssertEqual(layout("9"), "tall")
    }

    func testEventAndQuery() throws {
        try start(displays: [Self.laptop], config: config)
        var got: [String] = []
        _ = wm.currentEvents()
        wm.onEvent = { kind, line in if kind == "setup" { got.append(line) } }
        connect([Self.dell, Self.lg])
        XCTAssertEqual(got.count, 1)
        let e = try JSONSerialization.jsonObject(with: Data(got[0].utf8)) as! [String: Any]
        XCTAssertEqual(e["setup"] as? String, "Home office")
        XCTAssertEqual(e["previous"] as? String, "MacBook")
        XCTAssertEqual(e["displays"] as? [String], ["DELL U2720Q", "LG ULTRAWIDE"])

        let q = try JSONSerialization.jsonObject(with: Data(wm.ctl("query setup").output.utf8)) as! [String: Any]
        XCTAssertEqual(q["setup"] as? String, "Home office")
        XCTAssertEqual(q["setups"] as? [String], ["MacBook", "Home office"])
    }
}
