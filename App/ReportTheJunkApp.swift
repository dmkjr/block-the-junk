import BackgroundTasks
import SwiftUI

@main
struct ReportTheJunkApp: App {
    @StateObject private var model = AppModel()

    init() {
        let tabBar = UITabBarAppearance()
        tabBar.configureWithOpaqueBackground()
        tabBar.backgroundColor = UIColor(JunkTheme.ink)
        tabBar.shadowColor = UIColor.white.withAlphaComponent(0.08)
        UITabBar.appearance().standardAppearance = tabBar
        UITabBar.appearance().scrollEdgeAppearance = tabBar
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.protection)
                .preferredColorScheme(.dark)
        }
        .backgroundTask(.appRefresh(ListRefresh.identifier)) {
            await ListRefresh.schedule()
            await model.refreshCallProtection(force: false)
        }
    }
}

/// Keeps the block list and labels current even when the app is not opened. Labels expire after a few hours.
enum ListRefresh {
    static let identifier = "net.sitekings.reportthejunk.refresh"

    @MainActor
    static func schedule() {
        guard !AppEnvironment.isOffline else { return }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date().addingTimeInterval(CommunityBlocklistCache.maxAge)
        try? BGTaskScheduler.shared.submit(request)
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let setupWizardKey = "setupWizardCompleted.v1"
    @Published var vault: Vault
    @Published var settings: CommunitySettings
    @Published var notice = ""
    @Published private(set) var communityLookups: [String: CommunityClient.Lookup] = [:]
    private var communityRequests: [String: Task<Void, Never>] = [:]
    private var communityLookupDates: [String: Date] = [:]
    let protection: CallProtection
    private var lastActive: Date?
    private let presenceToken = InstallIDStore(key: InstallIDStore.devicePresenceKey)
    private var lastPresenceDay: Int?
    private var presenceTask: Task<Void, Never>?
    private var resettingInstall = false
    @Published private(set) var erasingLocalData = false

    init() {
        if AppEnvironment.isDemo {
            DemoData.install()
        } else if AppEnvironment.isOffline {
            JunkStore.useMemory(Vault())
        }
        vault = JunkStore.load()
        settings = SettingsStore.load()
        protection = CallProtection()
    }

    func reload() {
        vault = JunkStore.load()
        settings = SettingsStore.load()
    }

    func saveProfile(_ profile: Profile) {
        JunkStore.saveProfile(profile)
        reload()
    }

    @discardableResult
    func add(raw: String, hint: String, note: String, source: String = "app") -> JunkReport? {
        let report = JunkStore.add(raw: raw, hint: hint, note: note, source: source)
        reload()
        guard vault.reports.contains(where: { $0.id == report.id }) else { return nil }
        if report.kind == "call", report.blockableNumber != nil {
            protection.markListChanged()
            Task { await refreshCallProtection(force: false) }
        }
        Task {
            await Telemetry.shared.record("report_saved", ["kind": report.kind, "source": source])
            await CommunitySubmitter.shared.reportSaved(report)
            reload()
            if let current = JunkStore.report(id: report.id), current.community == .shared {
                communityLookupDates[report.address] = nil
                await refreshCommunityLookup(for: current)
            }
        }
        return report
    }

    func shareReviewedReport(_ report: JunkReport) async {
        await CommunitySubmitter.shared.shareReviewed(report)
        reload()
        if let current = JunkStore.report(id: report.id), current.community == .shared {
            communityLookupDates[report.address] = nil
            await refreshCommunityLookup(for: current)
        }
    }

    func refreshCallProtection(force: Bool) async {
        guard !erasingLocalData else { return }
        reload()
        await protection.refresh(localReports: vault.reports, settings: settings, force: force)
    }

    func saveNote(_ note: String, on report: JunkReport) {
        JunkStore.modify(id: report.id) { $0.note = note }
        reload()
    }

    func removeFromLog(_ report: JunkReport) {
        let deleted = JunkStore.removeFromLog(id: report.id)
        reload()
        guard deleted, report.kind == "call", report.blockableNumber != nil else { return }
        protection.markListChanged()
        Task { await refreshCallProtection(force: false) }
    }

    func communityLookupEnabled(for report: JunkReport) -> Bool {
        settings.communityEnabled && report.community == .shared
    }

    func communityLookup(for report: JunkReport) -> CommunityClient.Lookup? {
        communityLookupEnabled(for: report) ? communityLookups[report.address] : nil
    }

    func refreshCommunityLookup(for report: JunkReport) async {
        guard let current = JunkStore.report(id: report.id), communityLookupEnabled(for: current) else { return }
        let address = current.address
        if let lastChecked = communityLookupDates[address], Date().timeIntervalSince(lastChecked) < 120 { return }
        if let request = communityRequests[address] {
            await request.value
            return
        }
        let request = Task {
            let lookup = try? await CommunityClient.shared.lookup(address: address)
            guard !Task.isCancelled else { return }
            communityLookupDates[address] = Date()
            communityLookups[address] = lookup
        }
        communityRequests[address] = request
        await request.value
        communityRequests[address] = nil
    }

    func refreshVisibleCommunityLookups() async {
        communityLookupDates.removeAll()
        for report in vault.visibleReports where communityLookupEnabled(for: report) {
            await refreshCommunityLookup(for: report)
        }
    }

    func communitySummary(for report: JunkReport) -> String? {
        communityLookup(for: report)?.corroboration
    }

    func markSent(_ destination: Destination, on report: JunkReport) {
        var recorded = false
        JunkStore.modify(id: report.id) { current in
            current.destinationsAwaitingReceipt.removeAll { $0 == destination.rawValue }
            current.destinationsReportedFiled.removeAll { $0 == destination.rawValue }
            if !current.destinationsSent.contains(destination.rawValue) {
                current.destinationsSent.append(destination.rawValue)
                if destination == .carrier7726 { current.carrierReportSentAt = Date() }
                recorded = true
            }
        }
        reload()
        if recorded { recordFilingMetric(destination, receipt: "agency_confirmed") }
    }

    func recordAgencyAttempt(_ destination: Destination, on report: JunkReport) {
        JunkStore.modify(id: report.id) { current in
            let key = destination.rawValue
            guard !current.destinationsSent.contains(key), !current.destinationsReportedFiled.contains(key),
                  !current.destinationsAwaitingReceipt.contains(key) else { return }
            current.destinationsAwaitingReceipt.append(key)
        }
        reload()
    }

    func clearRejectedAgencyAttempt(_ destination: Destination, on report: JunkReport) {
        JunkStore.modify(id: report.id) { $0.destinationsAwaitingReceipt.removeAll { $0 == destination.rawValue } }
        reload()
    }

    func recordAgencyConfirmationFromUser(_ destination: Destination, on report: JunkReport) {
        var recorded = false
        JunkStore.modify(id: report.id) { current in
            let key = destination.rawValue
            guard !current.destinationsSent.contains(key), !current.destinationsReportedFiled.contains(key) else { return }
            current.destinationsAwaitingReceipt.removeAll { $0 == key }
            current.destinationsReportedFiled.append(key)
            recorded = true
        }
        reload()
        if recorded { recordFilingMetric(destination, receipt: "user_confirmed") }
    }

    private func recordFilingMetric(_ destination: Destination, receipt: String) {
        guard [.fcc, .ftc, .stateAG].contains(destination) else { return }
        Task {
            await Telemetry.shared.record("agency_filing_recorded", ["destination": destination.rawValue, "receipt": receipt])
        }
    }

    func setDestination(_ destination: Destination, enabled: Bool) {
        settings.set(destination, enabled: enabled)
        SettingsStore.save(settings)
        Task {
            if destination == .community, !enabled {
                for request in communityRequests.values { request.cancel() }
                await CommunitySubmitter.shared.optOut()
                reload()
            }
            await Telemetry.shared.record("destination_toggled", ["destination": destination.rawValue, "enabled": enabled ? "true" : "false"])
        }
    }

    func setShareUsage(_ enabled: Bool) {
        settings.shareUsage = enabled
        SettingsStore.save(settings)
        if enabled {
            recordPresenceIfNeeded()
        } else {
            Task { await Telemetry.shared.discard() }
        }
    }

    private func recordPresenceIfNeeded() {
        let today = Int(Date().timeIntervalSince1970 / 86_400)
        guard settings.shareUsage, !AppEnvironment.isOffline, !resettingInstall, !erasingLocalData,
              presenceTask == nil, lastPresenceDay != today else { return }
        let token = presenceToken.current()
        presenceTask = Task {
            defer { presenceTask = nil }
            do {
                try await CommunityClient.shared.recordDevicePresence(token)
                lastPresenceDay = today
            } catch {
                // Retry the next time the app becomes active.
            }
        }
    }

    func setBlockCommunityNumbers(_ enabled: Bool) {
        settings.blockCommunityNumbers = enabled
        SettingsStore.save(settings)
        protection.markListChanged()
        Task { await refreshCallProtection(force: enabled) }
    }

    func setSuspectedLabels(_ enabled: Bool) {
        settings.identifySuspectedSpam = enabled
        SettingsStore.save(settings)
        protection.markListChanged()
        Task { await refreshCallProtection(force: enabled) }
    }

    func setAllowedNumber(_ number: Int64, allowed: Bool) {
        var current = SettingsStore.load()
        if allowed { current.allowedCallNumbers.insert(number) }
        else { current.allowedCallNumbers.remove(number) }
        SettingsStore.save(current)
        settings = current
        protection.markListChanged()
        // A range is expanded by the extension, so an exception inside one only takes effect on reload.
        let reload = settings.blockedPrefixes.contains(BlockedPrefixes.prefix(of: number))
        Task { await refreshCallProtection(force: reload) }
    }

    @discardableResult
    func setBlockedPrefix(_ prefix: Int64, blocked: Bool) -> Bool {
        var current = SettingsStore.load()
        if blocked {
            guard current.blockedPrefixes.count < BlockedPrefixes.maxCount else { return false }
            current.blockedPrefixes.insert(prefix)
        } else {
            current.blockedPrefixes.remove(prefix)
        }
        SettingsStore.save(current)
        settings = current
        protection.markListChanged()
        Task { await refreshCallProtection(force: true) }
        return true
    }

    func restore(_ backup: ListBackup) -> Int {
        let added = JunkStore.merge(backup.reports)
        var current = SettingsStore.load()
        current.allowedCallNumbers.formUnion(backup.allowedNumbers.filter { $0 >= BlocklistBuilder.minimumBlockable })
        current.personallyBlockedCallNumbers.formUnion(
            backup.blockedNumbers.filter { $0 >= BlocklistBuilder.minimumBlockable && !current.allowedCallNumbers.contains($0) })
        current.blockedPrefixes = Set(current.blockedPrefixes.union(
            backup.blockedPrefixes.filter { BlockedPrefixes.parse(String($0)) == $0 }).sorted().prefix(BlockedPrefixes.maxCount))
        SettingsStore.save(current)
        var filter = MessageFilterSettings.load()
        backup.keywords.forEach { _ = filter.addKeyword($0) }
        MessageFilterSettings.save(filter)
        reload()
        protection.markListChanged()
        Task { await refreshCallProtection(force: true) }
        return added
    }

    func setPersonalBlock(_ number: Int64, blocked: Bool) {
        var current = SettingsStore.load()
        if blocked {
            guard number >= BlocklistBuilder.minimumBlockable, !current.allowedCallNumbers.contains(number) else { return }
            current.personallyBlockedCallNumbers.insert(number)
        } else {
            current.personallyBlockedCallNumbers.remove(number)
        }
        SettingsStore.save(current)
        settings = current
        protection.markListChanged()
        Task { await refreshCallProtection(force: false) }
    }

    /// Blocks several numbers at once — the screenshot import and the observed-calls review both
    /// use this. Numbers already on Always Allow are skipped. Returns how many were added.
    @discardableResult
    func setPersonalBlocks(_ numbers: [Int64], blocked: Bool) -> Int {
        var current = SettingsStore.load()
        var changed = 0
        for number in Set(numbers) {
            guard number >= BlocklistBuilder.minimumBlockable else { continue }
            if blocked {
                guard !current.allowedCallNumbers.contains(number) else { continue }
                if current.personallyBlockedCallNumbers.insert(number).inserted { changed += 1 }
            } else if current.personallyBlockedCallNumbers.remove(number) != nil {
                changed += 1
            }
        }
        guard changed > 0 else { return 0 }
        SettingsStore.save(current)
        settings = current
        protection.markListChanged()
        Task { await refreshCallProtection(force: false) }
        return changed
    }

    /// Foreground: retry queued submissions and refresh the community list if it is older than 6 hours.
    func becameActive() async {
        guard !erasingLocalData else { return }
        reload()
        if let lastActive, Date().timeIntervalSince(lastActive) < 5 {
            await CommunitySubmitter.shared.drain()
            reload()
            return
        }
        lastActive = Date()
        // The text filter acts only once it can read saved settings, so the first launch writes them.
        if SharedStorage.backing.data(for: SettingsStore.key) == nil { SettingsStore.save(settings) }
        recordPresenceIfNeeded()
        async let protectionUpdate: Void = refreshCallProtection(force: false)
        await Telemetry.shared.record("app_open")
        await CommunitySubmitter.shared.drain()
        reload()
        await protectionUpdate
    }

    func eraseLocalData() async {
        guard !erasingLocalData, !resettingInstall, !protection.isRefreshing, presenceTask == nil else {
            notice = "An update is in progress. Try deleting local data again in a moment."
            return
        }
        erasingLocalData = true
        protection.setErasingLocalData(true)
        defer {
            protection.setErasingLocalData(false)
            erasingLocalData = false
        }
        do {
            let exports = AppEnvironment.isOffline ? nil
                : FileManager.default.temporaryDirectory.appendingPathComponent("export", isDirectory: true)
            try await CommunitySubmitter.shared.eraseLocalData(exports: exports)
        } catch LocalEraseError.inProgress {
            notice = "Sharing is in progress. Try deleting local data again in a moment."
            return
        } catch {
            reload()
            notice = "Some local data couldn’t be deleted. Unlock this iPhone and try again."
            return
        }
        for request in communityRequests.values { request.cancel() }
        communityRequests.removeAll()
        communityLookups.removeAll()
        communityLookupDates.removeAll()
        lastPresenceDay = nil
        if !AppEnvironment.isOffline {
            UserDefaults.standard.removeObject(forKey: Self.setupWizardKey)
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: ListRefresh.identifier)
        }
        reload()
        let removedFromCallKit = await protection.clearLocalState()
        notice = removedFromCallKit
            ? "Local data was deleted from this iPhone."
            : "Local app data was deleted. Turn off Junk Call Protection in iPhone Settings to clear the previous list."
    }

