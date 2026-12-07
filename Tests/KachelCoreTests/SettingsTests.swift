import XCTest
import CoreGraphics
@testable import KachelCore

final class SettingsTests: XCTestCase {
    func testDefaultsParse() throws {
        let s = try Settings.parse(Settings.defaultYAML)
        XCTAssertEqual(s.mod, [.alt])
        XCTAssertEqual(s.workspaces.count, 9)
        XCTAssertEqual(s.keys.count, 53)
        XCTAssertEqual(s.layouts, [.tall, .mirrorTall, .threeColumn, .column, .full])
        XCTAssertEqual(s.gap, 5)
        XCTAssertEqual(s.ratioStep, 0.05)
        XCTAssertFalse(s.menubarIcon)
        XCTAssertEqual(s.keys[KeyChord(modifiers: [.alt], key: "1")], .greedyView(0))
        XCTAssertEqual(s.keys[KeyChord(modifiers: [.alt, .shift], key: "9")], .shift(8))
        XCTAssertTrue(s.bar.enabled)
    }

    func testMenubarIconStyles() throws {
        XCTAssertEqual(try Settings.parse("menubar-icon: true\n").menubarIconStyle, .kachel)
        let ws = try Settings.parse("menubar-icon: workspace\n")
        XCTAssertTrue(ws.menubarIcon)
        XCTAssertEqual(ws.menubarIconStyle, .workspace)
        XCTAssertFalse(try Settings.parse("menubar-icon: false\n").menubarIcon)
        XCTAssertThrowsError(try Settings.parse("menubar-icon: stove\n"))
    }

    func testPartialFileKeepsDefaultKeysWithNewMod() throws {
        let s = try Settings.parse("mod: cmd+alt\ngap: 10\n")
        XCTAssertEqual(s.gap, 10)
        XCTAssertEqual(s.keys.count, 53)
        XCTAssertEqual(s.keys[KeyChord(modifiers: [.cmd, .alt], key: "j")], .focusDown)
    }

    func testCustomKeysReplaceDefaults() throws {
        let s = try Settings.parse("""
        workspaces: [web, code, chat]
        keys:
          mod-1: workspace 1
          cmd-shift-t: spawn open -na Ghostty
          ctrl+alt+f5: view 3
          mod-x: ~
        """)
        XCTAssertEqual(s.workspaces, ["web", "code", "chat"])
        XCTAssertEqual(s.keys.count, 3)
        XCTAssertEqual(s.keys[KeyChord(modifiers: [.cmd, .shift], key: "t")], .spawn("open -na Ghostty"))
        XCTAssertEqual(s.keys[KeyChord(modifiers: [.ctrl, .alt], key: "f5")], .view(2))
    }

    func testEmptyFileIsDefaults() throws {
        XCTAssertEqual(try Settings.parse("").keys.count, 53)
    }

    func testErrors() {
        XCTAssertThrowsError(try Settings.parse("gap: banana"), "a wrong value still is an error")
        XCTAssertThrowsError(try Settings.parse("keys:\n  mod-1: workspace 10"))
        XCTAssertThrowsError(try Settings.parse("keys:\n  hyper-1: quit"))
        XCTAssertThrowsError(try Settings.parse("keys:\n  mod-1: fly"))
        XCTAssertThrowsError(try Settings.parse("bar:\n  enabled: maybe"))
    }

    func testSetTagsShrinkMovesWindows() {
        var ss = StackSet(tags: (1...9).map(String.init), screenCount: 2)
        ss.greedyView(8)                 // screen 0 shows 9
        ss.insert(42)
        ss.setTags(["a", "b", "c"])
        XCTAssertEqual(ss.workspaces.map(\.tag), ["a", "b", "c"])
        XCTAssertEqual(ss.workspaceIndex(of: 42), 2)
        XCTAssertEqual(ss.screenWorkspace.count, 2)
        XCTAssertEqual(Set(ss.screenWorkspace).count, 2)
        XCTAssertTrue(ss.screenWorkspace.allSatisfy { $0 < 3 })
    }

    func testSetTagsGrow() {
        var ss = StackSet(tags: ["1", "2"], screenCount: 1)
        ss.setTags(["1", "2", "3"])
        XCTAssertEqual(ss.workspaces.count, 3)
    }
}

