import Foundation

/// Client for the public Block The Junk API (docs/API.md). No accounts, no personal data.
final class CommunityClient {
    static let shared = CommunityClient()

    struct ReportResult: Decodable, Equatable {
        var id: Int
        var address: String
        var kind: String
        var reports: Int
        var distinctReporters: Int
    }

    struct Blocklist: Decodable, Equatable {
        var generatedAt: Int
        var threshold: Int
        var count: Int
        var numbers: [String]
        var policy: String? = nil

        var confirmedNumbers: [String]? { policy == "confirmed" ? numbers : nil }
    }

    struct Lookup: Decodable, Equatable {
        var address: String
        var reports: Int
        var distinctReporters: Int
        var blocked: Bool

        var corroboration: String? {
            guard distinctReporters > 1, reports >= distinctReporters else { return nil }
            return "The SiteKings Spam Database recorded \(reports) reports about this sender across \(distinctReporters) distinct app installations."
        }
    }

    enum DirectoryMode: String { case access, search, reverse }

    struct Directory: Decodable, Equatable {
        struct Entry: Decodable, Equatable, Identifiable {
            var address: String
            var reports: Int
            var distinctReporters: Int
            var id: String { address }
        }

        struct Profile: Decodable, Equatable {
            struct Source: Decodable, Equatable, Identifiable {
                var kind: String
                var count: Int
                var id: String { kind }
            }

            var firstReportedOn: String
            var lastReportedOn: String
            var sources: [Source]
        }

        var validated: Int
        var required: Int
        var results: [Entry]
        var truncated: Bool
        var profile: Profile? = nil
        var unlocked: Bool { validated >= required }
    }

    enum Failure: LocalizedError, Equatable {
        /// No connection or a timeout. Worth retrying later.
        case offline
        /// Too many reports from this install this hour. Retry later.
        case rateLimited
        /// The server refused this request (400). Retrying will not help.
        case rejected(String)
        /// 5xx or an unexpected answer. Retry later.
        case server(Int)

        var isRetryable: Bool {
            if case .rejected = self { return false }
            return true
        }

        var errorDescription: String? {
            switch self {
            case .offline: "Couldn’t reach Block The Junk. It will try again later."
            case .rateLimited: "Too many reports this hour. It will try again later."
            case .rejected(let message): message
            case .server: "Block The Junk is busy. It will try again later."
            }
        }
    }

    let baseURL: URL
    private let session: URLSession
    private let demo: Bool