    /// Deletes this install's reports and telemetry from the server, then makes a new anonymous ID.
    func resetInstallID() async -> Bool {
        guard !resettingInstall, !erasingLocalData else { return false }
        resettingInstall = true
        defer { resettingInstall = false }
        await presenceTask?.value
        do {
            if let token = presenceToken.existing() {
                try await CommunityClient.shared.deleteDevicePresence(token)
            }
            try await CommunitySubmitter.shared.resetReports()
        } catch {
            notice = "Your anonymous ID could not be reset. Try again when you’re online and any sharing in progress has finished."
            return false
        }
        presenceToken.clear()
        lastPresenceDay = nil
        for request in communityRequests.values { request.cancel() }
        communityLookups.removeAll()
        communityLookupDates.removeAll()
        reload()
        notice = "Your anonymous ID was reset and the reports it shared were deleted from the community database."
        return true
    }
}

private enum AppTab: Hashable {
    case protect, log, profile
}

/// Wraps pending screenshot-import numbers so the sheet can use `.sheet(item:)`.
private struct ImportSheet: Identifiable {
    let numbers: [String]
    var id: String { numbers.joined(separator: "|") }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppModel.setupWizardKey) private var setupWizardCompleted = false
    @State private var selection: AppTab = .protect
    @State private var showSetupWizard = false
    @State private var showReport = false
    @State private var importNumbers: [String]?

    var body: some View {
        TabView(selection: $selection) {
            ProtectView(addAction: { showReport = true })
                .tag(AppTab.protect)
                .tabItem { Label("Protect", systemImage: "shield.checkered") }
            LogView(addAction: { showReport = true })
                .tag(AppTab.log)
                .tabItem { Label("Log", systemImage: "list.bullet.rectangle") }
            SettingsView(addAction: { showReport = true })
                .tag(AppTab.profile)
                .tabItem { Label("You", systemImage: "person.crop.circle") }
        }
        .tint(JunkTheme.mint)
        .sheet(isPresented: $showReport) {
            AddView(closeAction: { showReport = false }, savedAction: {
                showReport = false
                selection = .log
            })
        }
        .sheet(item: Binding(get: { importNumbers.map { ImportSheet(numbers: $0) } }, set: { importNumbers = $0?.numbers })) { sheet in
            ScreenshotImportView(numbers: sheet.numbers) { importNumbers = nil }
        }
        .fullScreenCover(isPresented: $showSetupWizard) {
            SetupWizard(
                onComplete: {
                    setupWizardCompleted = true
                    showSetupWizard = false
                },
                onSkip: {
                    setupWizardCompleted = true
                    showSetupWizard = false
                }
            )
            .environmentObject(model)
            .environmentObject(model.protection)
        }
        .onAppear {
            if let pending = ScreenshotImport.take() {
                importNumbers = pending
            }
            let arguments = ProcessInfo.processInfo.arguments
            guard !arguments.contains("--skip-onboarding") else { return }
            if arguments.contains("--force-onboarding")
                || (!AppEnvironment.isOffline && !setupWizardCompleted && model.vault.reports.isEmpty) {
                showSetupWizard = true
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                // Pick up screenshot numbers shared while the app was suspended.
                if let pending = ScreenshotImport.take() {
                    importNumbers = pending
                }
                Task { await model.becameActive() }
            case .background:
                guard !model.erasingLocalData else { return }
                ListRefresh.schedule()
                let task = UIApplication.shared.beginBackgroundTask(withName: "telemetry")
                Task {
                    await Telemetry.shared.flush()
                    UIApplication.shared.endBackgroundTask(task)
                }
            default:
                break
            }
        }
    }
}

