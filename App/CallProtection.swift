import CallKit
import Foundation

@MainActor
final class CallProtection: ObservableObject {
    static let extensionIdentifier = "net.sitekings.reportthejunk.blocker"
    private static let loadedAtKey = "call-directory.last-successful-reload"
    private static let loadedSnapshotKey = "call-directory.last-loaded-confirmed-snapshot"
    private static let demoLabels: [Int64] = [12125550100, 12125550101]

    @Published private(set) var snapshot = BlocklistStore.load()
    @Published private(set) var community = CommunityBlocklistStore.load()
    @Published private(set) var suspectedCount = 0
    @Published private(set) var status: CXCallDirectoryManager.EnabledStatus = .unknown
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastLoadedAt = UserDefaults.standard.object(forKey: CallProtection.loadedAtKey) as? Date
    @Published private var loadedSnapshot = UserDefaults.standard.object(forKey: CallProtection.loadedSnapshotKey) as? Date
    @Published private var needsRetry = false
    @Published var notice = ""
    private var reportedStatus = false
    private var queuedRefresh: Bool?

    init() {
        if AppEnvironment.isDemo {
            let numbers = DemoNumbers.community.compactMap(BlocklistBuilder.phoneNumber(from:))
            community = CommunityBlocklistCache(numbers: numbers, fetchedAt: Date().addingTimeInterval(-42 * 60))
            snapshot = BlocklistSnapshot(numbers: numbers, updatedAt: community.fetchedAt)
            lastLoadedAt = community.fetchedAt
            loadedSnapshot = snapshot.updatedAt
            status = .enabled
        }
    }

    var isCurrent: Bool {
        status == .enabled && lastLoadedAt != nil && loadedSnapshot == snapshot.updatedAt && !needsRetry
    }

    @Published private(set) var rangeCount = 0
    var blockedCount: Int { snapshot.numbers.count + rangeCount }
    var coveredCount: Int { blockedCount + suspectedCount }

    var statusTitle: String {
        switch status {
        case .enabled: isCurrent ? "Protection on" : "Update needed"
        case .disabled: "Protection off"
        case .unknown: "Status unavailable"
        @unknown default: "Status unavailable"
        }
    }

