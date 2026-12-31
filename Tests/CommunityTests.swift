import XCTest
@testable import ReportTheJunk

final class InstallIDTests: XCTestCase {
    func testDevicePresenceTokenDoesNotReuseTheReportingID() {
        let backing = MemoryBacking()
        let reports = InstallIDStore(backing: backing)
        let presence = InstallIDStore(backing: backing, key: InstallIDStore.devicePresenceKey)
        let reportID = reports.current()
        let presenceID = presence.current()

        XCTAssertNotEqual(presenceID, reportID)
        XCTAssertEqual(presence.current(), presenceID)
        presence.clear()
        XCTAssertNil(presence.existing())
        XCTAssertEqual(reports.current(), reportID)
    }

    func testGeneratesLowercaseUUIDv4AndKeepsIt() {
        let store = InstallIDStore(backing: MemoryBacking())
        let first = store.current()

        XCTAssertTrue(InstallIDStore.isValid(first))
        XCTAssertEqual(first, first.lowercased())
        XCTAssertEqual(Array(first)[14], "4", "UUID version nibble")
        XCTAssertEqual(store.current(), first)
    }

    func testIDPersistsAcrossInstancesAndResetMakesANewOne() {
        let backing = MemoryBacking()
        let first = InstallIDStore(backing: backing).current()
        XCTAssertEqual(InstallIDStore(backing: backing).current(), first)

        let reset = InstallIDStore(backing: backing).regenerate()
        XCTAssertNotEqual(reset, first)
        XCTAssertEqual(InstallIDStore(backing: backing).current(), reset)
    }

    func testCorruptStoredIDIsReplaced() {
        let backing = MemoryBacking()
        backing.set(Data("not-a-uuid".utf8), for: InstallIDStore.key)
        XCTAssertTrue(InstallIDStore.isValid(InstallIDStore(backing: backing).current()))
        XCTAssertFalse(InstallIDStore.isValid("6F9619FF-8B86-D011-B42D-00C04FC964FF"), "Version 1 UUIDs are rejected")
    }
}

final class DestinationTests: XCTestCase {
    func testCarrierFollowUpCopiesOnlyTheSenderAndPreservesTheSendTime() throws {
        var evidence = report(kind: "text", body: "Call 800-555-0100 for details.")
        evidence.address = "(843) 555-0182"
        XCTAssertEqual(Destination.carrierSender(for: evidence), "+18435550182")
        evidence.address = "12345"
        XCTAssertEqual(Destination.carrierSender(for: evidence), "12345")
        evidence.address = "unknown"
        XCTAssertNil(Destination.carrierSender(for: evidence))

        evidence.destinationsSent = [Destination.carrier7726.rawValue]
        let previous = try JSONDecoder.iso.decode(JunkReport.self, from: JSONEncoder.iso.encode(evidence))
        XCTAssertNil(previous.carrierReportSentAt)
        let sent = Date(timeIntervalSince1970: 1_800_000_000)
        evidence.carrierReportSentAt = sent
        let restored = try JSONDecoder.iso.decode(JunkReport.self, from: JSONEncoder.iso.encode(evidence))
        XCTAssertEqual(restored.carrierReportSentAt, sent)
        XCTAssertEqual(restored.destinationsSent, [Destination.carrier7726.rawValue])
    }

    func testHiddenFiledEvidenceSurvivesVaultRoundTrip() throws {
        let draft = report(kind: "call", body: "")
        XCTAssertFalse(draft.retainsSubmission)
        var filed = report(kind: "call", body: "")
        filed.destinationsSent = ["fcc"]
        filed.hiddenFromLog = true
        var vault = Vault()
        vault.reports = [draft, filed]
        let restored = try JSONDecoder.iso.decode(Vault.self, from: JSONEncoder.iso.encode(vault))
        XCTAssertEqual(restored.visibleReports.map(\.id), [draft.id])
        XCTAssertEqual(restored.reports.last?.destinationsSent, ["fcc"])
        XCTAssertTrue(restored.reports.last?.retainsSubmission == true)
    }

    func testComplaintIncludesOnlyCorroboratedCommunityCount() {
        let evidence = report(kind: "call", body: "")
        var lookup = CommunityClient.Lookup(address: evidence.address, reports: 3, distinctReporters: 1, blocked: false)
        XCTAssertNil(lookup.corroboration)
        lookup.distinctReporters = 2
        let summary = lookup.corroboration
        let packet = ComplaintText.packet(report: evidence, profile: Profile(), sameSender: 1, communitySummary: summary)
        XCTAssertTrue(packet.contains("3 reports about this sender across 2 distinct app installations"))
        XCTAssertEqual(TelemetryPolicy.sanitize(name: "agency_filing_recorded", props: [
            "destination": "fcc", "receipt": "agency_confirmed", "address": evidence.address,
        ])?.props, ["destination": "fcc", "receipt": "agency_confirmed"])
    }