final class BarConfigTests: XCTestCase {
    func testDefaultBar() throws {
        let b = try Settings.parse(Settings.defaultYAML).bar
        XCTAssertNil(b.height)
        XCTAssertEqual(b.left, [.workspaces, .layout, .title])
        XCTAssertEqual(b.right, [.badges, .network, .cpu, .memory, .keyboard, .battery, .date, .clock])
    }

    func testHeightAndClockBlock() throws {
        let b = try Settings.parse("bar:\n  height: 24\n  clock:\n    format: \"HH:mm\"\n").bar
        XCTAssertEqual(b.height, 24)
        XCTAssertEqual(b.clockFormat, "HH:mm")
    }

    func testBackgroundAndAppearance() throws {
        let d = try Settings.parse(Settings.defaultYAML).bar
        XCTAssertEqual(d.background, .transparent)
        XCTAssertEqual(d.appearance, .auto)
        let b = try Settings.parse("bar:\n  background: blur\n  appearance: dark\n").bar
        XCTAssertEqual(b.background, .blur)
        XCTAssertEqual(b.appearance, .dark)
        XCTAssertThrowsError(try Settings.parse("bar:\n  background: glass"))
    }

    func testBadWidget() {
        XCTAssertThrowsError(try Settings.parse("bar:\n  right: [cpu, gpu]"))
    }

    func testSetBarListKeepsCommentsAndOtherLines() throws {
        let text = Settings.setBarList(Settings.defaultYAML, key: "right", [.cpu, .clock])
        let s = try Settings.parse(text)
        XCTAssertEqual(s.bar.right, [.cpu, .clock])
        XCTAssertEqual(s.bar.left, [.workspaces, .layout, .title])
        XCTAssertEqual(s.keys.count, 53)
        XCTAssertTrue(text.contains("# Which widgets, in order"))
    }

    func testSetBarListBlockStyleAndMissing() throws {
        let block = "gap: 4\nbar:\n  right:\n    - cpu\n    - memory\n  font-size: 14\nkeys:\n  mod-1: workspace 1\n"
        let t1 = Settings.setBarList(block, key: "right", [.clock])
        XCTAssertEqual(try Settings.parse(t1).bar.right, [.clock])
        XCTAssertEqual(try Settings.parse(t1).bar.fontSize, 14)
        let t2 = Settings.setBarList("gap: 4\n", key: "left", [])
        XCTAssertEqual(try Settings.parse(t2).bar.left, [])
    }
}


final class AmethystKeysTests: XCTestCase {
    /// Your Amethyst config: mod1 = option, mod2 = option+shift.
    func testAmethystBindingsCarriedOver() throws {
        let k = try Settings.parse(Settings.defaultYAML).keys
        let m1: Set<Modifier> = [.alt], m2: Set<Modifier> = [.alt, .shift]
        XCTAssertEqual(k[KeyChord(modifiers: m2, key: "space")], .nextLayout)       // cycle-layout
        XCTAssertEqual(k[KeyChord(modifiers: m1, key: "h")], .shrink)               // shrink-main
        XCTAssertEqual(k[KeyChord(modifiers: m1, key: "l")], .expand)               // expand-main
        XCTAssertEqual(k[KeyChord(modifiers: m1, key: "k")], .focusUp)              // focus-ccw
        XCTAssertEqual(k[KeyChord(modifiers: m1, key: "j")], .focusDown)            // focus-cw
        XCTAssertEqual(k[KeyChord(modifiers: m1, key: "comma")], .focusNextScreen)  // focus-screen-cw
        XCTAssertEqual(k[KeyChord(modifiers: m1, key: "period")], .focusPrevScreen)
        XCTAssertEqual(k[KeyChord(modifiers: m2, key: "k")], .swapUp)               // swap-ccw
        XCTAssertEqual(k[KeyChord(modifiers: m2, key: "j")], .swapDown)             // swap-cw
        XCTAssertEqual(k[KeyChord(modifiers: m2, key: "3")], .shift(2))             // throw-space-3
        XCTAssertEqual(k[KeyChord(modifiers: m2, key: "left")], .shiftPrev)         // throw-space-left
        XCTAssertEqual(k[KeyChord(modifiers: m2, key: "right")], .shiftNext)        // throw-space-right
        XCTAssertEqual(k[KeyChord(modifiers: m1, key: "z")], .refresh)              // reevaluate-windows
        XCTAssertEqual(k[KeyChord(modifiers: m1, key: "p")], .windowSearch)
    }