private struct ProtectView: View {
    @EnvironmentObject private var protection: CallProtection
    let addAction: () -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                JunkBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Button(action: addAction) {
                            PrimaryButtonLabel(title: "Report junk", icon: "plus")
                        }
                        .accessibilityIdentifier("report.open")
                        NavigationLink {
                            CallProtectionView()
                        } label: {
                            JunkCard {
                                VStack(alignment: .leading, spacing: 12) {
                                    SettingsLinkRow(
                                        title: protection.status == .enabled ? "Call protection" : "Set up call protection",
                                        detail: protection.statusTitle,
                                        icon: "shield.lefthalf.filled", color: JunkTheme.mint
                                    )
                                    ProtectionCoverageSummary()
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("reports.callProtection")
                        JunkCard {
                            NavigationLink {
                                NumberCheckView()
                            } label: {
                                SettingsLinkRow(
                                    title: "Check a number",
                                    detail: "See what your protection rules would do",
                                    icon: "checkmark.shield", color: JunkTheme.sky
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("protect.numberCheck")
                        }
                        MessageFilterLink()
                        RecentCallersLink(identifier: "protect.recentCallers")
                        SiteKingsMark()
                    }
                    .padding(18)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Protect")
            .navigationBarTitleDisplayMode(.inline)
            .junkNavigationStyle()
        }
    }
}

struct LogView: View {
    @EnvironmentObject private var model: AppModel
    let addAction: () -> Void

    @State private var removal: JunkReport?

    private var reports: [JunkReport] { model.vault.visibleReports }

    private var reportsThisWeek: Int {
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? .distantPast
        return reports.filter { $0.createdAt >= weekAgo }.count
    }

    var body: some View {
        NavigationStack {
            List {
                Button(action: addAction) {
                    PrimaryButtonLabel(title: "Report junk", icon: "plus")
                }
                .buttonStyle(.plain)
                .evidenceListRow()
                .accessibilityIdentifier("report.open")
                if model.settings.communityEnabled && reports.contains(where: \.offerReview) {
                    NavigationLink {
                        PrivateReportsView()
                    } label: {
                        JunkCard {
                            SettingsLinkRow(
                                title: "Review private reports",
                                detail: "Choose what to share, one report at a time",
                                icon: "lock.shield", color: JunkTheme.sky
                            )
                        }
                    }
                    .buttonStyle(.plain)
                    .evidenceListRow()
                    .accessibilityIdentifier("reports.privateReview")
                }
                if reports.isEmpty {
                    Text("Calls, texts and emails you save will appear here. Tap a report to review its receipt.")
                        .foregroundStyle(JunkTheme.secondaryText).evidenceListRow()
                } else {
                    logHeading.evidenceListRow()
                    ForEach(reports) { report in
                        NavigationLink {
                            ReportDetail(report: report)
                        } label: {
                            ReportRow(report: report, lookup: model.communityLookup(for: report))
                        }
                        .buttonStyle(.plain)
                        .evidenceListRow()
                        .accessibilityIdentifier("report.row")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button {
                                removal = report
                            } label: {
                                Label(report.retainsSubmission ? "Hide" : "Delete", systemImage: report.retainsSubmission ? "eye.slash" : "trash")
                            }
                            .tint(JunkTheme.coral)
                        }
                        .task(id: model.communityLookupEnabled(for: report)) {
                            await model.refreshCommunityLookup(for: report)
                        }
                    }
                }
                SiteKingsMark().evidenceListRow()
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            .background(JunkBackground())
            .refreshable {
                model.reload()
                await model.refreshVisibleCommunityLookups()
            }
            .navigationTitle("Log")
            .navigationBarTitleDisplayMode(.inline)
            .junkNavigationStyle()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        NumberCheckView()
                    } label: {
                        Label("Check a number", systemImage: "magnifyingglass")
                    }
                    .accessibilityIdentifier("reports.numberSearch")
                }
            }
            .onAppear { model.reload() }
            .alert(removal?.logRemovalTitle ?? "Remove entry", isPresented: Binding(
                get: { removal != nil }, set: { if !$0 { removal = nil } }
            ), presenting: removal) { report in
                Button("Cancel", role: .cancel) {}
                Button(report.logRemovalConfirmation, role: .destructive) {
                    model.removeFromLog(report)
                }
            } message: { report in
                Text(report.logRemovalMessage)
            }
        }
    }

    private var logHeading: some View {
        HStack {
            Text("LOG")
                .font(.caption.weight(.bold))
                .tracking(1.2)
                .foregroundStyle(JunkTheme.secondaryText)
            Spacer()
            Text("\(reports.count) total · \(reportsThisWeek) this week")
                .font(.caption.monospacedDigit())
                .foregroundStyle(JunkTheme.secondaryText)
        }
    }
}

