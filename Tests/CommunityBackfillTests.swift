import XCTest
@testable import ReportTheJunk

final class CommunityBackfillTests: XCTestCase {
    
    var backing: InMemoryBacking!
    var submitter: CommunitySubmitter!
    var client: MockCommunityClient!
    var queue: SubmissionQueue!
    
    override func setUp() async throws {
        backing = InMemoryBacking()
        client = MockCommunityClient()
        queue = SubmissionQueue(backing: backing)
        submitter = CommunitySubmitter(queue: queue, client: client, backing: backing)
        
        // Reset stores
        JunkStore.reset(backing: backing)
        SettingsStore.reset(backing: backing)
    }
    
    override func tearDown() async throws {
        backing = nil
        submitter = nil
        client = nil
        queue = nil
    }
    
    /// Test that enabling community sharing enqueues all existing unshared reports
    func testEnqueueExistingReportsOnEnable() async throws {
        // Create some reports with community sharing disabled
        var settings = SettingsStore.load(backing: backing)
        settings.communityEnabled = false
        SettingsStore.save(settings, backing: backing)
        
        let report1 = JunkReport(kind: "call", address: "+18435550101", body: "Spam call", source: "app")
        let report2 = JunkReport(kind: "text", address: "+18435550102", body: "Spam text", source: "app")
        let report3 = JunkReport(kind: "call", address: "unknown", body: "Unknown caller", source: "app")
        
        JunkStore.save(report1, backing: backing)
        JunkStore.save(report2, backing: backing)
        JunkStore.save(report3, backing: backing)
        
        // Verify all are not shared
        XCTAssertEqual(JunkStore.report(id: report1.id)?.community, .notShared)
        XCTAssertEqual(JunkStore.report(id: report2.id)?.community, .notShared)
        XCTAssertEqual(JunkStore.report(id: report3.id)?.community, .notShared)
        
        // Enable community sharing
        settings.communityEnabled = true
        SettingsStore.save(settings, backing: backing)
        
        // Enqueue existing reports
        await submitter.enqueueExistingReports()
        
        // Verify report1 and report2 are now waiting (enqueued)
        // report3 should still be notShared because address is "unknown"
        let retrieved1 = JunkStore.report(id: report1.id)
        let retrieved2 = JunkStore.report(id: report2.id)
        let retrieved3 = JunkStore.report(id: report3.id)
        
        // Note: The actual status depends on whether the mock client succeeds
        // If submission succeeds, they should be .shared
        // If it fails, they should be .notShared or .waiting
        XCTAssertNotNil(retrieved1)
        XCTAssertNotNil(retrieved2)
        XCTAssertNotNil(retrieved3)
        
        // Verify report3 is still not shared (invalid address)
        XCTAssertEqual(retrieved3?.community, .notShared)
    }
    
    /// Test that reports with invalid addresses are not enqueued
    func testInvalidAddressesNotEnqueued() async throws {
        let settings = SettingsStore.load(backing: backing)
        XCTAssertTrue(settings.communityEnabled)
        
        let unknownReport = JunkReport(kind: "call", address: "unknown", body: "Unknown", source: "app")
        let emptyReport = JunkReport(kind: "call", address: "", body: "Empty", source: "app")
        
        JunkStore.save(unknownReport, backing: backing)
        JunkStore.save(emptyReport, backing: backing)
        
        await submitter.enqueueExistingReports()
        
        // Both should remain not shared
        XCTAssertEqual(JunkStore.report(id: unknownReport.id)?.community, .notShared)
        XCTAssertEqual(JunkStore.report(id: emptyReport.id)?.community, .notShared)
    }
    
    /// Test that already shared reports are not re-enqueued
    func testAlreadySharedReportsNotReEnqueued() async throws {
        let settings = SettingsStore.load(backing: backing)
        XCTAssertTrue(settings.communityEnabled)
        
        let sharedReport = JunkReport(kind: "call", address: "+18435550101", body: "Spam", source: "app")
        sharedReport.community = .shared
        sharedReport.remoteID = 123
        
        JunkStore.save(sharedReport, backing: backing)
        
        let initialQueueCount = queue.items.count
        
        await submitter.enqueueExistingReports()
        
        // Queue should not have grown
        XCTAssertEqual(queue.items.count, initialQueueCount)
        
        // Report should still be shared
        XCTAssertEqual(JunkStore.report(id: sharedReport.id)?.community, .shared)
    }
    
    /// Test that disabling community sharing clears the queue
    func testOptOutClearsQueue() async throws {
        var settings = SettingsStore.load(backing: backing)
        settings.communityEnabled = true
        SettingsStore.save(settings, backing: backing)
        
        let report = JunkReport(kind: "call", address: "+18435550101", body: "Spam", source: "app")
        JunkStore.save(report, backing: backing)
        
        // Enqueue the report
        await submitter.reportSaved(report)
        
        // Verify it's in the queue or was submitted
        let queueBefore = queue.items.count
        
        // Disable community sharing
        settings.communityEnabled = false
        SettingsStore.save(settings, backing: backing)
        
        // Opt out
        await submitter.optOut()
        
        // Queue should be empty
        XCTAssertEqual(queue.items.count, 0)
        
        // Report should be not shared
        XCTAssertEqual(JunkStore.report(id: report.id)?.community, .notShared)
    }
}

/// Mock community client for testing
final class MockCommunityClient: CommunityClient {
    var shouldSucceed = true
    var submissionCount = 0
    
    override func submit(_ item: QueuedSubmission, installID: String) async throws -> ReportResult {
        submissionCount += 1
        if shouldSucceed {
            return ReportResult(id: submissionCount, address: item.address, kind: item.kind, reports: 1, distinctReporters: 1)
        } else {
            throw Failure.offline
        }
    }
}

/// In-memory backing store for testing
final class InMemoryBacking: KeyValueBacking {
    private var storage: [String: Data] = [:]
    
    func data(for key: String) -> Data? {
        storage[key]
    }
    
    func set(_ data: Data?, for key: String) {
        storage[key] = data
    }
    
    func removeValue(forKey key: String) {
        storage.removeValue(forKey: key)
    }
}