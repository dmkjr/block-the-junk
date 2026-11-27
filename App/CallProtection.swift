import CallKit
import Foundation

@MainActor
final class CallProtection: ObservableObject {
    static let extensionIdentifier = "net.sitekings.reportthejunk.blocker"

    @Published private(set) var snapshot = BlocklistStore.load()
    @Published private(set) var community = CommunityBlocklistStore.load()
    @Published private(set) var ownCount = 0
    @Published private(set) var suspectedCount = 0
    @Published private(set) var status: CXCallDirectoryManager.EnabledStatus = .unknown
    @Published private(set) var isRefreshing = false
    @Published var notice = ""
    private var reportedStatus = false
    private var queuedRefresh: Bool?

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
        ownCount = Set(local).subtracting(settings.allowedCallNumbers).count
        guard !AppEnvironment.isOffline else {
            if AppEnvironment.isDemo {
                let lists = BlocklistBuilder.screening(local: local, community: settings.blockCommunityNumbers ? community.numbers : [],
                                                       suspected: [], allowed: settings.allowedCallNumbers)
                snapshot = BlocklistSnapshot(numbers: lists.blocked, updatedAt: snapshot.updatedAt)
            }
            if force { notice = "Call protection updated with \(snapshot.numbers.count.formatted()) blocked numbers." }
            return
        }
        if isRefreshing {
            queuedRefresh = force || queuedRefresh == true
            return
        }
        isRefreshing = true
        defer {
            isRefreshing = false
            if let queuedForce = queuedRefresh {
                queuedRefresh = nil
                Task {
                    await refresh(localReports: JunkStore.load().reports, settings: SettingsStore.load(), force: queuedForce)
                }
            }
        }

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

        var source = ScreeningLabelsStore.load(ScreeningLabelsStore.sourceKey)
        var labelsFailure = false
        if settings.identifySuspectedSpam, force || (source?.expiresAt ?? .distantPast) <= Date() {
            do {
                let labels = try await CommunityClient.shared.screeningLabels()
                let expiresAt = Date(timeIntervalSince1970: TimeInterval(labels.expiresAt))
                let numbers = labels.numbers.compactMap(BlocklistBuilder.phoneNumber(from:))
                ScreeningLabelsStore.save(ScreeningLabelsStore.sourceKey, numbers: numbers, expiresAt: expiresAt)
                source = (numbers, expiresAt)
            } catch {
                labelsFailure = true
            }
        }
        // The user can change preferences while the download is pending.
        let current = SettingsStore.load()
        let expiresAt = source?.expiresAt ?? .distantPast
        let suspected = current.identifySuspectedSpam && expiresAt > Date() ? source?.numbers ?? [] : []
        let lists = BlocklistBuilder.screening(
            local: BlocklistBuilder.localNumbers(JunkStore.load().reports),
            community: current.blockCommunityNumbers ? CommunityBlocklistStore.load().numbers : [],
            suspected: suspected, allowed: current.allowedCallNumbers
        )
        let previousLabels = ScreeningLabelsStore.load(ScreeningLabelsStore.directoryKey)
        let unchanged = lists.blocked == snapshot.numbers && lists.identified == (previousLabels?.numbers ?? [])
            && (lists.identified.isEmpty || expiresAt == previousLabels?.expiresAt) && !force
        do {
            snapshot = try BlocklistStore.save(numbers: lists.blocked)
            ScreeningLabelsStore.save(ScreeningLabelsStore.directoryKey, numbers: lists.identified, expiresAt: expiresAt)
            suspectedCount = lists.identified.count
            let reloadError = unchanged ? nil : await reloadExtension()
            await checkStatus()
            if labelsFailure && current.identifySuspectedSpam {
                notice = "Couldn’t refresh suspected spam labels. Your blocking rules are still available."
            } else if communityFailure {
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
