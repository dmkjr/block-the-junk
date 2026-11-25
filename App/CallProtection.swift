import CallKit
import Foundation

@MainActor
final class CallProtection: ObservableObject {
    static let extensionIdentifier = "net.sitekings.reportthejunk.blocker"

    @Published private(set) var snapshot = BlocklistStore.load()
    @Published private(set) var community = CommunityBlocklistStore.load()
    @Published private(set) var ownCount = 0
    @Published private(set) var status: CXCallDirectoryManager.EnabledStatus = .unknown
    @Published private(set) var isRefreshing = false
    @Published var notice = ""
    private var reportedStatus = false

    init() {
        if AppEnvironment.isDemo {
            let numbers = DemoNumbers.community.compactMap(BlocklistBuilder.phoneNumber(from:))
            community = CommunityBlocklistCache(numbers: numbers, fetchedAt: Date().addingTimeInterval(-42 * 60))
            snapshot = BlocklistSnapshot(numbers: numbers, updatedAt: community.fetchedAt)
            status = .enabled
        }
    }

    var statusTitle: String {
        switch status {
        case .enabled: "Protection on"
        case .disabled: "Needs enabling"
        case .unknown: "Check Settings"
        @unknown default: "Check Settings"
        }
    }

    func checkStatus() async {
        guard !AppEnvironment.isOffline else { return }
        status = await withCheckedContinuation { continuation in
            CXCallDirectoryManager.sharedInstance.getEnabledStatusForExtension(
                withIdentifier: Self.extensionIdentifier
            ) { value, _ in
                continuation.resume(returning: value)
            }
        }
        snapshot = BlocklistStore.load()
        community = CommunityBlocklistStore.load()
        if !reportedStatus {
            reportedStatus = true
            await Telemetry.shared.record("call_protection_status", ["status": status == .enabled ? "enabled" : "disabled"])
        }
    }

    /// Rebuilds the Call Directory list from this iPhone's call reports plus, when allowed,
    /// the community blocklist. The community list is fetched at most every 6 hours unless forced.
    func refresh(localReports: [JunkReport], settings: CommunitySettings, force: Bool) async {
        let local = BlocklistBuilder.localNumbers(localReports)
        ownCount = Set(local).count
        guard !AppEnvironment.isOffline else {
            if AppEnvironment.isDemo {
                snapshot = BlocklistSnapshot(numbers: BlocklistBuilder.merge(local, community.numbers), updatedAt: snapshot.updatedAt)
            }
            if force { notice = "Call protection updated with \(snapshot.numbers.count.formatted()) blocked numbers." }
            return
        }
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var communityFailure = false
        if settings.blockCommunityNumbers {
            var cache = CommunityBlocklistStore.load()
            if force || cache.isStale() {
                do {
                    let list = try await CommunityClient.shared.blocklist()
                    cache = CommunityBlocklistCache(
                        numbers: BlocklistBuilder.merge(list.numbers.compactMap(BlocklistBuilder.phoneNumber(from:))),
                        fetchedAt: Date()
                    )
                    CommunityBlocklistStore.save(cache)
                    await Telemetry.shared.record("blocklist_refreshed", ["count": TelemetryPolicy.countBucket(cache.numbers.count)])
                } catch {
                    communityFailure = true
                    await Telemetry.shared.record("error", ["area": "blocklist"])
                }
            }
            community = cache
        } else {
            community = .empty
        }

        let merged = BlocklistBuilder.merge(local, settings.blockCommunityNumbers ? community.numbers : [])
        // Skip the CallKit reload when nothing changed (it is slow and can fail if called too often).
        let unchanged = merged == snapshot.numbers && !force
        do {
            snapshot = try BlocklistStore.save(numbers: merged)
            let reloadError = unchanged ? nil : await reloadExtension()
            await checkStatus()
            if communityFailure {
                notice = "Updated from your reports. The community list couldn’t be reached; it will try again later."
            } else if reloadError != nil || status != .enabled {
                notice = "List ready. Turn on Junk Call Protection in iPhone Settings to start blocking."
            } else {
                notice = "Call protection updated with \(snapshot.numbers.count.formatted()) blocked number\(snapshot.numbers.count == 1 ? "" : "s")."
            }
        } catch {
            notice = error.localizedDescription
            await Telemetry.shared.record("error", ["area": "call_directory"])
        }
    }

    func openSettings() async {
        let error = await withCheckedContinuation { continuation in
            CXCallDirectoryManager.sharedInstance.openSettings { error in
                continuation.resume(returning: error)
            }
        }
        if let error {
            notice = error.localizedDescription
        }
    }

    private func reloadExtension() async -> Error? {
        await withCheckedContinuation { continuation in
            CXCallDirectoryManager.sharedInstance.reloadExtension(
                withIdentifier: Self.extensionIdentifier
            ) { error in
                continuation.resume(returning: error)
            }
        }
    }
}
