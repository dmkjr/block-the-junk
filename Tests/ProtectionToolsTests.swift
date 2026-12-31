import XCTest
@testable import ReportTheJunk

final class MessageFilterTests: XCTestCase {
    private func verdict(_ body: String, sender: String? = "+18435550100", settings: MessageFilterSettings = .init(),
                         lists: MessageFilterLists = .init()) -> MessageFilter.Verdict {
        MessageFilter.classify(sender: sender, body: body, settings: settings, lists: lists)
    }

    func testCatchesCommonScams() {
        for text in [
            "USPS: Your package is on hold due to an incomplete address. Update: https://usps-redelivery.help/track",
            "E-ZPass: You have an unpaid toll. Pay to avoid a late fee: https://ezpass-pay.top/i",
            "Your Wells Fargo account is locked. Verify at http://wellsfargo-secure.com",
            "Your Netflix payment failed, update now: https://bit.ly/3xYz",
            "Unpaid toll: pay immediately. Please reply Y, then reopen the message to activate the link, or copy it to Safari.",
        ] { XCTAssertEqual(verdict(text), .junk(.scamPattern), text) }
    }

    func testLeavesRealTextsAlone() {
        for text in [
            "Hey, are we still on for dinner at 7?",
            "Your verification code is 482913. Do not share it.",
            "USPS: your package 9400 was delivered. https://tools.usps.com/go/track",
            "Reminder: your dental appointment is tomorrow at 9. Reply C to confirm.",
            "Amazon: your delivery is 3 stops away. https://amazon.com/track",
            "Photos from the weekend: https://photos.example.com/album",
            "Duke Energy: your payment is due. https://www.duke-energy.com/pay",
            "Your pharmacy order is ready. Reply YES to confirm pickup.",
        ] { XCTAssertFalse(verdict(text).isJunk, text) }
    }

    func testAnOfficialLinkDoesNotExcuseABadOne() {
        XCTAssertTrue(verdict("USPS package on hold https://usps.com or https://usps-fix.top/a").isJunk)
        XCTAssertFalse(MessageFilter.isOfficial("usps.com.evil.top"))
        XCTAssertFalse(MessageFilter.isOfficial("notusps.com"))
    }

    func testSenderListsAndAlwaysAllow() {
        var lists = MessageFilterLists(blocked: [18435550100])
        XCTAssertEqual(verdict("hi", lists: lists), .junk(.blockedNumber))
        lists.allowed = [18435550100]
        var settings = MessageFilterSettings()
        XCTAssertTrue(settings.addKeyword("Hi"))
        XCTAssertEqual(verdict("hi", settings: settings, lists: lists), .allow(.alwaysAllow))
        XCTAssertEqual(verdict("x", sender: "77260", lists: .init(reportedSenders: ["77260"])), .junk(.reportedSender))
        XCTAssertEqual(verdict("x", lists: .init(prefixes: [1843555])), .junk(.blockedPrefix))
        XCTAssertFalse(verdict("x", sender: nil, lists: .init(reportedSenders: ["", "unknown"])).isJunk)
        // A label alone never hides a text.
        XCTAssertFalse(verdict("hello", lists: .init(suspected: [18435550100])).isJunk)
    }

    func testOptionalRules() {
        let ask = "Chip in $5 before the election deadline"
        XCTAssertFalse(verdict(ask).isJunk)
        var settings = MessageFilterSettings()
        settings.political = true
        XCTAssertEqual(verdict(ask, settings: settings), .junk(.political))
        settings.emailSenders = true
        XCTAssertEqual(verdict("x", sender: "a@b.example", settings: settings), .junk(.emailSender))
        settings.scamPatterns = false
        XCTAssertFalse(verdict("USPS package on hold https://usps-fix.top/a", settings: settings).isJunk)
    }

    func testKeywordLimitsAndStorage() {
        var settings = MessageFilterSettings()
        XCTAssertFalse(settings.addKeyword(" a "))
        XCTAssertTrue(settings.addKeyword(" Solar "))
        XCTAssertFalse(settings.addKeyword("solar"))
        let backing = MemoryBacking()
        MessageFilterSettings.save(settings, backing: backing)
        XCTAssertEqual(MessageFilterSettings.load(backing: backing).keywords, ["solar"])
        XCTAssertEqual(try JSONDecoder().decode(MessageFilterSettings.self, from: Data("{}".utf8)), MessageFilterSettings())
    }
}

final class BlockedPrefixTests: XCTestCase {
    func testParsing() {
        for raw in ["843555", "(843) 555", "+1 843-555", "8435550199", "+18435550199", "1843555"] {
            XCTAssertEqual(BlockedPrefixes.parse(raw), 1843555, raw)
        }
        for raw in ["843", "800555", "8005551212", "911555", "843 155", "043555", "abc", "", "+44 20 7946 0958"] {
            XCTAssertNil(BlockedPrefixes.parse(raw), raw)
        }
        XCTAssertEqual(BlockedPrefixes.display(1843555), "(843) 555-xxxx")
    }

    func testEntriesAreAscendingUniqueAndRespectAlwaysAllow() {
        let numbers: [Int64] = [12125550100, 18435550005, 18435560000, 19995550100]
        let allowed: Set<Int64> = [18435550007]
        var out: [Int64] = []
        BlockedPrefixes.forEachBlocked(numbers: numbers, prefixes: [1843555, 1303555], allowed: allowed) { out.append($0) }
        XCTAssertEqual(out, Array(Set(out)).sorted())
        XCTAssertEqual(out.count, 20_000 - 1 + 3)
        XCTAssertFalse(out.contains(18435550007))
        XCTAssertTrue(out.contains(18435550005))
        XCTAssertEqual(BlockedPrefixes.addedCount([1843555, 1303555], blocked: numbers, allowed: allowed), 19_998)
    }

