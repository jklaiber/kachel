import CoreGraphics
import XCTest
@testable import KachelCore

/// Where a scratchpad shows: in the middle, against an edge, or in a corner,
/// inside the area tiled windows use.
final class ScratchpadPlacementTests: XCTestCase {
    /// The tiling area of a 1000×800 display with a 30 pt bar and 10 pt padding.
    private let area = CGRect(x: 10, y: 40, width: 980, height: 750)

    private func frame(_ p: Scratchpad.Position, _ w: Double = 0.5, _ h: Double = 0.4) -> CGRect {
        var sp = Scratchpad(name: "n", app: "a")
        sp.width = w; sp.height = h; sp.position = p
        return sp.frame(in: area)
    }

    func testEveryPosition() {
        // 490 × 300
        XCTAssertEqual(frame(.center), CGRect(x: 255, y: 265, width: 490, height: 300))
        XCTAssertEqual(frame(.top), CGRect(x: 255, y: 40, width: 490, height: 300))
        XCTAssertEqual(frame(.bottom), CGRect(x: 255, y: 490, width: 490, height: 300))
        XCTAssertEqual(frame(.left), CGRect(x: 10, y: 265, width: 490, height: 300))
        XCTAssertEqual(frame(.right), CGRect(x: 500, y: 265, width: 490, height: 300))
        XCTAssertEqual(frame(.topLeft), CGRect(x: 10, y: 40, width: 490, height: 300))
        XCTAssertEqual(frame(.topRight), CGRect(x: 500, y: 40, width: 490, height: 300))
        XCTAssertEqual(frame(.bottomLeft), CGRect(x: 10, y: 490, width: 490, height: 300))
        XCTAssertEqual(frame(.bottomRight), CGRect(x: 500, y: 490, width: 490, height: 300))
    }

    /// Half the width, all the height, on the left: exactly the left half of
    /// the tiling area, like a tiled column.
    func testLeftHalfIsAColumn() {
        XCTAssertEqual(frame(.left, 0.5, 1), CGRect(x: 10, y: 40, width: 490, height: 750))
    }

    func testParsesEveryPosition() throws {
        for p in Scratchpad.Position.allCases {
            let s = try Settings.parse("scratchpads:\n  - name: n\n    app: a\n    position: \(p.rawValue)\nkeys: {}\n")
            XCTAssertEqual(s.scratchpads.first?.position, p)
        }
    }

    func testUnknownPositionSaysWhatWorks() {
        XCTAssertThrowsError(try Settings.parse("scratchpads:\n  - name: n\n    app: a\n    position: middle\nkeys: {}\n")) { e in
            let text = "\(e)"
            XCTAssertTrue(text.contains("bottom-right"), text)
            XCTAssertTrue(text.contains("center"), text)
        }
    }

    /// The settings window writes it back as written in the config.
    func testRoundTrip() throws {
        var sp = Scratchpad(name: "notes", app: "com.apple.TextEdit")
        sp.position = .bottomRight
        let t = Settings.setScratchpads("scratchpads: []\nkeys: {}\n", [sp])
        XCTAssertTrue(t.contains("position: bottom-right"), t)
        XCTAssertEqual(try Settings.parse(t).scratchpads.first?.position, .bottomRight)
    }
}
