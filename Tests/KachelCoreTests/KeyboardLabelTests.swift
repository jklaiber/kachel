import XCTest
@testable import KachelCore

final class KeyboardLabelTests: XCTestCase {
    func testApplesLayoutsHaveTheirCountry() {
        XCTAssertEqual(KeyboardLabel.short(id: "com.apple.keylayout.US", name: "U.S."), "US")
        XCTAssertEqual(KeyboardLabel.short(id: "com.apple.keylayout.SwissGerman", name: "Swiss German"), "CH")
        XCTAssertEqual(KeyboardLabel.short(id: "com.apple.keylayout.German", name: "German"), "DE")
    }

    func testOtherLayoutsGetOneMadeFromTheirName() {
        XCTAssertEqual(KeyboardLabel.short(id: "org.sil.ukelele.keyboardlayout.x.custom-us-altgr-intl", name: "custom-us-altgr-intl"), "US")
        XCTAssertEqual(KeyboardLabel.short(id: "x.y.Colemak", name: "Colemak"), "COL")
        XCTAssertEqual(KeyboardLabel.short(id: "x.y.Programmer", name: "Programmer Dvorak"), "PD")
    }

    func testYourLabelsComeFirst() {
        let labels = ["custom-us-altgr-intl": "US+", "SwissGerman": "SG"]
        XCTAssertEqual(KeyboardLabel.short(id: "a.b.custom-us-altgr-intl", name: "custom-us-altgr-intl", labels: labels), "US+")
        XCTAssertEqual(KeyboardLabel.short(id: "com.apple.keylayout.SwissGerman", name: "Swiss German", labels: labels), "SG")
    }

    func testTwoLayoutsThatWouldLookTheSameAreToldApart() {
        let all = [(id: "com.apple.keylayout.SwissGerman", name: "Swiss German"), (id: "com.apple.keylayout.US", name: "U.S."),
                   (id: "org.unknown.keylayout.custom-us-altgr-intl", name: "custom-us-altgr-intl")]
        XCTAssertEqual(KeyboardLabel.short(id: all[1].id, name: all[1].name, among: all), "US")
        XCTAssertEqual(KeyboardLabel.short(id: all[2].id, name: all[2].name, among: all), "US+")
        XCTAssertEqual(KeyboardLabel.short(id: all[0].id, name: all[0].name, among: all), "CH")
        // Named yourself: as you named it.
        XCTAssertEqual(KeyboardLabel.short(id: all[2].id, name: all[2].name, among: all, labels: ["custom-us-altgr-intl": "INT"]), "INT")
        let three = all + [(id: "x.y.us-dev", name: "us-dev")]
        XCTAssertEqual(KeyboardLabel.short(id: "x.y.us-dev", name: "us-dev", among: three), "US3")
    }

    func testLabelsFromTheConfig() throws {
        let s = try Settings.parse("bar:\n  keyboard:\n    labels: {custom-us-altgr-intl: US+, Swiss German: CH}\n")
        XCTAssertEqual(s.bar.keyboardLabels, ["custom-us-altgr-intl": "US+", "Swiss German": "CH"])
        XCTAssertEqual(try Settings.parse("bar:\n  keyboard:\n    flags: true\n").warnings, ["unknown setting 'bar.keyboard.flags' ignored"])
    }
}