private struct PhoneDirectoryView: View {
    @State private var directory: CommunityClient.Directory?
    @State private var query = ""
    @State private var mode: CommunityClient.DirectoryMode = .search
    @State private var searched = false
    @State private var loading = false
    @State private var error: String?
    @FocusState private var phoneFocused: Bool

    var body: some View {
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if directory == nil, !loading, error == nil { directoryIntro }
                    if let directory, directory.unlocked {
                        searchCard
                        if searched { resultsCard(directory) }
                    } else if let directory {
                        lockedCard(directory)
                    }
                    if loading { ProgressView("Checking the database…") }
                    if let error {
                        Text(error).foregroundStyle(JunkTheme.secondaryText)
                        Button("Try again") { Task { await fetch(directory?.unlocked == true ? mode : .access) } }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Community directory")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
    }

    private var directoryIntro: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("Community directory", systemImage: "person.3.fill").font(.headline)
                Text("Search numbers other people reported. This contacts our server and sends your random installation ID to check access.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                Button("Open the directory") { Task { await fetch(.access) } }
                    .buttonStyle(.bordered).tint(JunkTheme.mint)
                    .accessibilityIdentifier("numberSearch.openDirectory")
            }
        }
    }

    private func lockedCard(_ directory: CommunityClient.Directory) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("Unlock browsing and detailed profiles", systemImage: "lock.shield.fill").font(.headline)
                Text("To check a single number for free, use Protect → Check a number.")
                Text("Share reports for \(directory.required) different phone numbers from this installation. A number counts once other installations have corroborated it.")
                    .foregroundStyle(JunkTheme.secondaryText)
                ProgressView(value: Double(directory.validated), total: Double(directory.required))
                Text("\(directory.validated) of \(directory.required) validated")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("numberSearch.progress")
                Button("Refresh progress") { Task { await fetch(.access) } }
                    .disabled(loading)
            }
        }
    }

    private var searchCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Lookup type", selection: $mode) {
                    Text("Search").tag(CommunityClient.DirectoryMode.search)
                    Text("Reverse lookup").tag(CommunityClient.DirectoryMode.reverse)
                }
                .pickerStyle(.segmented)
                .disabled(loading)
                Text(mode == .reverse
                     ? "Check a full US number for community spam reports."
                     : "Search by a full US number or its first three or more digits.")
                    .foregroundStyle(JunkTheme.secondaryText)
                TextField("US phone number", text: $query)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                    .focused($phoneFocused)
                    .padding(12)
                    .background(JunkTheme.raised, in: RoundedRectangle(cornerRadius: 12))
                Button(mode == .reverse ? "Look up number" : "Search numbers") {
                    phoneFocused = false
                    Task { await fetch(mode) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(loading || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onChange(of: mode) { _, _ in searched = false; error = nil }
        .onChange(of: query) { _, _ in searched = false; error = nil }
    }

    private func resultsCard(_ directory: CommunityClient.Directory) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                if directory.results.isEmpty {
                    Text("No match in the published directory.").font(.headline)
                }
                ForEach(directory.results) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.address).font(.headline).textSelection(.enabled)
                        Text("\(entry.reports) reports · \(entry.distinctReporters) installations")
                            .font(.subheadline)
                            .foregroundStyle(JunkTheme.secondaryText)
                    }
                }
                if let profile = directory.profile {
                    LabeledContent("First reported", value: profile.firstReportedOn)
                    LabeledContent("Last reported", value: profile.lastReportedOn)
                    ForEach(profile.sources) { source in
                        LabeledContent(source.kind == "call" ? "Call reports" : "Text reports", value: "\(source.count)")
                    }
                }
                if directory.truncated { Text("Enter more digits to narrow the results.").font(.subheadline) }
                Text("A match shows reports about the displayed number. Caller ID can be spoofed.")
                    .foregroundStyle(JunkTheme.secondaryText)
                    .font(.footnote)
            }
        }
    }

    private func fetch(_ requestedMode: CommunityClient.DirectoryMode) async {
        guard !loading else { return }
        let requestedQuery = query
        loading = true
        error = nil
        defer { loading = false }
        do {
            let response = try await CommunityClient.shared.phoneDirectory(
                mode: requestedMode, query: requestedQuery, installID: InstallIDStore().current()
            )
            guard !Task.isCancelled else { return }
            directory = response
            searched = requestedMode != .access && requestedQuery == query
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}

private extension View {
    func evidenceListRow() -> some View {
        listRowInsets(EdgeInsets(top: 6, leading: 18, bottom: 6, trailing: 18))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .hidesRowChevron()
    }

    /// The cards draw their own chevron; the list's extra one also makes the cards narrower than their neighbors.
    private func hidesRowChevron() -> some View { navigationLinkIndicatorVisibility(.hidden) }
}

/// Text for the community-confirmed indicator on a log row. Nil until the
/// community database confirms the sender into the shared blocklist, so the
/// row never claims more than the server said.
func communityConfirmedBadge(lookup: CommunityClient.Lookup?) -> String? {
    lookup?.blocked == true ? "Community-confirmed" : nil
}

private struct ReportRow: View {
    let report: JunkReport
    let lookup: CommunityClient.Lookup?

    private var icon: String {
        switch report.kind { case "call": "phone.down.fill"; case "email": "envelope.badge.fill"; default: "message.badge.fill" }
    }

    private var tint: Color {
        switch report.kind { case "call": JunkTheme.coral; case "email": JunkTheme.sky; default: JunkTheme.mint }
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 46, height: 46)
                .background(RoundedRectangle(cornerRadius: 14).fill(tint.opacity(0.12)))
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(report.headline).font(.headline).foregroundStyle(JunkTheme.text).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(JunkTheme.secondaryText)
                }
                Text(report.body.isEmpty ? "No message content" : report.body)
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                    .lineLimit(2)
                HStack {
                    CommunityPill(report: report)
                    if let lookup, lookup.distinctReporters > 1 {
                        Label("\(lookup.reports) reports", systemImage: "person.2.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(JunkTheme.mint)
                            .accessibilityIdentifier("report.communityCount")
                    }
                    if let badge = communityConfirmedBadge(lookup: lookup) {
                        Label(badge, systemImage: "checkmark.seal.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(JunkTheme.mint)
                            .accessibilityIdentifier("report.confirmed")
                    }
                    Spacer(minLength: 0)
                    Text(report.createdAt, style: .relative).font(.caption).foregroundStyle(JunkTheme.secondaryText)
                }
            }
        }
        .padding(15)
        .background(
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .fill(JunkTheme.surface)
                .overlay(RoundedRectangle(cornerRadius: 21).stroke(JunkTheme.line))
        )
    }
}

