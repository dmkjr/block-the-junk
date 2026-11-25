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

    func testBuildsSortedUniqueCallKitNumbersFromCallReports() {
        let reports = [
            report(kind: "call", address: "+1 (843) 555-0199"),
            report(kind: "text", address: "+18435550199"),
            report(kind: "call", address: "843-555-0100"),
            report(kind: "call", address: "+1 843 555 0199"),
            report(kind: "email", address: "junk@example.com"),
        ]

        let result = BlocklistBuilder.numbers(
            local: reports,
            remote: ["+1 212 555 0100", "8435550100", "unknown"]
        )

        XCTAssertEqual(result, [12125550100, 18435550100, 18435550199])
    }

    func testRejectsValuesThatCannotBeCallerIDs() {
        XCTAssertNil(BlocklistBuilder.phoneNumber(from: "unknown"))
        XCTAssertNil(BlocklistBuilder.phoneNumber(from: "555-12"))
        XCTAssertNil(BlocklistBuilder.phoneNumber(from: "junk@example.com"))
    }

    private func report(kind: String, address: String) -> JunkReport {
        JunkReport(
            id: UUID(), remoteID: nil, createdAt: Date(), kind: kind,
            address: address, body: "", note: "", status: "new",
            confirmation: "", source: "test"
        )
    }
}