    func testAgencyRoutesAndFTCFieldsRespectKnownEvidence() {
        var profile = Profile()
        profile.phone = "8435550142"
        profile.email = "sample@example.com"
        profile.state = " sc "
        profile.zip = " 29410 "
        var evidence = report(kind: "call", body: "")
        evidence.address = "+14705550145"
        let draft = FCCDraft(profile: profile, report: evidence, description: "")
        let dnc = AgencyFilingKind.ftcUnwantedCall
        let fields = dnc.prefillArguments(draft)["fields"] as? [String: String]
        XCTAssertEqual(fields?["#PhoneTextBox"], "843-555-0142")
        XCTAssertEqual(fields?["#CallerPhoneNumberTextBox"], "470-555-0145")
        XCTAssertEqual(fields?["#StateDropDownList"], "SC")
        XCTAssertNil(fields?["#DateOfCallTextBox"])
        XCTAssertNil(fields?["#PrerecordMessageYESRadioButton"])
        XCTAssertTrue(dnc.trusts(dnc.url))
        XCTAssertFalse(dnc.trusts(AgencyFilingKind.ftcFraud.url))
        let fraudFields = AgencyFilingKind.ftcFraud.prefillArguments(draft)["fields"] as? [String: String]
        XCTAssertEqual(fraudFields?["#rayemail"], "sample@example.com")
        XCTAssertEqual(fraudFields?["#rcphone"], "470-555-0145")
        XCTAssertEqual(fraudFields?["#rdcontact"], "Phone Call")
        XCTAssertEqual(fraudFields?["#raycountry"], "UNITED STATES")
        XCTAssertEqual(fraudFields?["#raystate"], "South Carolina")
        XCTAssertEqual(fraudFields?["#USZipCode"], "29410")
        XCTAssertNil(fraudFields?["#rayotherState"])

        profile.state = "Ontario"
        let internationalDraft = FCCDraft(profile: profile, report: evidence, description: "")
        let international = AgencyFilingKind.ftcFraud.prefillArguments(internationalDraft)["fields"] as? [String: String]
        XCTAssertNil(international?["#raycountry"])
        XCTAssertNil(international?["#raystate"])
        XCTAssertEqual(international?["#rayotherState"], "Ontario")
        XCTAssertEqual(Destination.ftc.action(for: evidence), .ftcForm)
    }

    func testAgencyAttemptAndReportedReceiptAreDistinctFromConfirmedReceipt() throws {
        var item = report(kind: "call", body: "")
        item.destinationsAwaitingReceipt = ["ftc"]
        item.destinationsReportedFiled = ["fcc"]
        let restored = try JSONDecoder.iso.decode(JunkReport.self, from: JSONEncoder.iso.encode(item))
        XCTAssertEqual(restored.destinationsAwaitingReceipt, ["ftc"])
        XCTAssertEqual(restored.destinationsReportedFiled, ["fcc"])
        XCTAssertTrue(restored.destinationsSent.isEmpty)
    }
    func testLegacyDoneDoesNotBecomeASubmission() throws {
        let original = report(kind: "call", body: "")
        let data = try JSONEncoder.iso.encode(original)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "destinationsSent")
        legacy["destinationsDone"] = ["fcc", "ftc"]
        let decoded = try JSONDecoder.iso.decode(JunkReport.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertTrue(decoded.destinationsSent.isEmpty)

        var confirmed = decoded
        confirmed.destinationsSent = ["fcc"]
        let restored = try JSONDecoder.iso.decode(JunkReport.self, from: JSONEncoder.iso.encode(confirmed))
        XCTAssertEqual(restored.destinationsSent, ["fcc"])
    }

    func testFCCDraftUsesProfileAndEvidenceWithoutAttesting() {
        var profile = Profile()
        profile.email = "reporter@example.com"
        profile.state = "SC"
        profile.phone = "+1 (843) 555-0142"
        var evidence = report(kind: "call", body: "")
        evidence.address = "+14705550145"
        let draft = FCCDraft(profile: profile, report: evidence, description: "User review required.")

        XCTAssertEqual(draft.fields["request[anonymous_requester_email]"], profile.email)
        XCTAssertEqual(draft.fields["request[custom_fields][22625614]"], "843-555-0142")
        XCTAssertEqual(draft.callerID, "470-555-0145")
        XCTAssertEqual(draft.choices["22540114"], "South Carolina")
        XCTAssertEqual(draft.choices["22636844"], "No")
        XCTAssertNil(draft.choices["22625624"])
        XCTAssertNil(draft.fields["request[custom_fields][22625624]"])
        XCTAssertEqual(Destination.fcc.action(for: evidence), .fccForm)
        XCTAssertTrue(FCCDraft.trusts(FCCDraft.url))
        XCTAssertFalse(FCCDraft.trusts(URL(string: "https://consumercomplaints.fcc.gov.example.com")))
    }