    init(baseURL: URL = ServiceEndpoint.baseURL, demo: Bool = AppEnvironment.isOffline) {
        self.baseURL = baseURL
        self.demo = demo
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 15
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    // MARK: Endpoints

    func submit(_ item: QueuedSubmission, installID: String) async throws -> ReportResult {
        if demo {
            return ReportResult(id: 1, address: item.address, kind: item.kind, reports: 7, distinctReporters: 4)
        }
        var body: [String: Any] = [
            "install_id": installID,
            "kind": item.kind,
            "address": item.address,
            "occurred_at": ISO8601DateFormatter().string(from: item.occurredAt),
            "app_version": AppEnvironment.appVersion,
        ]
        if !item.body.isEmpty { body["body"] = String(item.body.prefix(4000)) }
        return try await send("POST", path: "/v1/reports", json: body)
    }

    func blocklist() async throws -> Blocklist {
        if demo {
            return Blocklist(generatedAt: 0, threshold: 3, count: DemoNumbers.community.count,
                             numbers: DemoNumbers.community, policy: "confirmed")
        }
        return try await send("GET", path: "/v1/blocklist")
    }

    struct ScreeningLabels: Decodable, Equatable {
        var numbers: [String]
        var expiresAt: Int
    }

    func screeningLabels() async throws -> ScreeningLabels {
        try await send("GET", path: "/v1/screening/labels")
    }

    func lookup(address: String) async throws -> Lookup {
        if demo {
            // Stable across launches so screenshots are deterministic.
            let seed = address.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 9
            return Lookup(address: address, reports: seed + 6, distinctReporters: seed + 3, blocked: seed + 3 >= 3)
        }
        return try await send("GET", path: "/v1/lookup", query: [URLQueryItem(name: "address", value: address)])
    }

    func phoneDirectory(mode: DirectoryMode, query: String = "", installID: String) async throws -> Directory {
        if demo { return Directory(validated: AppEnvironment.isDemo ? 2 : 0, required: 3, results: [], truncated: false) }
        return try await send("POST", path: "/v1/mobile/phone-directory",
                              json: ["install_id": installID, "mode": mode.rawValue, "q": query])
    }

    func sendTelemetry(_ events: [TelemetryEvent], installID: String) async throws {
        if demo || events.isEmpty { return }
        let body: [String: Any] = [
            "install_id": installID,
            "app_version": AppEnvironment.appVersion,
            "os_version": AppEnvironment.osVersion,
            "events": events.map { ["name": $0.name, "at": $0.at, "props": $0.props] },
        ]
        let _: Accepted = try await send("POST", path: "/v1/telemetry", json: body)
    }

    func deleteInstall(_ installID: String) async throws {
        if demo { return }
        let path = "/v1/installs/" + (installID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? installID)
        let _: Deleted = try await send("DELETE", path: path)
    }

    func recordDevicePresence(_ token: String) async throws {
        guard !demo else { return }
        let _: Deleted = try await send("POST", path: "/v1/device-presence", json: ["token": token])
    }

    func deleteDevicePresence(_ token: String) async throws {
        guard !demo else { return }
        do {
            let _: Deleted = try await send("DELETE", path: "/v1/device-presence", json: ["token": token])
        } catch Failure.rejected("Not found.") {
            // The prior server version has no presence records.
        }
    }

    private struct Accepted: Decodable { var accepted: Int? }
    private struct Deleted: Decodable {}
    private struct ErrorBody: Decodable { var error: String? }

    // MARK: Transport

    func makeRequest(_ method: String, path: String, query: [URLQueryItem] = [], json: [String: Any]? = nil) throws -> URLRequest {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.path = path
        if !query.isEmpty {
            components.queryItems = query
            // "+" in E.164 numbers must not be read as a space by the server.
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components.url, url.scheme == "https" else { throw Failure.rejected("Invalid address") }
        var request = URLRequest(url: url)
        if path == "/v1/lookup" { request.timeoutInterval = 4 }
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
        }
        return request
    }

    private func send<T: Decodable>(_ method: String, path: String, query: [URLQueryItem] = [], json: [String: Any]? = nil) async throws -> T {
        let request = try makeRequest(method, path: path, query: query, json: json)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw Failure.offline
        }
        guard let http = response as? HTTPURLResponse else { throw Failure.server(0) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        switch http.statusCode {
        case 200..<300:
            do { return try decoder.decode(T.self, from: data) } catch { throw Failure.server(http.statusCode) }
        case 429:
            throw Failure.rateLimited
        case 400..<500:
            let message = (try? decoder.decode(ErrorBody.self, from: data))?.error ?? "The report was not accepted."
            throw Failure.rejected(message)
        default:
            throw Failure.server(http.statusCode)
        }
    }
}

// MARK: - Offline retry queue

struct QueuedSubmission: Codable, Equatable {
    var reportID: UUID
    var kind: String
    var address: String
    var body: String
    var occurredAt: Date
    var attempts: Int = 0

    init(report: JunkReport) {
        reportID = report.id
        kind = report.kind.lowercased()
        address = report.address
        body = report.body
        occurredAt = report.createdAt
    }
}

/// Persisted list of reports waiting to reach the community database.
final class SubmissionQueue {
    static let key = "submission_queue"
    static let maxItems = 200
    static let maxAttempts = 20

    private let backing: KeyValueBacking
    private let lock = NSLock()

    init(backing: KeyValueBacking = SharedStorage.backing) {
        self.backing = backing
    }

    var items: [QueuedSubmission] {
        lock.lock()
        defer { lock.unlock() }
        return read()
    }

    func enqueue(_ report: JunkReport) {
        mutate { items in
            items.removeAll { $0.reportID == report.id }
            items.append(QueuedSubmission(report: report))
            if items.count > Self.maxItems { items.removeFirst(items.count - Self.maxItems) }
        }
    }

    func remove(_ reportID: UUID) {
        mutate { $0.removeAll { $0.reportID == reportID } }
    }

    /// Counts a failed attempt; returns false when the item has been dropped for good.
    @discardableResult
    func recordFailure(_ reportID: UUID) -> Bool {
        var kept = true
        mutate { items in
            guard let i = items.firstIndex(where: { $0.reportID == reportID }) else { return }
            items[i].attempts += 1
            if items[i].attempts >= Self.maxAttempts {
                items.remove(at: i)
                kept = false
            }
        }
        return kept
    }

    func clear() {
        mutate { $0.removeAll() }
    }

