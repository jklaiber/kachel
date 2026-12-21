import AppKit
import XCTest
@testable import Kachel
@testable import KachelCore

/// The Projects page: renaming, and starting a project from what's open now.
final class ProjectsSettingsTests: WindowManagerTestCase {
    let config = """
        projects:
          work:
            - workspace: "1"
              open: [Safari]
          music:
            - workspace: "9"
              open: [Music]
        keys:
          mod-w: project work
          mod-1: workspace 1
        """

    func testRenamingUpdatesItsKey() throws {
        let s = try Settings.parse(config)
        let t = ProjectEditor.rename("work", to: "office", in: config, settings: s)
        let after = try Settings.parse(t)
        XCTAssertEqual(after.projects.map(\.name).sorted(), ["music", "office"])
        XCTAssertTrue(after.keys.values.contains(.project("office")))
        XCTAssertFalse(after.keys.values.contains(.project("work")))
        XCTAssertEqual(after.keys.count, s.keys.count)
    }

    func testNamesThatCantBeUsed() throws {
        let s = try Settings.parse(config)
        XCTAssertEqual(ProjectEditor.validName(" office ", renaming: "work", in: s), "office")
        XCTAssertNil(ProjectEditor.validName("", renaming: "work", in: s))
        XCTAssertNil(ProjectEditor.validName("deep work", renaming: "work", in: s), "kachel up takes one word")
        XCTAssertNil(ProjectEditor.validName("Music", renaming: "work", in: s), "another project's")
        XCTAssertNil(ProjectEditor.validName("work", renaming: "work", in: s))
        XCTAssertEqual(ProjectEditor.validName("Work", renaming: "work", in: s), "Work", "only its case")
    }

    /// "Take from Now": each workspace with windows, its apps once, its layout;
    /// scratchpads left out.
    func testTakeFromNow() throws {
        try start(config: """
            scratchpads:
              - name: notes
                app: com.apple.Notes
              - name: term
                app: com.apple.Terminal
            """)
        let safari = sys.open("com.apple.Safari", pid: 1001)
        _ = sys.open("com.apple.Safari", title: "Second", pid: 1001)
        let mail = sys.open("com.apple.mail", pid: 1002)
        refresh()
        wm.ss.focus(mail.id)
        try run("shift 3")
        try run("workspace 3")
        try run("next-layout")
        let layout3 = wm.ss.workspaces[2].layout
        try run("scratchpad notes")
        _ = sys.open("com.apple.Notes", pid: 1003)
        refresh()
        let places = wm.projectPlacesNow()
        XCTAssertEqual(places.map(\.workspace), ["1", "3"])
        XCTAssertEqual(places[0].open, ["com.apple.Safari"], "an app once")
        XCTAssertEqual(places[0].layout, wm.ss.workspaces[0].layout)
        XCTAssertEqual(places[1].open, ["com.apple.mail"], "not the scratchpad")
        XCTAssertEqual(places[1].layout, layout3)
        XCTAssertEqual(workspace(of: safari), "1")
    }

    /// What it takes is a project the config reads back the same.
    func testTakeFromNowRoundTrips() throws {
        try start()
        _ = sys.open("com.apple.Safari", pid: 1001)
        refresh()
        let p = Project(name: "now", places: wm.projectPlacesNow())
        let t = Settings.setProjects(Settings.defaultYAML, [p])
        XCTAssertEqual(try Settings.parse(t).project(named: "now"), p)
    }
}