    func testFCCDraftPutsInternationalCallerIDInAdditionalInformation() {
        var evidence = report(kind: "call", body: "")
        evidence.address = "+3584012345"
        evidence.note = "Voicemail left"
        let draft = FCCDraft(profile: Profile(), report: evidence, description: "Unwanted call")

        XCTAssertEqual(draft.callerID, "")
        XCTAssertEqual(draft.additionalInformation, "Voicemail left\nCaller ID: +3584012345")
    }

    func testStateComplaintRoutesUseSavedJurisdictionAndFallBackToDirectory() {
        let southCarolina = StateComplaintRoute(state: " sc ")
        XCTAssertEqual(southCarolina.name, "South Carolina")
        XCTAssertEqual(southCarolina.url.absoluteString, "https://applications.sc.gov/DCAComplaintSystem/Login/ConsumerLogin.aspx")
        XCTAssertTrue(southCarolina.requiresSouthCarolinaAccount)
        XCTAssertEqual(StateComplaintRoute(state: "south carolina").url, southCarolina.url)

        let washington = StateComplaintRoute(state: "Washington")
        XCTAssertEqual(washington.name, "Washington")
        XCTAssertEqual(washington.url.host, "www.atg.wa.gov")
        XCTAssertFalse(washington.requiresSouthCarolinaAccount)

        for state in ["", "unknown"] {
            let fallback = StateComplaintRoute(state: state)
            XCTAssertNil(fallback.name)
            XCTAssertEqual(fallback.url, StateComplaintRoute.directoryURL)
        }
        XCTAssertEqual(Destination.stateAG.action(for: report(kind: "call", body: "")), .stateComplaint)
    }

    func testApplicabilityPerKind() {
        let call = report(kind: "call", body: "Car warranty")
        let plainText = report(kind: "text", body: "Your prize is waiting, reply YES")
        let linkText = report(kind: "text", body: "USPS: update your address at https://bad.example/track")
        let email = report(kind: "email", body: "Verify your account")

        XCTAssertEqual(applicable(call), [.community, .fcc, .ftc, .stateAG])
        XCTAssertEqual(applicable(plainText), [.community, .fcc, .ftc, .carrier7726, .stateAG])
        XCTAssertEqual(applicable(linkText), [.community, .fcc, .ftc, .carrier7726, .apwg, .stateAG])
        XCTAssertEqual(applicable(email), [.community, .ftc, .apwg])
    }