struct AddView: View {
    private enum Field: Int, CaseIterable { case address, message, note }

    @EnvironmentObject private var model: AppModel
    @State private var kind = "call"
    @State private var address: String
    @State private var bodyText = ""
    @State private var note = ""
    @State private var savedReport: JunkReport?
    @State private var saveFailed = false
    @FocusState private var focusedField: Field?
    let closeAction: () -> Void
    let savedAction: () -> Void
    private let opensFromRecentCallers: Bool
    private let source: String

    init(caller: String? = nil, source: String = "app", closeAction: @escaping () -> Void, savedAction: (() -> Void)? = nil) {
        _address = State(initialValue: caller ?? "")
        opensFromRecentCallers = caller != nil
        self.source = source
        self.closeAction = closeAction
        self.savedAction = savedAction ?? closeAction
    }

    private var canSave: Bool {
        !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                JunkBackground()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            typePicker
                            if kind == "call", !opensFromRecentCallers {
                                RecentCallersLink(identifier: "report.recentCallers")
                            }
                            reportFields
                            evidenceTip
                            SiteKingsMark()
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 24)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: focusedField) { _, newField in
                        guard let newField else { return }
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(newField, anchor: .center)
                        }
                    }
                }
            }
            .navigationTitle("Report junk")
            .navigationBarTitleDisplayMode(.inline)
            .junkNavigationStyle()
            .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
            .toolbar {
                keyboardToolbar
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: closeAction)
                        .accessibilityIdentifier("report.close")
                }
            }
            .alert("Couldn’t save report", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your draft is still here. Unlock your device and try saving again.")
            }
            .sheet(item: $savedReport, onDismiss: savedAction) { report in
                SavedReportSheet(reportID: report.id)
                    .environmentObject(model).environmentObject(model.protection)
            }
        }
    }

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("WHAT REACHED YOU?")
                .font(.caption.weight(.bold))
                .tracking(1.2)
                .foregroundStyle(JunkTheme.secondaryText)
            HStack(spacing: 9) {
                typeButton("call", title: "Call", icon: "phone.down.fill")
                typeButton("text", title: "Text", icon: "message.fill")
                typeButton("email", title: "Email", icon: "envelope.fill")
            }
        }
    }

    private func typeButton(_ value: String, title: String, icon: String) -> some View {
        Button { kind = value } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                Text(title).font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 72)
            .foregroundStyle(kind == value ? JunkTheme.ink : JunkTheme.secondaryText)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(kind == value ? JunkTheme.mint : JunkTheme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(kind == value ? .clear : JunkTheme.line))
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(kind == value ? .isSelected : [])
    }

    private var reportFields: some View {
        JunkCard {
            VStack(spacing: 18) {
                HStack {
                    Eyebrow(text: "The evidence")
                    Spacer()
                    Button("Paste", systemImage: "doc.on.clipboard") { paste() }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(JunkTheme.mint)
                        .accessibilityIdentifier("report.paste")
                }
                LabeledInput(kind == "email" ? "Sender email" : "Sender or number", icon: "person.crop.circle.badge.questionmark") {
                    TextField(kind == "email" ? "sender@example.com" : "(555) 123-4567", text: $address)
                        .textInputAutocapitalization(.never)
                        .keyboardType(kind == "email" ? .emailAddress : .phonePad)
                        .textContentType(kind == "email" ? .emailAddress : .telephoneNumber)
                        .focused($focusedField, equals: .address)
                        .submitLabel(.next)
                        .onSubmit { focusNext() }
                        .accessibilityIdentifier("report.address")
                }
                .id(Field.address)
                LabeledInput("What they sent or said", icon: "quote.bubble") {
                    TextField("Paste the message or summarize the call", text: $bodyText, axis: .vertical)
                        .lineLimit(3...7)
                        .focused($focusedField, equals: .message)
                        .submitLabel(.next)
                        .accessibilityIdentifier("report.message")
                }
                .id(Field.message)
                LabeledInput("Helpful context (optional)", icon: "waveform.badge.mic") {
                    TextField("Voicemail, company name, or why it was unwanted", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                        .focused($focusedField, equals: .note)
                        .submitLabel(.done)
                        .accessibilityIdentifier("report.note")
                }
                .id(Field.note)
            }
        }
    }

    private var evidenceTip: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.shield.fill").font(.title3).foregroundStyle(JunkTheme.mint)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.settings.communityEnabled ? "Only the junk is shared" : "Saved on this iPhone").font(.subheadline.weight(.semibold)).foregroundStyle(JunkTheme.text)
                Text(model.settings.communityEnabled
                     ? "The sender, message, and time go to the community database. Your name and contact details go only into complaints you send."
                     : "Community sharing is off, so this report is not uploaded. You choose where to send it after saving.")
                    .font(.caption).foregroundStyle(JunkTheme.secondaryText)
            }
        }
        .padding(.horizontal, 4)
    }

    private var saveBar: some View {
        VStack(spacing: 7) {
            Button(action: save) {
                PrimaryButtonLabel(title: "Save to evidence log", icon: "tray.and.arrow.down.fill")
            }
            .disabled(!canSave)
            .opacity(canSave ? 1 : 0.45)
            .accessibilityIdentifier("report.save")
            if focusedField == nil {
                Text("Choose where reports go under You.")
                    .font(.caption2)
                    .foregroundStyle(JunkTheme.secondaryText)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, focusedField == nil ? 8 : 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider().overlay(JunkTheme.line) }
    }

    @ToolbarContentBuilder
    private var keyboardToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            Button(action: focusPrevious) { Image(systemName: "chevron.up") }
                .disabled(focusedField == .address)
                .accessibilityLabel("Previous field")
                .accessibilityIdentifier("keyboard.previous")
            Button(action: focusNext) { Image(systemName: "chevron.down") }
                .disabled(focusedField == .note)
                .accessibilityLabel("Next field")
                .accessibilityIdentifier("keyboard.next")
            Spacer()
            Button("Done") { focusedField = nil }
                .fontWeight(.semibold)
                .accessibilityIdentifier("keyboard.done")
        }
    }

    private func focusNext() {
        guard let current = focusedField,
              let index = Field.allCases.firstIndex(of: current),
              index + 1 < Field.allCases.count else {
            focusedField = nil
            return
        }
        focusedField = Field.allCases[index + 1]
    }

    private func focusPrevious() {
        guard let current = focusedField,
              let index = Field.allCases.firstIndex(of: current), index > 0 else { return }
        focusedField = Field.allCases[index - 1]
    }

    private func paste() {
        guard let raw = UIPasteboard.general.string, !raw.isEmpty else { return }
        let parsed = Intake.parse(raw, hint: kind)
        kind = parsed.kind
        if parsed.address != "unknown" { address = parsed.address }
        bodyText = parsed.text
    }

    private func save() {
        guard canSave else { return }
        focusedField = nil
        let raw = [address, bodyText].filter { !$0.isEmpty }.joined(separator: "\n")
        guard let report = model.add(raw: raw, hint: kind, note: note, source: source) else {
            saveFailed = true
            return
        }
        address = ""
        bodyText = ""
        note = ""
        savedReport = report
    }
}

