import XCTest
@testable import KachelCore

/// examples/scripts: each one reads as the bar menu reads it, is executable,
/// and its syntax is fine.
final class ExampleScriptsTests: XCTestCase {
    private let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("examples/scripts")

    private var scripts: [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { ["sh", "py"].contains($0.pathExtension) }.sorted { $0.path < $1.path }
    }

    func testThereAreSome() {
        XCTAssertGreaterThanOrEqual(scripts.count, 6)
    }

    func testEachHasATitleAndIsExecutable() throws {
        for url in scripts {
            let text = try String(contentsOf: url, encoding: .utf8)
            let s = Launcher.script(path: url.path, text: text)
            XCTAssertTrue(text.contains("# @kachel.title "), url.lastPathComponent)
            XCTAssertNotNil(s.interpreter, "\(url.lastPathComponent): a #! line")
            XCTAssertTrue(FileManager.default.isExecutableFile(atPath: url.path), "\(url.lastPathComponent): chmod +x")
            XCTAssertFalse(text.contains("@raycast."), url.lastPathComponent)
        }
    }

    func testArgumentsAndChoices() throws {
        func script(_ name: String) throws -> Launcher.Script {
            let url = folder.appendingPathComponent(name)
            return Launcher.script(path: url.path, text: try String(contentsOf: url, encoding: .utf8))
        }
        XCTAssertEqual(try script("call.sh").arguments.first?.choicesCommand, "cat people.tsv")
        XCTAssertNotNil(try script("kill-port.sh").arguments.first?.choicesCommand)
        XCTAssertEqual(try script("tz.py").arguments.count, 1)
        XCTAssertTrue(try script("dark-mode.sh").silent)
        let people = try String(contentsOf: folder.appendingPathComponent("people.tsv"), encoding: .utf8)
        XCTAssertEqual(Launcher.choices(fromOutput: people).first, .init(title: "Sam Huber", value: "sam.huber@example.com"))
    }

    func testSyntax() throws {
        for url in scripts {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            p.arguments = url.pathExtension == "py"
                ? ["python3", "-c", "import ast, sys; ast.parse(open(sys.argv[1]).read())", url.path]
                : ["bash", "-n", url.path]
            try p.run()
            p.waitUntilExit()
            XCTAssertEqual(p.terminationStatus, 0, url.lastPathComponent)
        }
    }
}