    func testGuidedDestinationsStartOnAndSharingRequiresOptIn() throws {
        var settings = CommunitySettings()
        XCTAssertTrue(Destination.allCases.filter { $0 != .community }.allSatisfy(settings.isEnabled))
        XCTAssertFalse(settings.communityEnabled)
        XCTAssertFalse(settings.shareUsage)
        XCTAssertFalse(settings.blockCommunityNumbers)
        XCTAssertTrue(settings.identifySuspectedSpam)

        settings.set(.ftc, enabled: false)
        settings.set(.community, enabled: true)
        settings.shareUsage = true
        let backing = MemoryBacking()
        SettingsStore.save(settings, backing: backing)
        let loaded = SettingsStore.load(backing: backing)
        XCTAssertFalse(loaded.isEnabled(.ftc))
        XCTAssertTrue(loaded.isEnabled(.fcc))
        XCTAssertTrue(loaded.communityEnabled)
        XCTAssertTrue(loaded.shareUsage)
        let legacy = try JSONDecoder().decode(CommunitySettings.self, from: Data(#"{"shareUsage":true}"#.utf8))
        XCTAssertFalse(legacy.shareUsage)
        XCTAssertFalse(legacy.communityEnabled)
    }

    func testPersonalBlocksPersistAndAlwaysAllowOverridesThem() throws {
        let number: Int64 = 18435550181
        let legacy = try JSONDecoder().decode(CommunitySettings.self, from: Data("{}".utf8))
        XCTAssertTrue(legacy.personallyBlockedCallNumbers.isEmpty)

        var settings = CommunitySettings()
        settings.personallyBlockedCallNumbers.insert(number)
        settings.allowedCallNumbers.insert(number)
        let backing = MemoryBacking()
        SettingsStore.save(settings, backing: backing)
        let loaded = SettingsStore.load(backing: backing)
        XCTAssertEqual(loaded.personallyBlockedCallNumbers, [number])
        let lists = BlocklistBuilder.screening(
            local: Array(loaded.personallyBlockedCallNumbers),
            community: [], suspected: [number], allowed: loaded.allowedCallNumbers
        )
        XCTAssertTrue(lists.blocked.isEmpty)
        XCTAssertTrue(lists.identified.isEmpty)
    }

    func testLegacyProtectionPreferencesKeepTheirPreviousDefaults() throws {
        let legacy = try JSONDecoder().decode(CommunitySettings.self, from: Data("{}".utf8))
        XCTAssertTrue(legacy.blockCommunityNumbers)
        XCTAssertFalse(legacy.identifySuspectedSpam)
    }

    func testGuidedListHonorsTogglesTextCapabilityAndSkipsAutomatic() {
        var settings = CommunitySettings()
        settings.set(.fcc, enabled: false)
        let text = report(kind: "text", body: "Click https://bad.example now")

        let withSMS = Destination.guided(for: text, settings: settings, canSendText: true)
        XCTAssertEqual(withSMS, [.ftc, .carrier7726, .apwg, .stateAG])

        let withoutSMS = Destination.guided(for: text, settings: settings, canSendText: false)
        XCTAssertFalse(withoutSMS.contains(.carrier7726))
        XCTAssertFalse(Destination.visible(canSendText: false).contains(.carrier7726))
    }

    func testActionsPointAtTheRightPlaces() {
        XCTAssertEqual(Destination.apwg.action(for: report(kind: "email", body: "")), .email(recipient: "reportphishing@apwg.org"))
        XCTAssertEqual(Destination.apwg.action(for: report(kind: "text", body: "https://x.example")), .open(URL(string: "https://apwg.org/sms")!))
        XCTAssertEqual(Destination.carrier7726.action(for: report(kind: "text", body: "")), .textMessage(recipient: "7726"))
        XCTAssertEqual(Destination.community.action(for: report(kind: "call", body: "")), .automatic)
    }

    private func applicable(_ report: JunkReport) -> [Destination] {
        Destination.allCases.filter { $0.applies(to: report) }
    }
}

final class SubmissionQueueTests: XCTestCase {
    func testQueuePersistsAcrossInstances() throws {
        var item = report(kind: "call", body: "warranty")
        item.prepareSharing(enabled: true)
        item.recordFailure(retryable: true)
        item.prepareSharing(enabled: true)
        let reopened = try JSONDecoder.iso.decode(JunkReport.self, from: JSONEncoder.iso.encode(item))
        XCTAssertEqual(reopened.sharingAttempts, 1)
        XCTAssertEqual(reopened.community, .waiting)
        XCTAssertFalse(reopened.canShare)
        XCTAssertEqual(reopened.id, item.id)
        XCTAssertEqual(reopened.body, item.body)
        var vault = Vault()
        vault.reports = [reopened]
        JunkStore.useMemory(vault)
        defer { JunkStore.useMemory(Vault()) }
        JunkStore.stopPendingShares()
        let stopped = try XCTUnwrap(JunkStore.report(id: item.id))
        XCTAssertEqual(stopped.sharingReason, .sharingTurnedOff)
        XCTAssertNil(stopped.sharingAttempts)
        XCTAssertTrue(stopped.canShare)
    }

    func testItemIsDroppedAfterMaxAttempts() {
        var item = report(kind: "call")
        item.prepareSharing(enabled: true)
        for _ in 1..<20 { item.recordFailure(retryable: true) }
        XCTAssertEqual(item.community, .waiting)
        item.recordFailure(retryable: true)
        XCTAssertEqual(item.sharingReason, .retryExpired)
        XCTAssertEqual(item.community, .notShared)
        item.prepareSharing(enabled: true)
        item.recordFailure(retryable: false)
        XCTAssertEqual(item.sharingReason, .rejected)
    }

    func testReportRequestUsesHTTPSAndContractPaths() throws {
        let client = CommunityClient(demo: false)
        let lookup = try client.makeRequest("GET", path: "/v1/lookup", query: [URLQueryItem(name: "address", value: "+18435550100")])
        XCTAssertEqual(lookup.url?.absoluteString, "https://junk.sitekings.net/v1/lookup?address=%2B18435550100")
        let delete = try client.makeRequest("DELETE", path: "/v1/installs/abc")
        XCTAssertEqual(delete.httpMethod, "DELETE")
        XCTAssertEqual(delete.url?.path, "/v1/installs/abc")
    }
}

final class BlocklistMergeTests: XCTestCase {
    func testMergeSortsDedupesAndDropsShortNumbers() {
        let merged = BlocklistBuilder.merge(
            [18435550199, 12125550100, 911, 18435550199],
            [18005550000, 12125550100, 988, 7726, 999_999_999]
        )
        XCTAssertEqual(merged, [12125550100, 18005550000, 18435550199])
        XCTAssertEqual(merged, merged.sorted())
    }

    func testScreeningSeparatesLabelsFromBlocksAndAlwaysAllowsTrustedNumbers() {
        let trusted: Int64 = 1_843_555_0180
        let blocked: Int64 = 1_843_555_0181
        let suspected: Int64 = 1_843_555_0182
        let lists = BlocklistBuilder.screening(local: [trusted], community: [blocked, trusted],
                                               suspected: [suspected, blocked, trusted, 911], allowed: [trusted])
        XCTAssertEqual(lists.blocked, [blocked])
        XCTAssertEqual(lists.identified, [suspected])
    }

    func testCommunityListMergesWithOwnCallReports() {
        let reports = [
            report(kind: "call", address: "(843) 555-0199"),
            report(kind: "text", address: "+12125550111"),
        ]
        let numbers = BlocklistBuilder.numbers(local: reports, remote: ["+18005550000", "+18435550199", "911", "+1 988"])
        XCTAssertEqual(numbers, [18005550000, 18435550199])
    }

    func testCoverageCountsOverlappingSourcesAndRangesOnlyOnce() {
        let local: Int64 = 18435550100
        let personal: Int64 = 18435550101
        let label: Int64 = 12125550102
        let allowed: Int64 = 18435550103
        let lists = BlocklistBuilder.screening(
            local: [local, personal], community: [local], suspected: [local, personal, label],
            allowed: [allowed], prefixes: [BlockedPrefixes.prefix(of: local)]
        )
        XCTAssertEqual(lists.blocked, [local, personal])
        XCTAssertEqual(lists.identified, [label])

        let rangeCount = BlockedPrefixes.addedCount(
            [BlockedPrefixes.prefix(of: local)], blocked: lists.blocked, allowed: [allowed]
        )
        XCTAssertEqual(lists.blocked.count + rangeCount + lists.identified.count, 10_000)
    }

    func testShortPlusNumbersAreNotBlockable() {
        XCTAssertNil(BlocklistBuilder.phoneNumber(from: "+44123456"))
        XCTAssertEqual(BlocklistBuilder.phoneNumber(from: "+442071234567"), 442071234567)
    }

    func testCommunityCacheIsStaleAfterSixHours() {
        let now = Date()
        XCTAssertTrue(CommunityBlocklistCache.empty.isStale(now: now))
        XCTAssertFalse(CommunityBlocklistCache(numbers: [], fetchedAt: now.addingTimeInterval(-5 * 3600)).isStale(now: now))
        XCTAssertTrue(CommunityBlocklistCache(numbers: [], fetchedAt: now.addingTimeInterval(-6 * 3600)).isStale(now: now))
    }
}

final class TelemetryPolicyTests: XCTestCase {
    func testUnknownEventNamesAreDropped() {
        XCTAssertNil(TelemetryPolicy.sanitize(name: "screen_view", props: [:]))
        XCTAssertNil(TelemetryPolicy.sanitize(name: "report_body", props: ["kind": "call"]))
        for name in TelemetryPolicy.allowedNames {
            XCTAssertNotNil(TelemetryPolicy.sanitize(name: name, props: [:]), name)
        }
    }

    func testPropsAreFilteredToSafeAllowlistedValues() throws {
        let event = try XCTUnwrap(TelemetryPolicy.sanitize(name: "report_saved", props: [
            "kind": "call",
            "source": "share",
            "address": "+18435550100",
            "body": "free cruise",
            "name": "Alex",
            "result": "+1 843 555 0100",
            "area": "user@example.com",
            "destination": String(repeating: "x", count: 100),
        ]))
        XCTAssertEqual(event.props["kind"], "call")
        XCTAssertEqual(event.props["source"], "share")
        XCTAssertNil(event.props["address"])
        XCTAssertNil(event.props["body"])
        XCTAssertNil(event.props["name"])
        XCTAssertNil(event.props["result"], "Values that look like phone numbers are dropped")
        XCTAssertNil(event.props["area"], "Values that look like emails are dropped")
        XCTAssertEqual(event.props["destination"]?.count, TelemetryPolicy.maxValueLength)
        XCTAssertLessThanOrEqual(event.props.count, TelemetryPolicy.maxProps)
    }

    func testTimestampsAreRoundedToTheMinute() throws {
        let event = try XCTUnwrap(TelemetryPolicy.sanitize(name: "app_open", props: [:], at: Date(timeIntervalSince1970: 1_764_100_037)))
        XCTAssertEqual(event.at, "2025-11-25T19:47:00Z")
    }

    func testCountBuckets() {
        XCTAssertEqual(TelemetryPolicy.countBucket(0), "0")
        XCTAssertEqual(TelemetryPolicy.countBucket(42), "1-99")
        XCTAssertEqual(TelemetryPolicy.countBucket(1248), "1k-10k")
        XCTAssertEqual(TelemetryPolicy.countBucket(50_000), "10k+")
    }

    func testDisabledTelemetryRecordsNothing() async {
        let backing = MemoryBacking()
        var settings = CommunitySettings()
        settings.shareUsage = false
        SettingsStore.save(settings, backing: backing)
        let telemetry = Telemetry(client: CommunityClient(demo: true), backing: backing)
        await telemetry.record("app_open")
        let count = await telemetry.buffer.count
        XCTAssertEqual(count, 0)
    }
}

private func report(kind: String, body: String = "", address: String = "+18435550100") -> JunkReport {
    JunkReport(
        id: UUID(), remoteID: nil, createdAt: Date(), kind: kind,
        address: address, body: body, note: "", status: "new",
        confirmation: "", source: "test"
    )
}

final class BlocklistStorageTests: XCTestCase {
    func testLegacyResponsesAndCacheCannotSupplyCommunityBlocks() throws {
        let data = Data(#"{"generatedAt":1,"threshold":3,"count":1,"numbers":["+18435550180"]}"#.utf8)
        let old = try JSONDecoder().decode(CommunityClient.Blocklist.self, from: data)
        XCTAssertNil(old.confirmedNumbers)
        var reviewed = old
        reviewed.policy = "confirmed"
        XCTAssertEqual(reviewed.confirmedNumbers, old.numbers)

        let backing = MemoryBacking()
        backing.set(NumberListCodec.encode([18435550180], date: Date()), for: "community-blocklist.v1")
        XCTAssertEqual(CommunityBlocklistStore.load(backing: backing), .empty)
    }

    func testNumberListRoundTripsThroughSharedBacking() throws {
        let backing = MemoryBacking()
        let when = Date(timeIntervalSince1970: 1_795_000_000)
        let saved = try BlocklistStore.save(numbers: [18435550199, 911, 18005550000, 18435550199], at: when, backing: backing)
        XCTAssertEqual(saved.numbers, [18005550000, 18435550199])
        let loaded = BlocklistStore.load(backing: backing)
        XCTAssertEqual(loaded.numbers, [18005550000, 18435550199])
        XCTAssertEqual(loaded.updatedAt, when)
    }

    func testCommunityCacheRoundTripsAndEmptyIsStale() {
        let backing = MemoryBacking()
        XCTAssertTrue(CommunityBlocklistStore.load(backing: backing).isStale())
        let cache = CommunityBlocklistCache(numbers: [18435551234], fetchedAt: Date(timeIntervalSince1970: 1_795_000_000))
        CommunityBlocklistStore.save(cache, backing: backing)
        XCTAssertEqual(CommunityBlocklistStore.load(backing: backing), cache)
    }

    func testCorruptDataLoadsEmpty() {
        let backing = MemoryBacking()
        backing.set(Data([1, 2, 3]), for: BlocklistStore.key)
        XCTAssertEqual(BlocklistStore.load(backing: backing), .empty)
    }
}

final class ReportConsentTests: XCTestCase {
    func testTurningOnSharingDoesNotSendHistoryAndReviewOnlySendsSelectedReport() async throws {
        let backing = MemoryBacking()
        var vault = Vault()
        let first = report(kind: "call")
        let second = report(kind: "call", address: "+18435550101")
        var shared = report(kind: "call")
        shared.community = .shared
        shared.remoteID = 42
        vault.reports = [first, second, shared]
        JunkStore.useMemory(vault)
        defer { JunkStore.useMemory(Vault()) }
        let sender = CommunitySubmitter(client: CommunityClient(demo: true), backing: backing)
        _ = await sender.shareReviewed(first)
        XCTAssertEqual(JunkStore.report(id: first.id)?.community, .notShared)
        var settings = CommunitySettings()
        settings.shareCommunityReports = true
        SettingsStore.save(settings, backing: backing)
        await sender.reportSaved(first)
        await sender.drain()
        XCTAssertEqual(JunkStore.load().reports, vault.reports)
        var changed = first
        changed.body = "Different from the preview"
        _ = await sender.shareReviewed(changed)
        XCTAssertEqual(JunkStore.report(id: first.id)?.community, .notShared)
        async let a = sender.shareReviewed(first)
        async let b = sender.shareReviewed(first)
        _ = await (a, b)
        XCTAssertEqual(JunkStore.report(id: first.id)?.community, .shared)
        XCTAssertEqual(JunkStore.report(id: second.id)?.community, .notShared)
        XCTAssertEqual(JunkStore.report(id: shared.id)?.remoteID, 42)
        XCTAssertFalse(try XCTUnwrap(JunkStore.report(id: first.id)).canShare)
    }

    func testEraseLocalDataClearsVaultAndIdentifiersWithoutCallingServer() async throws {
        let backing = MemoryBacking()
        // The client has networking enabled and a URLProtocol that rejects every outbound request.
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RejectEraseRequest.self]
        let client = CommunityClient(demo: false, session: URLSession(configuration: config))
        let telemetry = Telemetry(client: client, backing: backing)
        let sender = CommunitySubmitter(client: client, backing: backing)
        let dataKeys = [InstallIDStore.key, InstallIDStore.devicePresenceKey, SettingsStore.key,
                        BlocklistStore.key, "community-blocklist.v1", CommunityBlocklistStore.key,
                        ScreeningLabelsStore.sourceKey, ScreeningLabelsStore.directoryKey,
                        MessageFilterSettings.key, "submission_queue"]
        for key in dataKeys { backing.set(Data([1]), for: key) }
        var settings = CommunitySettings()
        settings.shareCommunityReports = true
        settings.shareUsage = true
        SettingsStore.save(settings, backing: backing)
        await telemetry.record("app_open")

        var vault = Vault()
        vault.profile.first = "Example"
        var pending = report(kind: "call")
        pending.prepareSharing(enabled: true)
        vault.reports = [pending]
        JunkStore.useMemory(vault)
        defer { JunkStore.useMemory(Vault()) }

        try await sender.eraseLocalData(telemetry: telemetry)

        XCTAssertTrue(JunkStore.load().reports.isEmpty)
        XCTAssertEqual(JunkStore.load().profile, Profile())
        let events = await telemetry.buffer
        XCTAssertTrue(events.isEmpty)
        for key in dataKeys { XCTAssertNil(backing.data(for: key), key) }
        XCTAssertEqual(SettingsStore.load(backing: backing), CommunitySettings())
    }

    func testEraseLeavesLocalDataWhileTelemetryIsBusy() async throws {
        let backing = MemoryBacking()
        let telemetry = Telemetry(client: CommunityClient(demo: true), backing: backing)
        let sender = CommunitySubmitter(client: CommunityClient(demo: true), backing: backing)
        let install = InstallIDStore(backing: backing).current()
        var vault = Vault()
        vault.reports = [report(kind: "call")]
        JunkStore.useMemory(vault)
        defer { JunkStore.useMemory(Vault()) }

        try await telemetry.suspendForDataChange()
        do {
            try await sender.eraseLocalData(telemetry: telemetry)
            XCTFail("Concurrent erase must be rejected")
        } catch LocalEraseError.inProgress {
            XCTAssertEqual(JunkStore.load().reports, vault.reports)
            XCTAssertEqual(InstallIDStore(backing: backing).existing(), install)
        }
        await telemetry.resumeAfterDataChange(discard: false)
    }

    func testFailedRemoteResetKeepsBufferedTelemetryAndInstallID() async throws {
        let backing = MemoryBacking()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FailedResetRequest.self]
        let client = CommunityClient(demo: false, session: URLSession(configuration: config))
        let telemetry = Telemetry(client: client, backing: backing)
        let sender = CommunitySubmitter(client: client, backing: backing)
        let store = InstallIDStore(backing: backing)
        let id = store.current()
        var settings = CommunitySettings()
        settings.shareUsage = true
        SettingsStore.save(settings, backing: backing)
        await telemetry.record("app_open")

        do {
            try await sender.resetReports(telemetry: telemetry)
            XCTFail("Offline reset must fail")
        } catch CommunityClient.Failure.offline {
            XCTAssertEqual(store.existing(), id)
            await telemetry.record("app_open")
            let events = await telemetry.buffer
            XCTAssertEqual(events.map(\.name), ["app_open", "app_open"])
        }
    }

    private final class FailedResetRequest: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            XCTAssertEqual(request.httpMethod, "DELETE")
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        }
        override func stopLoading() {}
    }

    private final class RejectEraseRequest: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            XCTFail("Local erase must not make a server request")
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
        }
        override func stopLoading() {}
    }

    func testActivationPurgesRetiredQueueAndDrainsOnlyConsentedReports() async throws {
        let backing = MemoryBacking()
        backing.set(Data("retired copy of report evidence".utf8), for: "submission_queue")
        var settings = CommunitySettings()
        settings.shareCommunityReports = true
        SettingsStore.save(settings, backing: backing)

        var legacy = report(kind: "call")
        legacy.community = .waiting
        legacy = try JSONDecoder.iso.decode(JunkReport.self, from: JSONEncoder.iso.encode(legacy))
        var pending = report(kind: "call", address: "+18435550101")
        pending.source = "share"
        pending.prepareSharing(enabled: true)
        var vault = Vault()
        vault.reports = [legacy, pending]
        JunkStore.useMemory(vault)
        defer { JunkStore.useMemory(Vault()) }

        let sender = CommunitySubmitter(client: CommunityClient(demo: true), backing: backing)
        await sender.drain()

        XCTAssertNil(backing.data(for: "submission_queue"))
        XCTAssertEqual(JunkStore.report(id: legacy.id)?.community, .notShared)
        XCTAssertTrue(try XCTUnwrap(JunkStore.report(id: legacy.id)).offerReview)
        XCTAssertEqual(JunkStore.report(id: pending.id)?.community, .shared)
    }

    func testResetStopsPendingSharesAndClearsReceipts() async throws {
        let backing = MemoryBacking()
        backing.set(Data("retired copy of report evidence".utf8), for: "submission_queue")
        let store = InstallIDStore(backing: backing)
        let before = store.current()
        var pending = report(kind: "call")
        pending.prepareSharing(enabled: true)
        var shared = report(kind: "text")
        shared.community = .shared
        shared.remoteID = 13
        var vault = Vault()
        vault.reports = [pending, shared]
        JunkStore.useMemory(vault)
        defer { JunkStore.useMemory(Vault()) }
        let sender = CommunitySubmitter(client: CommunityClient(demo: true), backing: backing)
        try await sender.resetReports()
        XCTAssertNil(backing.data(for: "submission_queue"))
        await sender.drain()
        XCTAssertNotEqual(before, store.current())
        XCTAssertEqual(JunkStore.load().reports.count, 2)
        for item in JunkStore.load().reports {
            XCTAssertEqual(item.sharingReason, .reset)
            XCTAssertNil(item.remoteID)
            XCTAssertNil(item.sharingAttempts)
            XCTAssertEqual(item.community, .notShared)
        }
    }

    func testMissingSenderHiddenAndOldUnverifiedQueueAreNotSent() throws {
        for address in ["", "unknown", "911", " ", "bad"] {
            XCTAssertFalse(report(kind: "call", address: address).canShare)
        }
        var item = report(kind: "call")
        item.hiddenFromLog = true
        XCTAssertFalse(item.canShare)
        item.hiddenFromLog = false
        item.community = .waiting
        let legacy = try JSONDecoder.iso.decode(JunkReport.self, from: JSONEncoder.iso.encode(item))
        XCTAssertEqual(legacy.community, .notShared)
        XCTAssertTrue(legacy.canShare)
    }

    func testRangeAndOverrideCannotAlsoCountAsWarnings() {
        let lists = BlocklistBuilder.screening(local: [12125550101], community: [],
            suspected: [18435550100, 12125550100, 12125550101, 12125550102],
            allowed: [12125550100], prefixes: [1843555])
        XCTAssertEqual(lists.identified, [12125550102])
    }

    func testCheckUsesOnlyCurrentLabelsAndAlwaysAllowWins() {
        let number: Int64 = 18435550100
        let backing = MemoryBacking()
        var settings = CommunitySettings()
        let now = Date(timeIntervalSinceReferenceDate: 800000000.0000001)
        func check() -> CallDecision {
            BlocklistBuilder.decision(for: number, reports: [], settings: settings, backing: backing, now: now)
        }
        XCTAssertEqual(check(), .unavailable)
        ScreeningLabelsStore.save(ScreeningLabelsStore.sourceKey, numbers: [number], expiresAt: now, backing: backing)
        XCTAssertEqual(check(), .unavailable)
        ScreeningLabelsStore.save(ScreeningLabelsStore.sourceKey, numbers: [number], expiresAt: now.addingTimeInterval(60), backing: backing)
        XCTAssertEqual(check(), .suspected)
        settings.blockedPrefixes.insert(number / 10000)
        XCTAssertEqual(check(), .range)
        settings.personallyBlockedCallNumbers.insert(number)
        XCTAssertEqual(check(), .personal)
        settings.allowedCallNumbers.insert(number)
        XCTAssertEqual(check(), .allowed)
    }
}

final class CommunityConfirmedTests: XCTestCase {
    private func decode(_ json: String) throws -> CommunityClient.Lookup {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(CommunityClient.Lookup.self, from: Data(json.utf8))
    }

    func testLookupDecodesBlockedAndBadgeFollowsIt() throws {
        let blocked = try decode(#"{"address":"+18435551234","reports":10,"distinct_reporters":4,"blocked":true}"#)
        XCTAssertTrue(blocked.blocked)
        XCTAssertEqual(communityConfirmedBadge(lookup: blocked), "Community-confirmed")

        let notBlocked = try decode(#"{"address":"+18435555234","reports":10,"distinct_reporters":4,"blocked":false}"#)
        XCTAssertNil(communityConfirmedBadge(lookup: notBlocked))
        XCTAssertNil(communityConfirmedBadge(lookup: nil))
    }
}