struct ReportDetail: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let report: JunkReport
    @State private var note = ""
    @State private var copied = false
    @State private var preparingPacket = false
    @State private var confirmDeletion = false
    @FocusState private var noteFocused: Bool

    var body: some View {
        let current = model.vault.reports.first { $0.id == report.id } ?? report
        let caller = current.blockableNumber
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    detailHeader(current)
                    if !current.body.isEmpty { messageCard(current.body) }
                    ReportProtectionReceipt(report: current)
                    CommunityReceipt(report: current)
                    SendMorePlacesCard(report: current)
                    contextCard(current)
                    actionCard(current)
                    Button(current.logRemovalTitle, systemImage: current.retainsSubmission ? "eye.slash" : "trash", role: .destructive) {
                        noteFocused = false
                        confirmDeletion = true
                    }
                    .tint(JunkTheme.coral)
                    .accessibilityIdentifier("detail.delete")
                    SiteKingsMark()
                }
                .padding(18)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Report receipt")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if let caller, caller >= BlocklistBuilder.minimumBlockable {
                        if model.settings.allowedCallNumbers.contains(caller) {
                            Button("Remove from Always Allow", systemImage: "xmark.shield", role: .destructive) {
                                model.setAllowedNumber(caller, allowed: false)
                            }
                            .accessibilityIdentifier("detail.removeAllowedCaller")
                        } else {
                            Button("Always allow this caller", systemImage: "checkmark.shield") {
                                model.setAllowedNumber(caller, allowed: true)
                            }
                            .accessibilityIdentifier("detail.allowCaller")
                        }
                    }
                    Button(current.logRemovalTitle, systemImage: current.retainsSubmission ? "eye.slash" : "trash", role: .destructive) {
                        noteFocused = false
                        confirmDeletion = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel("Entry actions")
                }
                .accessibilityIdentifier("detail.actions")
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { noteFocused = false }.fontWeight(.semibold)
            }
        }
        .alert(current.logRemovalTitle, isPresented: $confirmDeletion) {
            Button("Cancel", role: .cancel) {}
            Button(current.logRemovalConfirmation, role: .destructive) {
                model.removeFromLog(current)
                dismiss()
            }
        } message: {
            Text(current.logRemovalMessage)
        }
        .onAppear { note = current.note }
        .task(id: model.communityLookupEnabled(for: current)) { await model.refreshCommunityLookup(for: current) }
    }

    private func detailHeader(_ current: JunkReport) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: current.kind == "call" ? "phone.down.fill" : current.kind == "email" ? "envelope.fill" : "message.fill")
                        .foregroundStyle(JunkTheme.coral)
                    Text(current.kind.uppercased()).font(.caption.weight(.bold)).tracking(1.1)
                    Spacer()
                    CommunityPill(report: current)
                }
                Text(current.headline).font(.title2.bold()).textSelection(.enabled)
                Label(current.createdAt.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                if let caller = current.blockableNumber,
                   model.settings.allowedCallNumbers.contains(caller) {
                    Label("On your Always Allow list", systemImage: "checkmark.shield")
                        .font(.subheadline)
                        .foregroundStyle(JunkTheme.mint)
                        .accessibilityIdentifier("detail.allowedCaller")
                }
                if let lookup = model.communityLookup(for: current), lookup.distinctReporters > 0 {
                    Label(
                        "\(lookup.reports) \(lookup.reports == 1 ? "report" : "reports") from \(lookup.distinctReporters) \(lookup.distinctReporters == 1 ? "installation" : "installations")",
                        systemImage: lookup.blocked ? "person.3.fill" : "person.2.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(JunkTheme.mint)
                    .accessibilityIdentifier("detail.communityCount")
                }
            }
        }
    }

    private func messageCard(_ message: String) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(text: "Content as received")
                Text(message).font(.body).foregroundStyle(JunkTheme.text).textSelection(.enabled)
            }
        }
    }

    private func contextCard(_ current: JunkReport) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Eyebrow(text: "Your context")
                TextField("Add voicemail details, a company name, or notes", text: $note, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($noteFocused)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 15).fill(JunkTheme.raised))
                Button("Save context", systemImage: "checkmark.circle") {
                    model.saveNote(note, on: current)
                    noteFocused = false
                }
                .foregroundStyle(JunkTheme.mint)
            }
        }
    }

    private func actionCard(_ current: JunkReport) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 14) {
                Eyebrow(text: "Complaint packet")
                Text("A ready-to-paste complaint with your details from this iPhone. Use it on any form.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                Button {
                    preparingPacket = true
                    Task {
                        await model.refreshCommunityLookup(for: current)
                        let count = model.vault.reports.filter { $0.address == current.address }.count
                        UIPasteboard.general.string = ComplaintText.packet(report: current, profile: model.vault.profile, sameSender: count, communitySummary: model.communitySummary(for: current))
                        copied = true
                        preparingPacket = false
                    }
                } label: {
                    Label(preparingPacket ? "Preparing complaint…" : (copied ? "Complaint copied" : "Copy complaint packet"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(preparingPacket)
                .tint(JunkTheme.mint)
            }
        }
    }
}