    private func mutate(_ change: (inout [QueuedSubmission]) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var items = read()
        change(&items)
        backing.set(items.isEmpty ? nil : try? JSONEncoder.iso.encode(items), for: Self.key)
    }

    private func read() -> [QueuedSubmission] {
        guard let data = backing.data(for: Self.key) else { return [] }
        return (try? JSONDecoder.iso.decode([QueuedSubmission].self, from: data)) ?? []
    }
}

/// Sends saved reports to the automatic destinations (today: the community database).
actor CommunitySubmitter {
    static let shared = CommunitySubmitter()

    private let queue: SubmissionQueue
    private let client: CommunityClient
    private let backing: KeyValueBacking
    private var draining = false

    init(queue: SubmissionQueue = SubmissionQueue(), client: CommunityClient = .shared, backing: KeyValueBacking = SharedStorage.backing) {
        self.queue = queue
        self.client = client
        self.backing = backing
    }

    /// Call after a report is saved anywhere (app, Share extension, Shortcuts).
    @discardableResult
    func reportSaved(_ report: JunkReport) async -> CommunityStatus {
        guard JunkStore.report(id: report.id) != nil else { return .notShared }
        let settings = SettingsStore.load(backing: backing)
        guard settings.communityEnabled, report.address != "unknown", !report.address.isEmpty else {
            JunkStore.modify(id: report.id) { $0.community = .notShared }
            return .notShared
        }
        JunkStore.modify(id: report.id) { $0.community = .waiting }
        queue.enqueue(report)
        await drain()
        return JunkStore.report(id: report.id)?.community ?? .waiting
    }

    /// Enqueue all existing reports that weren't shared when community sharing was enabled.
    func enqueueExistingReports() async {
        guard SettingsStore.load(backing: backing).communityEnabled else { return }
        
        // Load all reports and enqueue those that haven't been shared
        let reports = JunkStore.load().reports
        for report in reports {
            // Skip if already shared, waiting, or has invalid address
            guard report.community == .notShared,
                  report.address != "unknown",
                  !report.address.isEmpty else { continue }
            
            JunkStore.modify(id: report.id) { $0.community = .waiting }
            queue.enqueue(report)
        }
        
        // Try to drain the queue
        await drain()
    }

    /// Retries everything in the queue. Stops at the first connection failure.
    func drain() async {
        guard !draining else { return }
        guard SettingsStore.load(backing: backing).communityEnabled else {
            optOut()
            return
        }
        draining = true
        defer { draining = false }
        let installID = InstallIDStore(backing: backing).current()
        for item in queue.items {
            guard SettingsStore.load(backing: backing).communityEnabled else {
                optOut()
                return
            }
            guard JunkStore.report(id: item.reportID) != nil else {
                queue.remove(item.reportID)
                continue
            }
            do {
                let result = try await client.submit(item, installID: installID)
                queue.remove(item.reportID)
                JunkStore.modify(id: item.reportID) {
                    $0.community = .shared
                    $0.remoteID = result.id
                }
                await Telemetry.shared.record("community_submit", ["result": "shared", "kind": item.kind])
            } catch let failure as CommunityClient.Failure where !failure.isRetryable {
                queue.remove(item.reportID)
                JunkStore.modify(id: item.reportID) { $0.community = .notShared }
                await Telemetry.shared.record("community_submit", ["result": "rejected", "kind": item.kind])
            } catch {
                let failure = error as? CommunityClient.Failure
                if !queue.recordFailure(item.reportID) {
                    JunkStore.modify(id: item.reportID) { $0.community = .notShared }
                }
                await Telemetry.shared.record("community_submit", [
                    "result": failure == .rateLimited ? "rate_limited" : "queued",
                    "kind": item.kind,
                ])
                if failure == .offline || failure == .rateLimited { break }
            }
        }
    }

    /// The community destination was turned off: forget anything still waiting.
    func optOut() {
        let waiting = queue.items.map(\.reportID)
        queue.clear()
        for id in waiting {
            JunkStore.modify(id: id) { $0.community = .notShared }
        }
    }

    var pendingCount: Int { queue.items.count }

    func discardPendingReport(_ id: UUID) {
        queue.remove(id)
    }
}

/// Fake but plausible numbers for `-demo-data` screenshots (555-01xx is reserved for fiction).
enum DemoNumbers {
    static let community: [String] = (0..<1248).map { i in
        let areas = ["843", "803", "864", "704", "912", "404", "800", "888"]
        return "+1\(areas[i % areas.count])555\(String(format: "%04d", 100 + i / areas.count))"
    }
}
