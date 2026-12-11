import XCTest
@testable import FitnessTracker

final class InputRulesTests: XCTestCase {
    func testValid() { XCTAssertEqual(InputRules.repetitions(" 8 "), 8) }
    func testInvalid() {
        for input in ["", "-1", "3.5", "12abc", "0", "1000"] {
            XCTAssertNil(InputRules.repetitions(input), input)
        }
    }
}