struct GuideView: View {
    let addAction: () -> Void

    var body: some View {
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    captureOptions
                    Text("Saving a call adds it to your personal block list. Community sharing is optional. Review official complaints separately before sending.")
                        .foregroundStyle(JunkTheme.secondaryText)
                    limitsCard
                    Button(action: addAction) {
                        PrimaryButtonLabel(title: "Report junk now", icon: "plus")
                    }
                    SiteKingsMark()
                }
                .padding(18)
            }
        }
        .navigationTitle("How it works")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
    }

    private var captureOptions: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 18) {
                Eyebrow(text: "Three easy ways to capture")
                FeatureRow(number: "01", title: "Share from iPhone", detail: "Share a message, contact card, or screenshot from Phone. Choose Block The Junk under More and confirm the caller before saving.", icon: "square.and.arrow.up", color: JunkTheme.sky)
                Divider().overlay(JunkTheme.line)
                FeatureRow(number: "02", title: "Use Shortcuts", detail: "The app adds Log junk and Log a junk call actions. No shortcut file import is needed.", icon: "square.stack.3d.up.fill")
                Divider().overlay(JunkTheme.line)
                FeatureRow(number: "03", title: "Enter it here", detail: "Choose Report junk, paste the content, and add whatever context you remember.", icon: "keyboard.fill", color: JunkTheme.coral)
            }
        }
    }

    private var limitsCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.raised.fill").foregroundStyle(JunkTheme.mint)
            VStack(alignment: .leading, spacing: 4) {
                Text("Built around iPhone privacy").font(.headline)
                Text("The app cannot read your call log or messages. Call Protection gives iOS a list of reported numbers; iOS checks the caller ID and the app never receives or listens to the call. Your name and contact details stay on this iPhone.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 22).fill(JunkTheme.mint.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(JunkTheme.mint.opacity(0.22)))
    }
}

struct SettingsView: View {
    let addAction: () -> Void

    private enum Field: Int, CaseIterable {
        case first, last, street, city, state, zip, phone, email
    }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var protection: CallProtection
    @State private var profile = Profile()
    @State private var showSetupWizard = false
    @FocusState private var focusedField: Field?

