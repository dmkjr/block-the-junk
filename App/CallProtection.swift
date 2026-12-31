import CallKit
import Foundation

@MainActor
final class CallProtection: ObservableObject {
    static let extensionIdentifier = "net.sitekings.reportthejunk.blocker"
    private static let loadedAtKey = "call-directory.last-successful-reload"
    private static let loadedSnapshotKey = "call-directory.last-loaded-confirmed-snapshot"

    @Published private(set) var snapshot = BlocklistStore.load()
    @Published private(set) var community = CommunityBlocklistStore.load()
    @Published private(set) var suspectedCount = 0
    @Published private(set) var labelsUnavailable = false
    @Published private(set) var status: CXCallDirectoryManager.EnabledStatus = .unknown
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastLoadedAt = UserDefaults.standard.object(forKey: CallProtection.loadedAtKey) as? Date
    @Published private var loadedSnapshot = UserDefaults.standard.object(forKey: CallProtection.loadedSnapshotKey) as? Date
    @Published private var needsRetry = false
    @Published var notice = ""
    private var reportedStatus = false
    private var listRevision = 0
    private var queuedRefresh: Bool?
    private var erasingLocalData = false

    init() {
        if AppEnvironment.isDemo {
            community = CommunityBlocklistStore.load()
            snapshot = BlocklistSnapshot(numbers: community.numbers, updatedAt: community.fetchedAt)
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
        case .disabled: "Setup required"
        case .unknown: "Setup status unavailable"
        @unknown default: "Status unavailable"
        }
    }

    var statusDetail: String {
        switch status {
        case .enabled: isCurrent
            ? "iPhone has loaded the current protection list."
            : "The extension is enabled. Update protection to load the current list."
        case .disabled: "Enable Junk Call Protection in iPhone Settings to load your list."
        case .unknown: "iPhone hasn’t confirmed setup. Check Call Blocking & Identification in Settings."
        @unknown default: "iPhone hasn’t confirmed setup. Check Call Blocking & Identification in Settings."
        }
    }

    func setErasingLocalData(_ value: Bool) { erasingLocalData = value }

    func clearLocalState() async -> Bool {
        queuedRefresh = nil
        snapshot = BlocklistStore.load()
        community = .empty
        suspectedCount = 0
        rangeCount = 0
        labelsUnavailable = false
        lastLoadedAt = nil
        loadedSnapshot = nil
        reportedStatus = false
        markListChanged()
        guard !AppEnvironment.isOffline else { return true }
        UserDefaults.standard.removeObject(forKey: Self.loadedAtKey)
        UserDefaults.standard.removeObject(forKey: Self.loadedSnapshotKey)
        await checkStatus()
        if status == .disabled { return true }
        return await reloadExtension() == nil
    }

    func markListChanged() {
        listRevision += 1
        needsRetry = true
        notice = ""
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
        let current = SettingsStore.load()
        let directory = ScreeningLabelsStore.load(ScreeningLabelsStore.directoryKey)
        labelsUnavailable = current.identifySuspectedSpam && (directory?.expiresAt ?? .distantPast) <= Date()
        let suspected = !labelsUnavailable && current.identifySuspectedSpam ? directory?.numbers ?? [] : []
        let lists = BlocklistBuilder.screening(
            local: Array(current.personallyBlockedCallNumbers), community: snapshot.numbers,
            suspected: suspected, allowed: current.allowedCallNumbers, prefixes: current.blockedPrefixes
        )
        // The stored directory is already filtered when saved, but re-filter here so a status
        // refresh cannot display labels that overlap the currently loaded blocks or ranges.
        suspectedCount = lists.identified.count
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
        guard !erasingLocalData else { return }
        guard !AppEnvironment.isOffline else {
            if AppEnvironment.isDemo {
                let lists = BlocklistBuilder.screening(
                    local: BlocklistBuilder.localNumbers(localReports) + Array(settings.personallyBlockedCallNumbers),
                    community: settings.blockCommunityNumbers ? community.numbers : [],
                    suspected: settings.identifySuspectedSpam ? DemoData.labels : [],
                    allowed: settings.allowedCallNumbers, prefixes: settings.blockedPrefixes
                )
                snapshot = BlocklistSnapshot(numbers: lists.blocked, updatedAt: snapshot.updatedAt)
                suspectedCount = lists.identified.count
                updateRangeCount(settings)
                loadedSnapshot = snapshot.updatedAt
                needsRetry = false
                if force {
                    lastLoadedAt = Date()
                    notice = "iPhone loaded the updated call protection lists."
                }
            }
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
                guard numbers.count == labels.numbers.count, expiresAt > Date() else {
                    throw ListPreparationError.verificationFailed
                }
                ScreeningLabelsStore.save(ScreeningLabelsStore.sourceKey, numbers: numbers, expiresAt: expiresAt)
                source = (numbers, expiresAt)
            } catch {
                labelsFailure = true
            }
        }
        // The user can change preferences while the download is pending.
        let current = SettingsStore.load()
        let currentRevision = listRevision
        let expiresAt = source?.expiresAt ?? .distantPast
        labelsUnavailable = current.identifySuspectedSpam && expiresAt <= Date()
        let suspected = current.identifySuspectedSpam && expiresAt > Date() ? source?.numbers ?? [] : []
        let lists = BlocklistBuilder.screening(
            local: BlocklistBuilder.localNumbers(JunkStore.load().reports) + Array(current.personallyBlockedCallNumbers),
            community: current.blockCommunityNumbers ? CommunityBlocklistStore.load().numbers : [],
            suspected: suspected, allowed: current.allowedCallNumbers, prefixes: current.blockedPrefixes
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
                    needsRetry = listRevision != currentRevision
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
        } else if force, isCurrent {
            notice = "iPhone loaded the updated call protection lists."
        } else if force, status != .enabled {
            notice = "Lists prepared. Finish setup in iPhone Settings to load them."
        } else if force || !isCurrent {
            notice = ""
        }
    }

    private func updateRangeCount(_ settings: CommunitySettings) {
        rangeCount = BlockedPrefixes.addedCount(settings.blockedPrefixes, blocked: snapshot.numbers, allowed: settings.allowedCallNumbers)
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
