import XCTest
@testable import ReportTheJunk

final class IntakeTests: XCTestCase {
    func testParsesPhoneNumberAndPreservesEvidence() {
        let raw = "Call from (843) 555-0199 about a fake warranty"

        let result = Intake.parse(raw, hint: "call")

        XCTAssertEqual(result.kind, "call")
        XCTAssertEqual(result.address, "+18435550199")
        XCTAssertEqual(result.text, raw)
    }

    func testParsesEmailWhenPastedIntoCallReport() {
        let result = Intake.parse("Prize notice from spammer@example.com", hint: "call")

        XCTAssertEqual(result.kind, "email")
        XCTAssertEqual(result.address, "spammer@example.com")
    }
}