    /// skhd binds lalt - q / return / f / b; those must stay free.
    func testSkhdKeysStayFree() throws {
        let k = try Settings.parse(Settings.defaultYAML).keys
        for key in ["q", "return", "f", "b"] {
            XCTAssertNil(k[KeyChord(modifiers: [.alt], key: key)], "alt-\(key) is skhd's")
        }
    }

    func testLayoutsSetting() throws {
        XCTAssertEqual(try Settings.parse("layouts: [full, fullscreen, mirror]").layouts, [.full, .full, .mirrorTall])
        XCTAssertThrowsError(try Settings.parse("layouts: [spiral]"))
    }
}

final class LayoutAndSnapshotTests: XCTestCase {
    func testColumnLayout() {
        let r = CGRect(x: 0, y: 0, width: 900, height: 600)
        let rects = Layout.tile(.column, count: 3, in: r, nMaster: 1, ratio: 0.5, gap: 0)
        XCTAssertEqual(rects.map(\.width), [300, 300, 300])
        XCTAssertEqual(rects.map(\.minX), [0, 300, 600])
    }

    func testNextLayoutFollowsOrder() {
        var ss = StackSet(tags: ["1"], screenCount: 1)
        let order: [LayoutKind] = [.tall, .full]
        ss.nextLayout(in: order); XCTAssertEqual(ss.current.layout, .full)
        ss.nextLayout(in: order); XCTAssertEqual(ss.current.layout, .tall)
    }

    func testNeighbourWraps() {
        var ss = StackSet(tags: (1...9).map(String.init), screenCount: 2)
        XCTAssertEqual(ss.neighbour(-1), 8)
        XCTAssertEqual(ss.neighbourScreen(+1), 1)
        ss.focusScreen(1)
        XCTAssertEqual(ss.neighbourScreen(+1), 0)
    }

    func testSnapshotRoundTripThroughJSON() throws {
        var ss = StackSet(tags: (1...9).map(String.init), screenCount: 2)
        ss.insert(10); ss.insert(11)
        ss.insert(20, into: 4); ss.floating.insert(20)
        ss.greedyView(6)                         // screen 0 shows 7
        ss.nextLayout()
        let data = try JSONEncoder().encode(ss.snapshot)
        let snap = try JSONDecoder().decode(StackSet.Snapshot.self, from: data)

        var fresh = StackSet(tags: (1...9).map(String.init), screenCount: 2)
        fresh.restore(snap, existing: [10, 20, 99])       // 11 closed meanwhile, 99 is new
        XCTAssertEqual(fresh.workspaceIndex(of: 10), 0)
        XCTAssertNil(fresh.workspaceIndex(of: 11))
        XCTAssertEqual(fresh.workspaceIndex(of: 20), 4)
        XCTAssertTrue(fresh.floating.contains(20))
        XCTAssertNil(fresh.workspaceIndex(of: 99))        // caller inserts unknown windows
        XCTAssertEqual(fresh.screenWorkspace, [6, 1])
        XCTAssertEqual(fresh.workspaces[6].layout, .mirrorTall)
    }
}


final class GestureSettingsTests: XCTestCase {
    func testDefaults() throws {
        let g = try Settings.parse(Settings.defaultYAML).gestures
        XCTAssertEqual(g, GestureSettings())
        XCTAssertEqual(g.left, .workspaceNext)
        XCTAssertNil(g.up)
        XCTAssertEqual(try Settings.parse("").gestures, GestureSettings())
    }

    func testCustom() throws {
        let g = try Settings.parse("gestures:\n  fingers: 4\n  skip-empty: false\n  swipe-up: window-search\n  swipe-left: ~\n").gestures
        XCTAssertEqual(g.fingers, 4)
        XCTAssertFalse(g.skipEmpty)
        XCTAssertEqual(g.up, .windowSearch)
        XCTAssertNil(g.left)
        XCTAssertEqual(g.right, .workspacePrev)
        XCTAssertEqual(g.direction, .auto)
        XCTAssertEqual(try Settings.parse("gestures:\n  direction: reversed").gestures.direction, .reversed)
        XCTAssertThrowsError(try Settings.parse("gestures:\n  direction: up"))
    }

