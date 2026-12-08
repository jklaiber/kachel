import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// `kachel <command> --window/--workspace`, several commands at once, and
/// what goes wrong, as the CLI reports it.
final class APICommandTests: WindowManagerTestCase {
    func json(_ s: String) -> Any { try! JSONSerialization.jsonObject(with: Data(s.utf8)) }

    func testShiftAWindowThatIsntFocused() throws {
        try start()
        let a = sys.open("com.apple.Safari", title: "A")
        let b = sys.open("com.apple.Terminal", title: "B")
        refresh()
        let focused = wm.ss.current.focused
        XCTAssertTrue(wm.ctl("shift 3 --window \(a.id)").ok)
        XCTAssertEqual(workspace(of: a), "3")
        XCTAssertEqual(workspace(of: b), "1")
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 0, "you stay where you are")
        XCTAssertTrue(isParked(a))
        if focused == b.id { XCTAssertEqual(wm.ss.current.focused, b.id) }
    }

    func testSwapMasterOnAnotherWorkspace() throws {
        try start()
        let a = sys.open("com.apple.Safari", title: "A")
        let b = sys.open("com.apple.Terminal", title: "B")
        refresh()
        XCTAssertTrue(wm.ctl("shift 2 --window \(a.id); shift 2 --window \(b.id)").ok)
        let ws2 = wm.ss.workspaces[1]
        let last = try XCTUnwrap(ws2.windows.last)
        XCTAssertTrue(wm.ctl("swap-master --window \(last)").ok)
        XCTAssertEqual(wm.ss.workspaces[1].windows.first, last)
        XCTAssertEqual(wm.ss.workspaces[1].focused, ws2.focused, "its focus didn't move")
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 0)
    }

    func testFloatAndClose() throws {
        try start()
        let a = sys.open("com.apple.Safari", title: "A")
        refresh()
        XCTAssertTrue(wm.ctl("toggle-float --window \(a.id)").ok)
        XCTAssertTrue(wm.ss.floating.contains(a.id))
        XCTAssertTrue(wm.ctl("close --window=\(a.id)").ok)
        XCTAssertNil(sys.all[a.id])
    }

    func testLayoutOfAnotherWorkspace() throws {
        try start()
        refresh()
        XCTAssertTrue(wm.ctl("layout bsp --workspace 3").ok)
        XCTAssertEqual(wm.ss.workspaces[2].layout, .bsp)
        XCTAssertEqual(wm.ss.workspaces[0].layout, .tall, "yours is as it was")
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 0)
        XCTAssertTrue(wm.ctl("inc-master --workspace 2").ok)
        XCTAssertEqual(wm.ss.workspaces[1].nMaster, 2)
    }

    func testErrorsSayWhy() throws {
        try start()
        refresh()
        var r = wm.ctlReply("close --window 99999")
        XCTAssertEqual(r.code, .noWindow)
        r = wm.ctlReply("layout bsp --workspace nope")
        XCTAssertEqual(r.code, .noWorkspace)
        r = wm.ctlReply("workspace 2 --window 5 --workspace 3")
        XCTAssertEqual(r.code, .badOption)
        r = wm.ctlReply("frobnicate")
        XCTAssertEqual(r.code, .badCommand)
        XCTAssertFalse(r.ok)
        let a = sys.open("com.apple.Safari", title: "A")
        refresh()
        r = wm.ctlReply("next-layout --window \(a.id)")
        XCTAssertEqual(r.code, .badOption)
        XCTAssertTrue(r.output.contains("doesn't take --window"), r.output)
        r = wm.ctlReply("query nothing")
        XCTAssertEqual(r.code, .badQuery)
        r = wm.ctlReply("query screens --app x")
        XCTAssertEqual(r.code, .badOption)
        wm.managing = false
        XCTAssertEqual(wm.ctlReply("query windows").code, .notManaging)
    }

    func testBatchStopsAtTheFirstMistake() throws {
        try start()
        refresh()
        let r = wm.ctlReply("workspace 2; frobnicate; workspace 3")
        XCTAssertFalse(r.ok)
        XCTAssertTrue(r.output.hasPrefix("frobnicate: "), r.output)
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 1, "the first ran, the last didn't")
    }

    func testVersion() throws {
        try start()
        let d = json(wm.ctl("version --json").output) as! [String: Any]
        XCTAssertEqual(d["api"] as? Int, API.version)
        XCTAssertNotNil(d["app"] as? String)
    }

    func testQueryFilters() throws {
        try start()
        let a = sys.open("com.apple.Safari", title: "A")
        let b = sys.open("com.apple.Terminal", title: "B")
        refresh()
        XCTAssertTrue(wm.ctl("shift 4 --window \(b.id)").ok)
        func ids(_ q: String) -> [Int] {
            ((json(wm.ctl(q).output) as? [[String: Any]]) ?? []).compactMap { $0["id"] as? Int }
        }
        XCTAssertEqual(Set(ids("query windows")), [Int(a.id), Int(b.id)])
        XCTAssertEqual(ids("query windows --app COM.APPLE.SAFARI"), [Int(a.id)])
        XCTAssertEqual(ids("query windows --workspace 4"), [Int(b.id)])
        XCTAssertEqual(ids("query windows --floating"), [])
        let visible = json(wm.ctl("query workspaces --visible").output) as! [[String: Any]]
        XCTAssertEqual(visible.map { $0["name"] as? String }, ["1"])
    }
}

