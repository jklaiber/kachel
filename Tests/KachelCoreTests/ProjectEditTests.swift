import XCTest
@testable import KachelCore

final class ProjectEditTests: XCTestCase {
    let work = Project(name: "work", places: [
        .init(workspace: "1", open: ["Terminal", "com.apple.Safari"], layout: .tall),
        .init(workspace: "3", open: ["com.tinyspeck.slackmacgap"]),
    ])

    func testRoundTripOnTheDefaultConfig() throws {
        let t = Settings.setProjects(Settings.defaultYAML, [work, Project(name: "music", places: [.init(workspace: "9", open: ["Music"], layout: .full)])])
        let s = try Settings.parse(t)
        XCTAssertEqual(s.projects.map(\.name), ["music", "work"])
        XCTAssertEqual(s.project(named: "work"), work)
        XCTAssertEqual(s.keys.count, try Settings.parse(Settings.defaultYAML).keys.count, "nothing else changed")
        XCTAssertTrue(t.contains("# Projects: a set of apps"), "the comment above stays")
        XCTAssertTrue(t.contains("#       open: [Terminal, Safari]"), "and the example")
    }

    func testRemovingTheLastOne() throws {
        let one = Settings.setProjects(Settings.defaultYAML, [work])
        let none = Settings.setProjects(one, [])
        XCTAssertTrue(none.contains("\nprojects: {}\n"))
        XCTAssertEqual(try Settings.parse(none).projects, [])
        XCTAssertEqual(none, Settings.defaultYAML, "back to how it was")
    }

    func testAFileWithoutTheSection() throws {
        let t = Settings.setProjects("mod: alt\n", [work])
        XCTAssertEqual(try Settings.parse(t).projects, [work])
    }

    func testNamesAndAppsThatNeedQuotes() throws {
        let odd = Project(name: "Work: deep", places: [.init(workspace: "2", open: ["Visual Studio Code", "a, b"])])
        // A name with a space can't be called; the settings window doesn't make one.
        let t = Settings.setProjects(Settings.defaultYAML, [Project(name: "deep", places: odd.places)])
        XCTAssertEqual(try Settings.parse(t).project(named: "deep")?.places[0].open, ["Visual Studio Code", "a, b"])
    }

    func testAProjectWithoutWorkspacesYet() throws {
        let t = Settings.setProjects(Settings.defaultYAML, [Project(name: "new", places: [])])
        XCTAssertEqual(try Settings.parse(t).project(named: "new")?.places, [])
    }

    // MARK: commands

    let onCall = Project(name: "on-call", places: [
        .init(workspace: "8", open: ["Slack"], run: [
            .init(#"open -na "Google Chrome" --args --new-window https://grafana.example.com/d/a?b=1&c='x'"#, app: "Google Chrome"),
            .init(#"printf 'a\tb' | pbcopy"#),
        ]),
        .init(workspace: "7", open: [], layout: .tall, run: [
            .init(#"osascript -e 'tell application "iTerm" to create window with default profile'"#, app: "iTerm"),
        ]),
    ])

    func testCommandsRoundTrip() throws {
        let t = Settings.setProjects(Settings.defaultYAML, [onCall])
        XCTAssertEqual(try Settings.parse(t).project(named: "on-call"), onCall, "quotes, backslashes and & as they were:\n\(t)")
    }

    func testCommandsAsTheDocsWriteThem() throws {
        let s = try Settings.parse("""
            projects:
              on-call:
                - workspace: 8
                  open:
                    - Slack
                    - run: open -na "Google Chrome" --args --new-window https://example.com
                      app: Google Chrome
                    - run: shortcuts run "Do Not Disturb on"
            """)
        let place = try XCTUnwrap(s.project(named: "on-call")?.places.first)
        XCTAssertEqual(place.open, ["Slack"])
        XCTAssertEqual(place.run, [.init(#"open -na "Google Chrome" --args --new-window https://example.com"#, app: "Google Chrome"),
                                   .init(#"shortcuts run "Do Not Disturb on""#)])
    }

    func testBadCommands() {
        XCTAssertThrowsError(try Settings.parse("projects:\n  a:\n    - workspace: 1\n      open:\n        - app: Safari\n"), "app without run")
        XCTAssertThrowsError(try Settings.parse("projects:\n  a:\n    - workspace: 1\n      open:\n        - run: ''\n"), "an empty command")
        XCTAssertThrowsError(try Settings.parse("projects:\n  a:\n    - workspace: 1\n      open:\n        - run: ls\n          wait: 3\n"), "unknown key")
    }

    func testTakeFromNowKeepsTheCommands() {
        let now: [Project.Place] = [.init(workspace: "8", open: ["Slack"], layout: .full), .init(workspace: "1", open: ["Safari"])]
        let merged = Project.places(now: now, keepingCommandsOf: onCall.places)
        XCTAssertEqual(merged.map(\.workspace), ["8", "1", "7"])
        XCTAssertEqual(merged[0].open, ["Slack"])
        XCTAssertEqual(merged[0].layout, .full, "the layout now")
        XCTAssertEqual(merged[0].run, onCall.places[0].run)
        XCTAssertEqual(merged[2].run, onCall.places[1].run, "a workspace with only commands stays")
        XCTAssertEqual(merged[2].layout, .tall)
    }

    func testTheRecipesAreValid() throws {
        let p = Project(name: "r", places: [.init(workspace: "1", open: [], run: Project.Run.recipes.map(\.run))])
        XCTAssertEqual(try Settings.parse(Settings.setProjects(Settings.defaultYAML, [p])).project(named: "r"), p)
    }

    // MARK: order

    /// Apps and commands mixed: the order in the file is kept, both ways.
    func testTheOrderOfTheListIsKept() throws {
        let mixed = Project(name: "mixed", places: [.init(workspace: "8", items: [
            .run(.init("open one", app: "Google Chrome")), .app("Slack"), .run(.init("open two", app: "iTerm")), .app("Mail"),
        ], layout: .tall)])
        let t = Settings.setProjects(Settings.defaultYAML, [mixed])
        XCTAssertEqual(try Settings.parse(t).project(named: "mixed"), mixed, t)
    }

    func testMovingAnEntry() {
        var p = Project.Place(workspace: "1", open: ["A", "B", "C"])
        p.move(2, by: -1)
        XCTAssertEqual(p.open, ["A", "C", "B"])
        p.move(0, by: 1)
        XCTAssertEqual(p.open, ["C", "A", "B"])
        p.move(0, by: -1)
        p.move(2, by: 1)
        XCTAssertEqual(p.open, ["C", "A", "B"], "nothing at the ends")
    }

    /// A command that was first (the master) still is.
    func testTakeFromNowKeepsACommandsPlace() {
        let chrome = Project.Item.run(.init("open one", app: "Google Chrome"))
        let old = [Project.Place(workspace: "8", items: [chrome, .app("Slack")])]
        let merged = Project.places(now: [.init(workspace: "8", open: ["Mail", "Notes"])], keepingCommandsOf: old)
        XCTAssertEqual(merged[0].items, [chrome, .app("Mail"), .app("Notes")])
    }
}
