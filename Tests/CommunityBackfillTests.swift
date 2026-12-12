import XCTest
@testable import ReportTheJunk

final class CommunityBackfillTests: XCTestCase {
    func testUnverifiedHistoryDoesNotEnterTheRetryQueueOnUpgrade() async throws {
        let raw = #"{"id":"E6F4CE13-6DC9-4930-B797-1BFEE0942073","kind":"call","address":"+12125550100","createdAt":"2026-12-01T12:00:00Z","community":"waiting"}"#
        let old = try JSONDecoder.iso.decode(JunkReport.self, from: Data(raw.utf8))
        var vault = Vault()
        vault.reports = [old]
        JunkStore.useMemory(vault)
        defer { JunkStore.useMemory(Vault()) }
        let backing = MemoryBacking()
        var settings = CommunitySettings()
        settings.shareCommunityReports = true
        SettingsStore.save(settings, backing: backing)
        let sender = CommunitySubmitter(client: CommunityClient(demo: true), backing: backing)
        await sender.drain()
        let pendingReview = try XCTUnwrap(JunkStore.report(id: old.id))
        XCTAssertTrue(pendingReview.offerReview)
        XCTAssertNil(pendingReview.remoteID)
        let status = await sender.shareReviewed(pendingReview)
        XCTAssertEqual(status, .shared)
    }
}