/// The events added for API 1, and hooks that run on them.
final class APIEventTests: WindowManagerTestCase {
    var got: [[String: Any]] = []

    func listen() {
        _ = wm.currentEvents()
        got = []
        wm.onEvent = { [unowned self] _, line in
            self.got.append(try! JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any])
        }
    }

    func event(_ kind: String) -> [String: Any]? { got.first { $0["event"] as? String == kind } }

    func testEveryEventHasTheVersion() throws {
        try start()
        refresh()
        listen()
        try run("workspace 2")
        XCTAssertFalse(got.isEmpty)
        XCTAssertTrue(got.allSatisfy { $0["version"] as? Int == API.version })
        XCTAssertTrue(wm.currentEvents().allSatisfy { $0.line.contains("\"version\":1") })
    }

    func testOpenedAndClosed() throws {
        try start()
        refresh()
        listen()
        let a = sys.open("com.apple.Safari", title: "Start")
        refresh()
        let opened = try XCTUnwrap(event("window-opened")?["window"] as? [String: Any])
        XCTAssertEqual(opened["id"] as? Int, Int(a.id))
        XCTAssertEqual(opened["bundle-id"] as? String, "com.apple.Safari")
        XCTAssertEqual(opened["workspace"] as? String, "1")
        XCTAssertEqual(opened["title"] as? String, "Start")
        XCTAssertEqual(opened["floating"] as? Bool, false)
        let kinds = got.compactMap { $0["event"] as? String }
        XCTAssertLessThan(kinds.firstIndex(of: "window-opened")!, kinds.firstIndex(of: "focus")!)

        got = []
        a.close()
        refresh()
        let closed = try XCTUnwrap(event("window-closed")?["window"] as? [String: Any])
        XCTAssertEqual(closed["id"] as? Int, Int(a.id))
        XCTAssertEqual(closed["workspace"] as? String, "1")
    }

    func testMovingIsntOpening() throws {
        try start()
        let a = sys.open("com.apple.Safari", title: "Start")
        refresh()
        listen()
        try run("shift 2")
        XCTAssertNil(event("window-opened"))
        XCTAssertNil(event("window-closed"))
        _ = a
    }

    func testFloatingFullscreenTiling() throws {
        try start()
        let a = sys.open("com.apple.Safari", title: "Start")
        refresh()
        listen()
        try run("toggle-float")
        XCTAssertEqual(event("floating")?["window"] as? Int, Int(a.id))
        XCTAssertEqual(event("floating")?["floating"] as? Bool, true)
        got = []
        try run("toggle-fullscreen")
        XCTAssertEqual(event("fullscreen")?["workspace"] as? String, "1")
        XCTAssertEqual(event("fullscreen")?["fullscreen"] as? Bool, true)
        got = []
        try run("toggle-tiling")
        XCTAssertEqual(event("tiling")?["paused"] as? Bool, true)
    }

    func testScreens() throws {
        try start(displays: [Self.laptop])
        refresh()
        listen()
        connect([Self.laptop, Self.dell])
        let screens = try XCTUnwrap(event("screens")?["screens"] as? [[String: Any]])
        XCTAssertEqual(screens.map { $0["name"] as? String }, ["Built-in Retina Display", "DELL U2720Q"])
        XCTAssertEqual(screens.first?["index"] as? Int, 1)
    }

    func testHooksRunWithTheEvent() throws {
        try start(config: "hooks:\n  workspace: ~/bin/ws.sh\n  window-opened: [a.sh, b.sh]\n")
        refresh()
        _ = wm.currentEvents()
        sys.ran = []
        try run("workspace 3")
        let line = try XCTUnwrap(sys.ran.first { $0.hasSuffix("; ~/bin/ws.sh") })
        XCTAssertTrue(line.contains("KACHEL_EVENT='workspace'"), line)
        XCTAssertTrue(line.contains("KACHEL_WORKSPACE='3'"), line)
        XCTAssertTrue(line.contains("KACHEL_PREVIOUS='1'"), line)
        sys.ran = []
        sys.open("com.apple.Safari", title: "Start")
        refresh()
        XCTAssertEqual(sys.ran.filter { $0.hasSuffix("; a.sh") || $0.hasSuffix("; b.sh") }.count, 2)
    }

    func testHooksWithoutASubscriber() throws {
        try start(config: "hooks:\n  layout: lay.sh\n")
        refresh()
        XCTAssertNil(wm.onEvent)
        wm.updateBar()
        sys.ran = []
        try run("next-layout")
        XCTAssertEqual(sys.ran.filter { $0.hasSuffix("; lay.sh") }.count, 1)
    }

    /// A config that's refused says why; the hooks of the one before still run.
    func testConfigHookOnARefusedFile() throws {
        try start(config: "hooks:\n  config: c.sh\n")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kachel-api-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir); Config.url = Config.defaultURL; Config.use(.defaults) }
        Config.url = dir.appendingPathComponent("config.yaml")
        try "gap: [oops\n".write(to: Config.url, atomically: true, encoding: .utf8)
        sys.ran = []
        wm.reload()
        let line = try XCTUnwrap(sys.ran.first { $0.hasSuffix("; c.sh") })
        XCTAssertTrue(line.contains("KACHEL_RELOADED='true'"), line)
        XCTAssertFalse(line.contains("KACHEL_ERROR=''"), "the error is in it: \(line)")
    }

    func testConfigEvent() throws {
        try start()
        refresh()
        listen()
        wm.announce("config", ["reloaded": true, "error": NSNull()])
        XCTAssertEqual(event("config")?["reloaded"] as? Bool, true)
    }
}