    var statusDetail: String {
        switch status {
        case .enabled: isCurrent
            ? "iPhone has loaded the current protection list."
            : "The extension is enabled. Update protection to load the current list."
        case .disabled: "iPhone needs permission to use your protection list."
        case .unknown: "iPhone hasn’t reported if protection is enabled."
        @unknown default: "iPhone hasn’t reported if protection is enabled."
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
        updateRangeCount(SettingsStore.load())
        suspectedCount = ScreeningLabelsStore.load(ScreeningLabelsStore.directoryKey)?.numbers.count ?? 0
        if status == .disabled, loadedSnapshot != nil {
            loadedSnapshot = nil
            UserDefaults.standard.removeObject(forKey: Self.loadedSnapshotKey)
        }
        if !reportedStatus, status == .enabled || status == .disabled {
            reportedStatus = true
            await Telemetry.shared.record("call_protection_status", ["status": status == .enabled ? "enabled" : "disabled"])
        }
    }

    /// Rebuilds the Call Directory list from this iPhone's call reports and personal blocks plus, when allowed,
    /// the community blocklist. The community list is fetched at most every 6 hours unless forced.
    func refresh(localReports: [JunkReport], settings: CommunitySettings, force: Bool) async {
        guard !AppEnvironment.isOffline else {
            if AppEnvironment.isDemo {
                let lists = BlocklistBuilder.screening(
                    local: BlocklistBuilder.localNumbers(localReports) + Array(settings.personallyBlockedCallNumbers),
                    community: settings.blockCommunityNumbers ? community.numbers : [],
                    suspected: settings.identifySuspectedSpam ? Self.demoLabels : [],
                    allowed: settings.allowedCallNumbers
                )
                snapshot = BlocklistSnapshot(numbers: lists.blocked, updatedAt: snapshot.updatedAt)
                suspectedCount = lists.identified.count
                updateRangeCount(settings)
                loadedSnapshot = snapshot.updatedAt
                if force { lastLoadedAt = Date() }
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
        await checkStatus()

        var communityFailure = false
        if settings.blockCommunityNumbers {
            var cache = CommunityBlocklistStore.load()
            if force || cache.isStale() {
                do {
                    let list = try await CommunityClient.shared.blocklist()
                    guard let confirmedNumbers = list.confirmedNumbers else {
                        throw CommunityClient.Failure.server(200)
                    }
                    cache = CommunityBlocklistCache(
                        numbers: BlocklistBuilder.merge(confirmedNumbers.compactMap(BlocklistBuilder.phoneNumber(from:))),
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
            local: BlocklistBuilder.localNumbers(JunkStore.load().reports) + Array(current.personallyBlockedCallNumbers),
            community: current.blockCommunityNumbers ? CommunityBlocklistStore.load().numbers : [],
            suspected: suspected, allowed: current.allowedCallNumbers
        )
        let previousLabels = ScreeningLabelsStore.load(ScreeningLabelsStore.directoryKey)
        let changed = lists.blocked != snapshot.numbers || lists.identified != (previousLabels?.numbers ?? [])
            || (!lists.identified.isEmpty && expiresAt != previousLabels?.expiresAt)
        var loadNotice: String?
        do {
            if changed || force {
                let prepared = try BlocklistStore.save(numbers: lists.blocked)
                ScreeningLabelsStore.save(ScreeningLabelsStore.directoryKey, numbers: lists.identified, expiresAt: expiresAt)
                snapshot = BlocklistStore.load()
                let storedLabels = ScreeningLabelsStore.load(ScreeningLabelsStore.directoryKey)
                guard snapshot.numbers == prepared.numbers,
                      snapshot.updatedAt.timeIntervalSince1970 == prepared.updatedAt.timeIntervalSince1970,
                      storedLabels?.numbers == lists.identified,
                      storedLabels?.expiresAt == expiresAt else {
                    throw ListPreparationError.verificationFailed
                }
            }
            suspectedCount = lists.identified.count
            updateRangeCount(current)
            if status == .enabled && (!isCurrent || force) {
                if await reloadExtension() == nil {
                    let loadedAt = Date()
                    lastLoadedAt = loadedAt
                    loadedSnapshot = snapshot.updatedAt
                    UserDefaults.standard.set(loadedAt, forKey: Self.loadedAtKey)
                    UserDefaults.standard.set(snapshot.updatedAt, forKey: Self.loadedSnapshotKey)
                    needsRetry = false
                } else {
                    needsRetry = true
                    loadNotice = "iPhone couldn’t load the list. Tap Update protection to retry."
                    await Telemetry.shared.record("error", ["area": "call_directory"])
                }
            }
        } catch {
            needsRetry = true
            loadNotice = "Couldn’t prepare the list. Tap Update protection to retry."
            await Telemetry.shared.record("error", ["area": "call_directory"])
        }
        if let loadNotice {
            notice = loadNotice
        } else if labelsFailure && current.identifySuspectedSpam {
            notice = "Couldn’t refresh suspected spam labels. Update protection to try again."
        } else if communityFailure && current.blockCommunityNumbers {
            notice = "Couldn’t refresh the community list. Update protection to try again."
        } else {
            notice = ""
        }
    }

    private func updateRangeCount(_ settings: CommunitySettings) {
        rangeCount = BlockedPrefixes.addedCount(settings.blockedPrefixes, blocked: snapshot.numbers, allowed: settings.allowedCallNumbers)
    }

    /// Which of this iPhone's lists a number is in. Runs on the device; nothing is looked up online.
    func check(_ number: Int64, settings: CommunitySettings) -> NumberStanding {
        if settings.allowedCallNumbers.contains(number) { return .alwaysAllowed }
        if settings.personallyBlockedCallNumbers.contains(number) { return .personallyBlocked }
        if snapshot.numbers.contains(number) { return .blocked }
        if settings.blockedPrefixes.contains(BlockedPrefixes.prefix(of: number)) { return .inBlockedRange }
        let labels = AppEnvironment.isDemo ? Self.demoLabels : ScreeningLabelsStore.load(ScreeningLabelsStore.directoryKey)?.numbers ?? []
        return labels.contains(number) ? .suspected : .notListed
    }

    enum NumberStanding {
        case alwaysAllowed, personallyBlocked, blocked, inBlockedRange, suspected, notListed
    }

    private enum ListPreparationError: Error {
        case verificationFailed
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