    func testBad() throws {
        XCTAssertThrowsError(try Settings.parse("gestures:\n  fingers: 5"))
        XCTAssertThrowsError(try Settings.parse("gestures:\n  swipe-left: fly"))
        XCTAssertEqual(try Settings.parse("gestures:\n  pinch: quit").warnings.count, 1)
    }
}


final class FloatingAndLoginSettingsTests: XCTestCase {
    func testDefaults() throws {
        let s = try Settings.parse(Settings.defaultYAML)
        XCTAssertTrue(s.floatDialogs)
        XCTAssertEqual(s.floatSmallWindows, 0)
        XCTAssertFalse(s.startAtLogin)
    }

    func testValues() throws {
        XCTAssertEqual(try Settings.parse("float-small-windows: true").floatSmallWindows, 500)
        XCTAssertEqual(try Settings.parse("float-small-windows: 300").floatSmallWindows, 300)
        XCTAssertFalse(try Settings.parse("float-dialogs: false").floatDialogs)
        XCTAssertTrue(try Settings.parse("start-at-login: true").startAtLogin)
        XCTAssertThrowsError(try Settings.parse("start-at-login: soon"))
    }
}

final class WorkspaceLayoutsTests: XCTestCase {
    func testParse() throws {
        let s = try Settings.parse("layouts: [tall, full, three-column]\nworkspace-layouts: {\"1\": full, \"9\": three-column}\n")
        XCTAssertEqual(s.configuredLayout(forWorkspace: 0), .full)
        XCTAssertEqual(s.configuredLayout(forWorkspace: 8), .threeColumn)
        XCTAssertNil(s.configuredLayout(forWorkspace: 1))
        XCTAssertTrue(try Settings.parse(Settings.defaultYAML).workspaceLayouts.isEmpty)
    }

    func testByName() throws {
        let s = try Settings.parse("workspaces: [web, code, mail]\nkeys: {}\nworkspace-layouts: {mail: full}\n")
        XCTAssertEqual(s.configuredLayout(forWorkspace: 2), .full)
    }

    func testErrors() {
        XCTAssertThrowsError(try Settings.parse("workspace-layouts: {\"12\": full}\n"))          // no such workspace
        XCTAssertThrowsError(try Settings.parse("workspace-layouts: {\"1\": spiral}\n"))         // no such layout
        XCTAssertThrowsError(try Settings.parse("layouts: [tall, full]\nworkspace-layouts: {\"1\": bsp}\n")) // not in layouts
    }
}

/// A typo or a setting from a newer Kachel must not throw away the whole file.
final class UnknownSettingsTests: XCTestCase {
    func testTypoIsIgnoredAndTheRestApplies() throws {
        let s = try Settings.parse("gapp: 3\nratio: 0.6\n")
        XCTAssertEqual(s.warnings, ["unknown setting 'gapp' ignored (did you mean 'gap'?)"])
        XCTAssertEqual(s.ratio, 0.6)
    }

    func testSettingFromANewerVersion() throws {
        let s = try Settings.parse("window-snapping: true\nborder:\n  glow: 3\n  width: 5\n")
        XCTAssertEqual(s.warnings, ["unknown setting 'window-snapping' ignored",
                                    "unknown setting 'border.glow' ignored"])
        XCTAssertEqual(s.border.width, 5)
    }

    func testScratchpadTypo() throws {
        let s = try Settings.parse("keys: {}\nscratchpads:\n  - name: t\n    app: Terminal\n    titel: x\n")
        XCTAssertEqual(s.warnings, ["unknown setting 'scratchpads[1].titel' ignored (did you mean 'title'?)"])
        XCTAssertEqual(s.scratchpads.first?.name, "t")
    }

    func testDefaultsHaveNoWarnings() throws {
        XCTAssertEqual(try Settings.parse(Settings.defaultYAML).warnings, [])
    }