/// Every command `--window` and `--workspace` take, one by one.
final class APITargetCoverageTests: WindowManagerTestCase {
    /// Three windows on workspace 2, you on workspace 1.
    func threeOnTwo() throws -> [WindowID] {
        try start(screens: [Self.screen1, Self.screen2])
        let ws = (1...3).map { sys.open("com.apple.Terminal", title: "\($0)") }
        refresh()
        for w in ws { XCTAssertTrue(wm.ctl("shift 3 --window \(w.id)").ok) }
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 0)
        return wm.ss.workspaces[2].windows
    }

    func testSwapUpAndDown() throws {
        let w = try threeOnTwo()
        XCTAssertTrue(wm.ctl("swap-down --window \(w[0])").ok)
        XCTAssertEqual(wm.ss.workspaces[2].windows, [w[1], w[0], w[2]])
        XCTAssertTrue(wm.ctl("swap-up --window \(w[0])").ok)
        XCTAssertEqual(wm.ss.workspaces[2].windows, w)
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 0)
    }

    func testTallerAndShorter() throws {
        let w = try threeOnTwo()
        XCTAssertTrue(wm.ctl("taller --window \(w[1])").ok)
        XCTAssertGreaterThan(wm.ss.workspaces[2].weights[w[1]] ?? 1, 1)
        XCTAssertNil(wm.ss.workspaces[2].weights[w[2]], "only that one")
        XCTAssertTrue(wm.ctl("shorter --window \(w[2])").ok)
        XCTAssertLessThan(wm.ss.workspaces[2].weights[w[2]] ?? 1, 1)
    }

    func testToAnotherDisplay() throws {
        let w = try threeOnTwo()
        let other = wm.ss.screenWorkspace[1]
        XCTAssertTrue(wm.ctl("shift-to-screen 2 --window \(w[0])").ok)
        XCTAssertEqual(wm.ss.workspaceIndex(of: w[0]), other)
        XCTAssertTrue(wm.ctl("shift-to-next-screen --window \(w[1])").ok)
        XCTAssertEqual(wm.ss.workspaceIndex(of: w[1]), other)
        XCTAssertTrue(wm.ctl("shift-to-prev-screen --window \(w[2])").ok)
        XCTAssertEqual(wm.ss.workspaceIndex(of: w[2]), other, "with two displays, previous is the other one too")
        XCTAssertEqual(wm.ctlReply("shift-to-screen 5 --window \(w[0])").code, .badCommand)
    }

    func testWorkspaceSizes() throws {
        _ = try threeOnTwo()
        let ratio = wm.ss.workspaces[2].ratio
        XCTAssertTrue(wm.ctl("expand --workspace 3").ok)
        XCTAssertGreaterThan(wm.ss.workspaces[2].ratio, ratio)
        XCTAssertTrue(wm.ctl("shrink --workspace 3; shrink --workspace 3").ok)
        XCTAssertLessThan(wm.ss.workspaces[2].ratio, ratio)
        XCTAssertTrue(wm.ctl("reset-sizes --workspace 3").ok)
        XCTAssertEqual(wm.ss.workspaces[2].ratio, Config.current.ratio)
        XCTAssertEqual(wm.ss.workspaces[0].ratio, ratio, "yours untouched")
    }

    func testWorkspaceLayoutsAndMaster() throws {
        _ = try threeOnTwo()
        let first = wm.ss.workspaces[2].layout
        XCTAssertTrue(wm.ctl("next-layout --workspace 3").ok)
        XCTAssertNotEqual(wm.ss.workspaces[2].layout, first)
        XCTAssertTrue(wm.ctl("prev-layout --workspace 3").ok)
        XCTAssertEqual(wm.ss.workspaces[2].layout, first)
        XCTAssertTrue(wm.ctl("inc-master --workspace 3; inc-master --workspace 3; dec-master --workspace 3").ok)
        XCTAssertEqual(wm.ss.workspaces[2].nMaster, 2)
        XCTAssertTrue(wm.ctl("toggle-fullscreen --workspace 3").ok)
        XCTAssertTrue(wm.ss.workspaces[2].fullscreen)
        XCTAssertFalse(wm.ss.workspaces[0].fullscreen)
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 0)
    }

    func testSwitchingNeedsNoTarget() throws {
        _ = try threeOnTwo()
        XCTAssertTrue(wm.ctl("workspace 3 --workspace 3").ok, "the same workspace: just switches")
        XCTAssertEqual(wm.ss.currentWorkspaceIndex, 2)
        let r = wm.ctlReply("workspace 4 --workspace 3")
        XCTAssertEqual(r.code, .badOption)
        XCTAssertTrue(r.output.contains("doesn't take --workspace"), r.output)
    }

    func testFocusGoesThere() throws {
        let w = try threeOnTwo()
        XCTAssertTrue(wm.ctl("focus --window \(w[1])").ok)
        XCTAssertEqual(wm.ss.current.focused, w[1])
        XCTAssertEqual(wm.ss.workspaces[wm.ss.currentWorkspaceIndex].tag, "3")
    }

    func testAWindowKachelDoesntManage() throws {
        try start()
        refresh()
        wm.managing = false
        XCTAssertEqual(wm.ctlReply("close --window 1").code, .notManaging)
    }
}

