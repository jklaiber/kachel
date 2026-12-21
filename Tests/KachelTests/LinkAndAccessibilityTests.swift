import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// kachel:// links, opened by macOS.
final class LinkOpenTests: WindowManagerTestCase {
    func testALinkRunsItsCommand() throws {
        try start()
        let a = sys.open("test.kachel.a", title: "Alpha", pid: 6000)
        refresh()
        XCTAssertTrue(wm.openLink(URL(string: "kachel://shift/4")!).ok)
        XCTAssertEqual(workspace(of: a), "4")
        XCTAssertTrue(wm.openLink(URL(string: "kachel://workspace/4")!).ok)
        XCTAssertEqual(wm.ss.current.tag, "4")
    }

    func testALinkCantRunAShellCommand() throws {
        try start()
        let r = wm.openLink(URL(string: "kachel://spawn/touch%20/tmp/kachel-link-test")!)
        XCTAssertFalse(r.ok)
        XCTAssertTrue(r.output.contains("can't be run from a link"), r.output)
        XCTAssertEqual(sys.ran, [])
    }

    /// A second copy of Kachel, started for a link, hands it to this one.
    func testAHandedOverLinkRunsHere() throws {
        try start()
        XCTAssertTrue(wm.ctl("open-link kachel://workspace/3").ok)
        XCTAssertEqual(wm.ss.current.tag, "3")
    }

    func testAnEmptyCommandIsJustAnError() throws {
        try start()
        XCTAssertFalse(wm.ctl("").ok)
        XCTAssertFalse(wm.ctl("   ").ok)
    }

    func testAHandedOverLinkIsCheckedLikeAnyLink() throws {
        try start()
        let r = wm.ctl("open-link kachel://spawn/touch%20/tmp/kachel-link-test")
        XCTAssertFalse(r.ok)
        XCTAssertEqual(sys.ran, [])
        XCTAssertFalse(wm.ctl("open-link").ok)
    }
}

/// VoiceOver, Reduce Transparency and Increase Contrast.
@MainActor
final class AccessibilityTests: WindowManagerTestCase {
    private var heard: [String] = []

    private func listen() {
        heard = []
        wm.announce = { [unowned self] in self.heard.append($0) }
    }

    func testWorkspaceSwitchIsSpoken() throws {
        try start()
        listen()
        _ = sys.open("test.kachel.a", title: "Alpha", pid: 6000)
        refresh()
        try run("workspace 2")
        XCTAssertEqual(heard.last, "Workspace 2, empty")
        try run("workspace 1")
        XCTAssertEqual(heard.last, "Workspace 1, 1 window")
    }

    func testLayoutAndPausingAreSpoken() throws {
        try start()
        listen()
        try run("layout full")
        XCTAssertEqual(heard.last, "Layout Full")
        try run("toggle-tiling")
        XCTAssertEqual(heard.last, "Tiling paused")
        try run("toggle-tiling")
        XCTAssertEqual(heard.last, "Tiling resumed, layout Full")
    }

    /// Focus moving between windows is VoiceOver's own job: nothing extra.
    func testNothingSpokenWhenOnlyFocusMoves() throws {
        try start()
        _ = sys.open("test.kachel.a", title: "Alpha", pid: 6000)
        _ = sys.open("test.kachel.b", title: "Beta", pid: 6001)
        refresh()
        listen()
        try run("focus-down")
        try run("swap-down")
        XCTAssertEqual(heard, [])
    }

    func testTheBarReadsOutLoud() throws {
        var s = BarSettings()
        s.right = [.cpu, .battery, .clock]
        let v = Bar.demoView(width: 1200, height: 30, settings: s, content: Screenshots.demoContent(), now: Screenshots.demoNow,
                             cpu: 0.12, memory: 0, down: 0, up: 0)
        _ = Snapshot.image(of: v)          // draws it, like the screen would
        let items = Bar.spokenItems(of: v)
        let labels = items.map(\.label)
        XCTAssertEqual(labels.first, "Workspace 1, current, has windows")
        XCTAssertTrue(labels.contains("Workspace 2, on another display, has windows"), "\(labels)")
        XCTAssertTrue(labels.contains("Workspace 4, empty"), "\(labels)")
        XCTAssertTrue(labels.contains("Layout: Tall"), "\(labels)")
        XCTAssertTrue(labels.contains("kachel — zsh"), "\(labels)")
        XCTAssertTrue(labels.contains("CPU 12%"), "\(labels)")
        XCTAssertTrue(labels.contains("Battery 82%"), "\(labels)")
        XCTAssertEqual(items.first?.button, true, "workspaces can be pressed")
        XCTAssertEqual(items.first { $0.label == "Layout: Tall" }?.button, false)
    }

    func testWorkspaceWithCount() {
        XCTAssertEqual(Bar.spoken(Bar.Tag(name: "web", active: false, visible: false, hasWindows: true, count: 3)),
                       "Workspace web, 3 windows")
        XCTAssertEqual(Bar.spoken(Bar.Tag(name: "2", active: true, visible: true, hasWindows: true, count: 1)),
                       "Workspace 2, current, 1 window")
    }

    func testWorkspaceWithApps() {
        let apps = [Bar.Tag.App(name: "Mail", path: "/Applications/Mail.app"), .init(name: "Calendar", path: "/Applications/Calendar.app")]
        XCTAssertEqual(Bar.spoken(Bar.Tag(name: "2", active: false, visible: true, hasWindows: true, count: 3, apps: apps)),
                       "Workspace 2, on another display, 3 windows: Mail, Calendar")
    }

    /// Reduce Transparency: a solid bar, like the menu bar. Increase Contrast:
    /// macOS's high-contrast colours.
    func testBarFollowsTheDisplaySettings() {
        typealias L = Bar.Look
        XCTAssertEqual(Bar.look(background: .transparent, dark: true, reduceTransparency: false, increaseContrast: false),
                       L(appearance: .darkAqua, fill: .none))
        XCTAssertEqual(Bar.look(background: .blur, dark: false, reduceTransparency: false, increaseContrast: false),
                       L(appearance: .aqua, fill: .blur))
        XCTAssertEqual(Bar.look(background: .transparent, dark: false, reduceTransparency: true, increaseContrast: false),
                       L(appearance: .aqua, fill: .solid))
        XCTAssertEqual(Bar.look(background: .blur, dark: true, reduceTransparency: true, increaseContrast: true),
                       L(appearance: .accessibilityHighContrastDarkAqua, fill: .solid))
        XCTAssertEqual(Bar.look(background: .transparent, dark: false, reduceTransparency: false, increaseContrast: true),
                       L(appearance: .accessibilityHighContrastAqua, fill: .none))
    }

    func testPickersSayWhatsSelected() {
        let e = WindowSwitcher.Entry(id: 1, app: "Safari", title: "Kachel docs", icon: nil, workspace: 1, tag: "2",
                                     visible: false, active: false, recency: 0, focused: false)
        XCTAssertEqual(WindowSwitcher.spoken(e, index: 0, of: 4), "Safari, Kachel docs, workspace 2, 1 of 4")
        var untitled = e
        untitled.title = "Safari"
        XCTAssertEqual(WindowSwitcher.spoken(untitled, index: 3, of: 4), "Safari, workspace 2, 4 of 4")
        XCTAssertEqual(RulePicker.spoken(app: "Mail", tags: (1...9).map(String.init), current: 2, floats: false, hasRule: true),
                       "Rule for Mail, opens on workspace 3. Press 1 to 9 for a workspace, F to float, Delete to remove the rule, Escape to cancel.")
    }
}
