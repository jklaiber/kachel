import XCTest
@testable import KachelCore

/// The bar menu's calculator.
final class CalculatorTests: XCTestCase {
    private func calc(_ s: String) -> String? { Calculator.evaluate(s).map(Calculator.format) }

    func testSums() {
        XCTAssertEqual(calc("12*7.5"), "90")
        XCTAssertEqual(calc("1+2*3"), "7")
        XCTAssertEqual(calc("(1+2)*3"), "9")
        XCTAssertEqual(calc("2^3^2"), "512", "powers right to left")
        XCTAssertEqual(calc("-2^2"), "-4")
        XCTAssertEqual(calc("10 % 4"), "2")
        XCTAssertEqual(calc("1/3"), "0.3333333333")
        XCTAssertEqual(calc("= 3 x 4"), "12")
        XCTAssertEqual(calc("6 ÷ 4"), "1.5")
        XCTAssertEqual(calc("2,5*2"), "5", "a comma for the decimal point")
    }

    func testNotASum() {
        for s in ["", "42", "-5", "saf", "1/0", "(1+2", "1+", "ws 3", "2 3", "x"] {
            XCTAssertNil(Calculator.evaluate(s), s)
        }
    }
}