    func testEditDistance() {
        XCTAssertEqual(Settings.editDistance("gapp", "gap"), 1)
        XCTAssertEqual(Settings.editDistance("", "gap"), 3)
        XCTAssertEqual(Settings.editDistance("gap", ""), 3)
        XCTAssertEqual(Settings.editDistance("kitten", "sitting"), 3)
        XCTAssertEqual(Settings.editDistance("titel", "title"), 1, "swapped neighbours: one typo")
    }
}

/// Issue #11: send-key, like skhd --key.
final class SendKeyTests: XCTestCase {
    func testParse() throws {
        let c = try Settings.parseCommand("send-key cmd-w", workspaceCount: 9, context: "t")
        XCTAssertEqual(c, .sendKey(KeyChord(modifiers: [.cmd], key: "w")))
        XCTAssertEqual(try Settings.parseCommand("send-key cmd+shift+t", workspaceCount: 9, context: "t"),
                       .sendKey(KeyChord(modifiers: [.cmd, .shift], key: "t")))
        XCTAssertEqual(c.configText, "send-key cmd-w")
        XCTAssertEqual(ShortcutList.describe(c).label, "Send ⌘W")
    }

    func testErrors() {
        XCTAssertThrowsError(try Settings.parseCommand("send-key", workspaceCount: 9, context: "t"))
        XCTAssertThrowsError(try Settings.parseCommand("send-key mod-w", workspaceCount: 9, context: "t"), "mod isn't a real key")
        XCTAssertThrowsError(try Settings.parseCommand("send-key hyper-w", workspaceCount: 9, context: "t"))
    }

    /// In a config: left-alt + q sends ⌘W.
    func testInConfig() throws {
        let s = try Settings.parse("mod: left-alt\nkeys:\n  mod-q: send-key cmd-w\n")
        XCTAssertEqual(s.keys[KeyChord(modifiers: [.alt], key: "q")], .sendKey(KeyChord(modifiers: [.cmd], key: "w")))
    }

    /// Sending one of Kachel's own shortcuts would trigger it (and could loop).
    func testSendingOwnShortcutIsRejected() {
        XCTAssertThrowsError(try Settings.parse("keys:\n  mod-q: send-key alt-1\n  mod-1: workspace 1\n")) { e in
            XCTAssertTrue("\(e)".contains("itself a Kachel shortcut"), "\(e)")
        }
    }
}

/// Issue #14: badges and your own bar widgets.
final class BarWidgetsConfigTests: XCTestCase {
    func testBadgesApps() throws {
        let s = try Settings.parse("bar:\n  badges:\n    apps: [com.tinyspeck.slackmacgap, Microsoft Outlook]\n")
        XCTAssertEqual(s.bar.badgeApps, ["com.tinyspeck.slackmacgap", "Microsoft Outlook"])
        XCTAssertTrue(try Settings.parse(Settings.defaultYAML).bar.badgeApps.isEmpty)
    }

    func testCustomWidget() throws {
        let s = try Settings.parse("""
        bar:
          right: [vpn, clock]
          widgets:
            vpn: {run: "scutil --nc status Work | head -1", interval: 1, icon: lock.fill, click: "open -a 'Cisco Secure Client'"}
        """)
        XCTAssertEqual(s.bar.right.map(\.rawValue), ["vpn", "clock"])
        let w = try XCTUnwrap(s.bar.custom["vpn"])
        XCTAssertEqual(w.interval, 2, "at least 2 s")
        XCTAssertEqual(w.icon, "lock.fill")
        XCTAssertEqual(w.click, "open -a 'Cisco Secure Client'")
        XCTAssertFalse(BarWidget(rawValue: "vpn")!.isBuiltIn)
    }

    func testErrors() {
        // A name in left/right that's neither built in nor defined.
        XCTAssertThrowsError(try Settings.parse("bar:\n  right: [vpn]\n")) { e in
            XCTAssertTrue("\(e)".contains("define it under bar.widgets"), "\(e)")
        }
        XCTAssertThrowsError(try Settings.parse("bar:\n  widgets:\n    vpn: {interval: 5}\n"), "run is needed")
        XCTAssertThrowsError(try Settings.parse("bar:\n  widgets:\n    clock: {run: date}\n"), "built-in name")
    }
}