    var body: some View {
        NavigationStack {
            ZStack {
                JunkBackground()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            settingsLinks
                            profileProgress
                            identityCard
                            if !model.notice.isEmpty { noticeCard }
                            SiteKingsMark()
                        }
                        .padding(18)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: focusedField) { _, value in
                        guard let value else { return }
                        withAnimation { proxy.scrollTo(value, anchor: .center) }
                    }
                }
            }
            .navigationTitle("You")
            .navigationBarTitleDisplayMode(.inline)
            .junkNavigationStyle()
            .toolbar { settingsKeyboardToolbar }
            .onAppear { profile = model.vault.profile }
            .onDisappear { model.saveProfile(profile) }
            .fullScreenCover(isPresented: $showSetupWizard, onDismiss: {
                profile = model.vault.profile
            }) {
                SetupWizard(
                    onComplete: { showSetupWizard = false },
                    onSkip: { showSetupWizard = false }
                )
                .environmentObject(model)
                .environmentObject(model.protection)
            }
        }
    }

    private var settingsLinks: some View {
        JunkCard {
            VStack(spacing: 0) {
                NavigationLink {
                    DestinationsView()
                } label: {
                    SettingsLinkRow(
                        title: "Where reports go",
                        detail: "\(Destination.visible(canSendText: DeviceCapabilities.canSendText).filter(model.settings.isEnabled).count) places on",
                        icon: "paperplane.fill", color: JunkTheme.mint
                    )
                }
                .accessibilityIdentifier("settings.destinations")
                Divider().overlay(JunkTheme.line).padding(.vertical, 10)
                NavigationLink {
                    CallProtectionView()
                } label: {
                    SettingsLinkRow(
                        title: "Call Protection",
                        detail: protection.statusTitle,
                        icon: "phone.down.fill", color: JunkTheme.coral
                    )
                }
                .accessibilityIdentifier("settings.callProtection")
                Divider().overlay(JunkTheme.line).padding(.vertical, 10)
                NavigationLink {
                    PrivacyView()
                } label: {
                    SettingsLinkRow(
                        title: "Privacy",
                        detail: "What is shared and what never leaves",
                        icon: "hand.raised.fill", color: JunkTheme.sky
                    )
                }
                .accessibilityIdentifier("settings.privacy")
                Divider().overlay(JunkTheme.line).padding(.vertical, 10)
                NavigationLink {
                    BackupView()
                } label: {
                    SettingsLinkRow(
                        title: "Export and back up",
                        detail: "Your evidence and lists belong to you",
                        icon: "square.and.arrow.up.fill", color: JunkTheme.amber
                    )
                }
                .accessibilityIdentifier("settings.backup")
                Divider().overlay(JunkTheme.line).padding(.vertical, 10)
                NavigationLink {
                    AboutView()
                } label: {
                    SettingsLinkRow(
                        title: "Why we built this",
                        detail: "Open source, private and free",
                        icon: "heart.fill", color: JunkTheme.coral
                    )
                }
                .accessibilityIdentifier("settings.about")
                Divider().overlay(JunkTheme.line).padding(.vertical, 10)
                NavigationLink {
                    GuideView(addAction: addAction)
                } label: {
                    SettingsLinkRow(
                        title: "How it works",
                        detail: "Reporting help and iPhone setup",
                        icon: "questionmark.circle.fill", color: JunkTheme.sky
                    )
                }
                .accessibilityIdentifier("settings.guide")
                Divider().overlay(JunkTheme.line).padding(.vertical, 10)
                NavigationLink {
                    PhoneDirectoryView()
                } label: {
                    SettingsLinkRow(
                        title: "Community directory",
                        detail: "Search corroborated reports online",
                        icon: "person.3.fill", color: JunkTheme.mint
                    )
                }
                .accessibilityIdentifier("settings.directory")
            }
        }
    }

    private var completedFields: Int {
        [profile.first, profile.last, profile.street, profile.city, profile.state, profile.zip, profile.phone, profile.email]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    private var profileProgress: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Eyebrow(text: "Complaint details")
                        Text(profile.readyForFCC ? "Ready for complaints" : "Optional: fill once, reuse anytime").font(.title3.bold())
                    }
                    Spacer()
                    ZStack {
                        Circle().stroke(JunkTheme.line, lineWidth: 7)
                        Circle()
                            .trim(from: 0, to: Double(completedFields) / 8.0)
                            .stroke(JunkTheme.mint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(completedFields)/8").font(.caption.bold().monospacedDigit())
                    }
                    .frame(width: 58, height: 58)
                }
                Text("Stored only on this iPhone. Used to fill the complaint text you send yourself to the FCC, FTC, or your attorney general. Never sent to Block The Junk.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                Button("Open setup assistant", systemImage: "wand.and.stars") {
                    model.saveProfile(profile)
                    showSetupWizard = true
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(JunkTheme.mint)
                .accessibilityIdentifier("profile.openSetupWizard")
            }
        }
    }

    private var identityCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 14) {
                Eyebrow(text: "Your contact details")
                settingsField("First name", text: $profile.first, field: .first, contentType: .givenName)
                settingsField("Last name", text: $profile.last, field: .last, contentType: .familyName)
                settingsField("Street", text: $profile.street, field: .street, contentType: .streetAddressLine1)
                settingsField("City", text: $profile.city, field: .city, contentType: .addressCity)
                HStack(spacing: 10) {
                    settingsField("State", text: $profile.state, field: .state, contentType: .addressState)
                    settingsField("ZIP", text: $profile.zip, field: .zip, contentType: .postalCode)
                }
                settingsField("Phone receiving junk", text: $profile.phone, field: .phone, contentType: .telephoneNumber, keyboard: .phonePad)
                settingsField("Email", text: $profile.email, field: .email, contentType: .emailAddress, keyboard: .emailAddress)
            }
        }
    }

    private var noticeCard: some View {
        Label(model.notice, systemImage: "info.circle.fill")
            .font(.subheadline)
            .foregroundStyle(JunkTheme.text)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(JunkTheme.sky.opacity(0.12)))
    }

    private func settingsField(
        _ title: String,
        text: Binding<String>,
        field: Field,
        contentType: UITextContentType?,
        keyboard: UIKeyboardType = .default
    ) -> some View {
        TextField(title, text: text)
            .textContentType(contentType)
            .keyboardType(keyboard)
            .textInputAutocapitalization(keyboard == .emailAddress || keyboard == .URL ? .never : .words)
            .focused($focusedField, equals: field)
            .submitLabel(field == .email ? .done : .next)
            .onSubmit { focusNextSetting() }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 15).fill(JunkTheme.raised))
            .id(field)
    }

    @ToolbarContentBuilder
    private var settingsKeyboardToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            Button(action: focusPreviousSetting) { Image(systemName: "chevron.up") }
                .disabled(focusedField == .first)
                .accessibilityLabel("Previous field")
            Button(action: focusNextSetting) { Image(systemName: "chevron.down") }
                .disabled(focusedField == .email)
                .accessibilityLabel("Next field")
            Spacer()
            Button("Done") {
                focusedField = nil
                model.saveProfile(profile)
            }
            .fontWeight(.semibold)
        }
    }

    private func focusNextSetting() {
        guard let current = focusedField,
              let index = Field.allCases.firstIndex(of: current),
              index + 1 < Field.allCases.count else {
            focusedField = nil
            model.saveProfile(profile)
            return
        }
        focusedField = Field.allCases[index + 1]
    }

    private func focusPreviousSetting() {
        guard let current = focusedField,
              let index = Field.allCases.firstIndex(of: current), index > 0 else { return }
        focusedField = Field.allCases[index - 1]
    }
}
