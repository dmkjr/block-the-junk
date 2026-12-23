import XCTest
import UIKit
import UniformTypeIdentifiers
@testable import ReportTheJunk

final class IntakeTests: XCTestCase {
    func testNativeItemsKeepTheSystemSenderAndDateWithoutImplicitBlocking() {
        JunkStore.useMemory(Vault())
        defer { JunkStore.useMemory(Vault()) }

        let received = Date(timeIntervalSince1970: 1_700_000_000)
        let call = NativeCommunication(kind: "call", sender: "(843) 555-0181", receivedAt: received, body: nil)
        let sms = NativeCommunication(kind: "text", sender: "77260", receivedAt: received,
                                      body: "Call 866-555-0101 or email someone@example.test")
        XCTAssertFalse(JunkStore.addNativeCommunications([]))
        XCTAssertTrue(JunkStore.addNativeCommunications([call, sms, call]))
        XCTAssertTrue(JunkStore.addNativeCommunications([sms]))
        let entries = JunkStore.load().reports
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.first?.address, "77260")
        XCTAssertEqual(entries.first?.body, sms.body)
        XCTAssertEqual(entries.last?.address, "+18435550181")
        XCTAssertEqual(entries.last?.createdAt, received)
        XCTAssertTrue(entries.allSatisfy { $0.community == .notShared && $0.destinationsSent.isEmpty })
        XCTAssertTrue(BlocklistBuilder.localNumbers(entries).isEmpty)
    }

    func testScreenshotUsesHeaderCallerAndIgnoresTranscriptCallback() throws {
        func scan(header: String) throws -> String? {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 470, height: 940)).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 470, height: 940))
                let style: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: 24, weight: .semibold),
                    .foregroundColor: UIColor.black,
                ]
                (header as NSString).draw(at: CGPoint(x: 50, y: 125), withAttributes: style)
                ("866-555-0145" as NSString).draw(at: CGPoint(x: 50, y: 690), withAttributes: style)
            }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            defer { try? FileManager.default.removeItem(at: file) }
            try XCTUnwrap(image.pngData()).write(to: file)
            return Intake.screenshotCaller(from: file)
        }

        XCTAssertEqual(try scan(header: "+1 (470) 555-0145"), "+14705550145")
        XCTAssertNil(try scan(header: "Unknown Caller"))
    }

    func testSharedAudioFallsBackToProvidedFilename() async {
        let file = URL(fileURLWithPath: "/tmp/+1 (470) 555-0145.m4a")
        let provider = NSItemProvider(item: file as NSURL, typeIdentifier: UTType.fileURL.identifier)
        provider.suggestedName = "Audio Recording"
        let caller = await Intake.sharedAudioCaller(provider, title: "Voicemail", caption: nil)
        XCTAssertEqual(caller, "+14705550145")
    }

    func testSharedAudioReadsFilenameFromAnAudioFileRepresentation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("+1 (470) 555-0145.m4a")
        try Data([0]).write(to: file)
        let provider = NSItemProvider()
        provider.registerFileRepresentation(
            forTypeIdentifier: UTType.mpeg4Audio.identifier, fileOptions: [], visibility: .all
        ) { completion in
            completion(file, false, nil)
            return nil
        }

        let caller = await Intake.sharedAudioCaller(provider, title: nil, caption: nil)
        XCTAssertEqual(caller, "+14705550145")
    }

    func testSharedContactExtractsOnlyDistinctPhoneNumbers() {
        let card = """
        BEGIN:VCARD
        VERSION:3.0
        N:Example;Test;;;
        FN:Test Example
        TEL;TYPE=CELL:+1 (830) 555-0120
        TEL;TYPE=HOME:830-555-0120
        TEL;TYPE=WORK:+44 20 7946 0958
        EMAIL:test@example.com
        NOTE:Reference 8435550199
        END:VCARD
        """
        XCTAssertEqual(Intake.contactNumbers(from: Data(card.utf8)), ["+18305550120", "+442079460958"])
        XCTAssertEqual(Intake.contactNumbers(from: Data("not a contact".utf8)), [])
    }

    func testSharedAudioPrefillsOnlyAnUnambiguousPhoneNumber() {
        XCTAssertEqual(Intake.audioCaller(from: "+1 (470) 555-0145.m4a"), "+14705550145")
        XCTAssertEqual(Intake.audioCaller(from: "Voicemail from +1 (470) 555-0145.m4a"), "+14705550145")
        XCTAssertEqual(Intake.audioCaller(from: "Caller: (470) 555‑0145"), "+14705550145")
        XCTAssertNil(Intake.audioCaller(from: "Voicemail 2026-11-25 15.28.m4a"))
        XCTAssertNil(Intake.audioCaller(from: "Please call me at 470-555-0145"))
        XCTAssertNil(Intake.audioCaller(from: "2026-11-25.m4a"))
        XCTAssertNil(Intake.audioCaller(from: "2026-11-25 13.m4a"))
        XCTAssertNil(Intake.audioCaller(from: "Recording.m4a"))
    }

    func testLegacyAccountVaultMigratesWithoutTokenOrServer() throws {
        let legacy = """
        {"profile": {"first": "Jamie", "last": "Reporter", "street": "1 Main", "city": "Charleston",
          "state": "SC", "zip": "29401", "phone": "8435550100", "email": "j@example.com",
          "token": "old-session", "serverURL": "http://old.example:8791"},
         "reports": [{"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "remoteID": 42,
          "createdAt": "2026-01-02T03:04:05Z", "kind": "call", "address": "+18435550100",
          "body": "", "note": "", "status": "filing", "confirmation": "", "source": "app"}]}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let vault = try decoder.decode(Vault.self, from: Data(legacy.utf8))

        XCTAssertEqual(vault.profile.name, "Jamie Reporter")
        XCTAssertEqual(vault.profile.street, "1 Main")
        XCTAssertEqual(vault.reports.first?.address, "+18435550100")
        XCTAssertEqual(vault.reports.first?.community, .notShared, "Old reports are not shared after upgrade")
        XCTAssertEqual(vault.reports.first?.destinationsSent, [])

        let saved = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        XCTAssertFalse(saved.contains("token"))
        XCTAssertFalse(saved.contains("serverURL"))
        XCTAssertFalse(saved.contains("old-session"))
    }

    func testServiceEndpointIsPublicHTTPS() {
        XCTAssertEqual(ServiceEndpoint.baseURL.absoluteString, "https://junk.sitekings.net")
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

    func testScreenshotCallersReturnsNothingForAnImageWithNoNumbers() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 300)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
            let style: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .semibold),
                .foregroundColor: UIColor.black,
            ]
            ("No phone numbers here" as NSString).draw(at: CGPoint(x: 20, y: 130), withAttributes: style)
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: file) }
        try XCTUnwrap(image.pngData()).write(to: file)
        XCTAssertEqual(Intake.screenshotCallers(from: file), [])
    }

    func testScreenshotImportHandsNumbersToTheAppAndClearsAfterPickup() {
        ScreenshotImport.clear()
        defer { ScreenshotImport.clear() }
        XCTAssertNil(ScreenshotImport.take(), "Nothing pending before a share")

        ScreenshotImport.pending(numbers: ["+147****0145", "", "+184****0199"])
        let taken = ScreenshotImport.take()
        XCTAssertEqual(taken, ["+147****0145", "+184****0199"], "Blank entries are dropped and all numbers survive")
        XCTAssertNil(ScreenshotImport.take(), "Pickup consumes the pending list so a sheet cannot show twice")

        ScreenshotImport.pending(numbers: [])
        XCTAssertNil(ScreenshotImport.take(), "An empty share parks nothing")
    }
}
