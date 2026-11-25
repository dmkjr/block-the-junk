import XCTest
@testable import ReportTheJunk

final class IntakeTests: XCTestCase {
    func testLegacyServerOverrideDoesNotCarryCredentialsToFixedEndpoint() throws {
        var vault = Vault()
        vault.profile.token = "old-session"
        vault.reports = [report(kind: "call", address: "+18435550100")]
        vault.reports[0].remoteID = 42
        let encoded = try JSONEncoder().encode(vault)
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var profile = try XCTUnwrap(payload["profile"] as? [String: Any])

        for address in [ServiceEndpoint.baseURL.absoluteString + "/", "https://override.example"] {
            profile["serverURL"] = address
            payload["profile"] = profile
            let legacy = try JSONSerialization.data(withJSONObject: payload)
            let migrated = try JSONDecoder().decode(Vault.self, from: legacy)
            let usesFixedEndpoint = address != "https://override.example"
            XCTAssertEqual(migrated.profile.token, usesFixedEndpoint ? "old-session" : "")
            XCTAssertEqual(migrated.reports.first?.remoteID, usesFixedEndpoint ? 42 : nil)
            XCTAssertEqual(migrated.reports.first?.address, vault.reports.first?.address)
            let saved = try JSONEncoder().encode(migrated)
            XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("serverURL"))
        }
    }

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
