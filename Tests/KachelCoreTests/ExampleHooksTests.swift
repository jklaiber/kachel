import XCTest
@testable import KachelCore

/// The hooks in examples/hooks (and on the website) do what they say: run
/// the way Kachel runs a hook, with a `kachel` that writes down what it's told.
final class ExampleHooksTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("kachel-hooks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fake = dir.appendingPathComponent("kachel")
        try "#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$(dirname \"$0\")/told\"\n".write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    /// Runs the hook for an event, as Kachel does; what `kachel` was told.
    func run(_ hook: String, event: String, json: String) throws -> [String] {
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../examples/hooks/\(hook)").standardized.path
        let line = API.hookLine(Launcher.quote(script), environment: API.environment(event: event, json: json))
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Ours first, so the fake `kachel` wins over an installed one.
        p.arguments = ["-c", line.replacingOccurrences(of: "export PATH=\"", with: "export PATH=\"\(dir.path):")]
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        let told = (try? String(contentsOf: dir.appendingPathComponent("told"), encoding: .utf8)) ?? ""
        return told.split(separator: "\n").map(String.init)
    }

    func opened(_ bundle: String, _ title: String, id: Int = 4127) -> String {
        #"{"event":"window-opened","version":1,"window":{"app":"x","bundle-id":"\#(bundle)","floating":false,"id":\#(id),"title":"\#(title)","workspace":"1"}}"#
    }

    func testZoomsSmallWindowsGoToNine() throws {
        XCTAssertEqual(try run("zoom-to-9.sh", event: "window-opened", json: opened("us.zoom.xos", "Zoom Meeting")),
                       ["shift 9 --window 4127; toggle-float --window 4127"])
    }

    func testZoomsMainWindowStays() throws {
        XCTAssertEqual(try run("zoom-to-9.sh", event: "window-opened", json: opened("us.zoom.xos", "Zoom Workplace")), [])
    }

    func testOtherAppsAreLeftAlone() throws {
        XCTAssertEqual(try run("zoom-to-9.sh", event: "window-opened", json: opened("com.apple.Safari", "Zoom Meeting")), [])
    }

    /// What it asks for is something Kachel takes.
    func testItsCommandsParse() throws {
        let told = try run("zoom-to-9.sh", event: "window-opened", json: opened("us.zoom.xos", "Chat"))
        for line in API.commands(try XCTUnwrap(told.first)) {
            let t = try API.target(line)
            XCTAssertEqual(t.window, 4127)
            XCTAssertNoThrow(try Settings.parseCommand(t.command, workspaceCount: 9, context: "test"))
        }
    }
}
