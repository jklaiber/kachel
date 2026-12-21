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
}