/// The `config` event when you save the file, as the once-a-second check sees it.
final class ConfigEventOnSaveTests: WindowManagerTestCase {
    private var dir: URL!

    override func tearDown() {
        if let dir { try? FileManager.default.removeItem(at: dir) }
        Config.url = Config.defaultURL
        Config.use(.defaults)
        super.tearDown()
    }

    /// Writes the file with a modification time of its own, so the check sees a change.
    func save(_ text: String, at seconds: TimeInterval) throws {
        try text.write(to: Config.url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: seconds)], ofItemAtPath: Config.url.path)
    }

    func testSavedFileHooksAndSubscribers() throws {
        let base = "gap: 0\nmouse-follows-focus: off\nborder:\n  enabled: false\nhooks:\n  config: c.sh\n"
        try start(config: "hooks:\n  config: c.sh\n")
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("kachel-save-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Config.url = dir.appendingPathComponent("config.yaml")
        try save(base, at: 1_000)
        wm.checkConfigFile()
        refresh()
        _ = wm.currentEvents()
        var got: [[String: Any]] = []
        wm.onEvent = { kind, line in
            if kind == "config" { got.append(try! JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]) }
        }
        sys.ran = []

        wm.checkConfigFile()
        XCTAssertTrue(got.isEmpty, "nothing changed")

        try save(base.replacingOccurrences(of: "gap: 0", with: "gap: 8"), at: 2_000)
        wm.checkConfigFile()
        XCTAssertEqual(got.count, 1)
        XCTAssertEqual(got.last?["reloaded"] as? Bool, true)
        XCTAssertTrue(got.last?["error"] is NSNull)
        XCTAssertEqual(Config.current.gap, 8)
        XCTAssertEqual(sys.ran.filter { $0.hasSuffix("; c.sh") }.count, 1)

        try save("gap: [oops\n", at: 3_000)
        wm.checkConfigFile()
        XCTAssertEqual(got.count, 2)
        XCTAssertNotNil(got.last?["error"] as? String, "says why it was refused")
        XCTAssertEqual(Config.current.gap, 8, "the settings before stay")
        XCTAssertEqual(sys.ran.filter { $0.hasSuffix("; c.sh") }.count, 2, "the hooks before still run")
    }
}