    func testOnlyActiveRangesContributeToCountsAndListPreparation() {
        let active = (100001...100010).map { Int64($0) }
        let inactive = Int64(100011)
        let prefixes = Set(active + [inactive])
        let explicit = inactive * BlockedPrefixes.size + 123
        let suspected = inactive * BlockedPrefixes.size + 456

        let lists = BlocklistBuilder.screening(
            local: [], community: [], suspected: [suspected], allowed: [], prefixes: prefixes
        )
        XCTAssertEqual(lists.identified, [suspected], "An inactive range must not suppress a spam label")
        XCTAssertEqual(
            BlockedPrefixes.addedCount(prefixes, blocked: [explicit], allowed: []),
            100_000,
            "Only the ten active ranges contribute to the total"
        )

        var out: [Int64] = []
        BlockedPrefixes.forEachBlocked(numbers: [explicit], prefixes: prefixes, allowed: []) { out.append($0) }
        XCTAssertTrue(out.contains(explicit), "An explicit block in an inactive range must remain in the list")
        XCTAssertEqual(out.count, 100_001)
    }

    func testOlderSettingsDecodeWithoutRanges() throws {
        XCTAssertTrue(try JSONDecoder().decode(CommunitySettings.self, from: Data("{}".utf8)).blockedPrefixes.isEmpty)
    }
}

final class BackupTests: XCTestCase {
    override func tearDown() { JunkStore.useMemory(Vault()) }

    func testBackupRoundTripLeavesTheProfileOutAndDropsSharedState() throws {
        JunkStore.useMemory(Vault())
        var report = JunkStore.add(raw: "8435550100", hint: "call", note: "n", source: "app")
        report.community = .shared
        report.remoteID = 9
        let data = try JSONEncoder.iso.encode(ListBackup(reports: [report], blockedNumbers: [18435550101], allowedNumbers: [],
                                                         blockedPrefixes: [1843555], keywords: ["solar"]))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("profile"))
        let backup = try ListBackup.decode(data)
        XCTAssertEqual(backup.reports.first?.community, .notShared)
        XCTAssertNil(backup.reports.first?.remoteID)
        XCTAssertEqual(backup.reports.first?.sharingReason, .previouslyShared)
        XCTAssertFalse(try XCTUnwrap(backup.reports.first).canShare)
        JunkStore.useMemory(Vault())
        XCTAssertEqual(JunkStore.merge(backup.reports), 1)
        XCTAssertEqual(JunkStore.merge(backup.reports), 0)
        XCTAssertThrowsError(try ListBackup.decode(Data("[]".utf8)))
    }

    func testCSVNeutralizesFormulasAndQuotes() {
        XCTAssertEqual(EvidenceCSV.field("=HYPERLINK(\"x\")"), "\"'=HYPERLINK(\"\"x\"\")\"")
        XCTAssertEqual(EvidenceCSV.field("a,b\nc"), "\"a,b\nc\"")
        XCTAssertEqual(EvidenceCSV.field("+18435550100"), "\"'+18435550100\"")
    }

    func testReadsABackupWrittenByTheAndroidApp() throws {
        let json = #"""
{
  "format": 1,
  "reports": [
    {
      "id": "EE7B1ED4-B736-4798-A2D1-B1B23E3D1948",
      "createdAt": "2026-12-01T02:50:44Z",
      "kind": "email",
      "address": "billing@secure-alerts.example",
      "body": "billing@secure-alerts.example your account is suspended https:\/\/bit.ly\/x",
      "note": "",
      "status": "new",
      "confirmation": "",
      "source": "app",
      "community": "notShared",
      "destinationsSent": [],
      "destinationsAwaitingReceipt": [
        "apwg"
      ],
      "destinationsReportedFiled": [],
      "hiddenFromLog": false
    },
    {
      "id": "F54334EF-D0A1-45D1-9BC5-DA70E098F31A",
      "createdAt": "2026-12-01T02:49:43Z",
      "kind": "text",
      "address": "+18435550122",
      "body": "From 8435550122 unpaid toll https:\/\/ezpass-pay.top\/i",
      "note": "",
      "status": "new",
      "confirmation": "",
      "source": "app",
      "community": "notShared",
      "destinationsSent": [],
      "destinationsAwaitingReceipt": [
        "carrier7726",
        "apwg"
      ],
      "destinationsReportedFiled": [],
      "hiddenFromLog": false
    },
    {
      "id": "09CA55D7-5463-4E76-BE45-6CECFCE7A133",
      "createdAt": "2026-12-01T02:48:35Z",
      "kind": "call",
      "address": "+18435550111",
      "body": "8435550111 recorded warranty call",
      "note": "",
      "status": "new",
      "confirmation": "",
      "source": "app",
      "community": "notShared",
      "destinationsSent": [],
      "destinationsAwaitingReceipt": [
        "fcc",
        "stateAG"
      ],
      "destinationsReportedFiled": [],
      "hiddenFromLog": false
    }
  ],
  "blockedNumbers": [
    12125550133
  ],
  "allowedNumbers": [
    18435550142
  ],
  "blockedPrefixes": [
    1843555
  ],
  "keywords": []
}
"""#
        let backup = try ListBackup.decode(Data(json.utf8))
        XCTAssertEqual(backup.reports.map(\.kind), ["email", "text", "call"])
        XCTAssertEqual(backup.blockedNumbers, [12125550133])
        XCTAssertEqual(backup.allowedNumbers, [18435550142])
        XCTAssertEqual(backup.blockedPrefixes, [1843555])
    }
}
