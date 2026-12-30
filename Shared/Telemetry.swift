import Foundation

struct TelemetryEvent: Codable, Equatable {
    var name: String
    var at: String
    var props: [String: String]
}

/// What anonymous usage statistics may contain. No message bodies, numbers, emails or names.
enum TelemetryPolicy {
    static let allowedNames: Set<String> = [
        "app_open", "setup_completed", "report_saved", "community_submit", "destination_opened",
        "destination_toggled", "blocklist_refreshed", "call_protection_status", "error", "agency_filing_recorded",
    ]
    static let allowedProps: Set<String> = [
        "kind", "source", "destination", "result", "enabled", "count", "status", "area", "receipt",
    ]
    static let maxProps = 8
    static let maxValueLength = 64

    /// Returns nil for unknown events. Drops unknown keys and any value that looks like personal data.
    static func sanitize(name: String, props: [String: String], at date: Date = Date()) -> TelemetryEvent? {
        guard allowedNames.contains(name) else { return nil }
        var clean: [String: String] = [:]
        for key in props.keys.sorted() where allowedProps.contains(key) {
            guard clean.count < maxProps, let value = props[key], isSafe(value) else { continue }
            clean[key] = String(value.prefix(maxValueLength))
        }
        return TelemetryEvent(name: name, at: minuteStamp(date), props: clean)
    }

    static func isSafe(_ value: String) -> Bool {
        if value.isEmpty || value.contains("@") || value.contains("://") { return false }
        return value.filter(\.isNumber).count < 7
    }

    /// Times are rounded to the minute.
    static func minuteStamp(_ date: Date) -> String {
        let rounded = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
        return ISO8601DateFormatter().string(from: rounded)
    }

    static func countBucket(_ count: Int) -> String {
        switch count {
        case ..<1: "0"
        case 1..<100: "1-99"
        case 100..<1000: "100-999"
        case 1000..<10000: "1k-10k"
        default: "10k+"
        }
    }
}

/// Batches allowlisted events and sends them on background or at 20 events.
actor Telemetry {
    static let shared = Telemetry()
    static let flushThreshold = 20
    static let maxBuffered = 100

    private let client: CommunityClient
    private let backing: KeyValueBacking
    private(set) var buffer: [TelemetryEvent] = []
    private var flushing = false
    private var suspended = false

    init(client: CommunityClient = .shared, backing: KeyValueBacking = SharedStorage.backing) {
        self.client = client
        self.backing = backing
    }

    var isEnabled: Bool { SettingsStore.load(backing: backing).shareUsage }

    func record(_ name: String, _ props: [String: String] = [:]) async {
        guard !suspended, isEnabled, let event = TelemetryPolicy.sanitize(name: name, props: props) else { return }
        buffer.append(event)
        if buffer.count > Self.maxBuffered { buffer.removeFirst(buffer.count - Self.maxBuffered) }
        if buffer.count >= Self.flushThreshold { await flush() }
    }

    func flush() async {
        guard !suspended, !flushing, !buffer.isEmpty else { return }
        guard isEnabled else {
            buffer.removeAll()
            return
        }
        flushing = true
        defer { flushing = false }
        let batch = Array(buffer.prefix(50))
        do {
            try await client.sendTelemetry(batch, installID: InstallIDStore(backing: backing).current())
            buffer.removeFirst(min(batch.count, buffer.count))
        } catch {
            // Keep the events for the next flush; the buffer is capped.
        }
    }

    func suspendForDataChange() throws {
        guard !flushing, !suspended else { throw LocalEraseError.inProgress }
        suspended = true
    }

    func resumeAfterDataChange(discard: Bool) {
        if discard { buffer.removeAll() }
        suspended = false
    }

    func discard() {
        buffer.removeAll()
    }
}
