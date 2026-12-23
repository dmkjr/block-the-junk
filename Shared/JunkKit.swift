import Contacts
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

enum ServiceEndpoint {
    /// Public community service. HTTPS only; no accounts.
    static let baseURL = URL(string: "https://junk.sitekings.net")!
    static let source = URL(string: "https://github.com/dmkjr/block-the-junk")!
    static let openData = URL(string: "https://github.com/dmkjr/stop-the-junk-feed")!
    static let support = URL(string: "https://sitekings.net/support/")!
    static let privacyPolicy = URL(string: "https://sitekings.net/privacy-policy/#report-the-junk")!
}

enum AppEnvironment {
    /// `-demo-data` seeds an in-memory vault, skips first run, and turns networking into a no-op for screenshots.
    static let isDemo = ProcessInfo.processInfo.arguments.contains("-demo-data")
    /// UI tests: in-memory storage and no network, without the demo vault.
    static let isOffline = isDemo || ProcessInfo.processInfo.arguments.contains("--offline")

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion)"
    }
}

/// Lives only on this device (Keychain vault). Used to fill complaint text the user sends themselves.
struct Profile: Codable, Equatable {
    var first = ""
    var last = ""
    var street = ""
    var city = ""
    var state = ""
    var zip = ""
    var phone = ""
    var email = ""

    var name: String { "\(first) \(last)".trimmingCharacters(in: .whitespaces) }
    var readyForFCC: Bool {
        [first, last, street, city, state, zip, phone, email].allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    init() {}

    init(from decoder: Decoder) throws {
        // Older vaults also carry `token` and `serverURL` from the retired account service; they are ignored.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        first = try c.decodeIfPresent(String.self, forKey: .first) ?? ""
        last = try c.decodeIfPresent(String.self, forKey: .last) ?? ""
        street = try c.decodeIfPresent(String.self, forKey: .street) ?? ""
        city = try c.decodeIfPresent(String.self, forKey: .city) ?? ""
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? ""
        zip = try c.decodeIfPresent(String.self, forKey: .zip) ?? ""
        phone = try c.decodeIfPresent(String.self, forKey: .phone) ?? ""
        email = try c.decodeIfPresent(String.self, forKey: .email) ?? ""
    }
}

/// Whether a report reached the shared Block The Junk database.
enum CommunityStatus: String, Codable {
    case shared, waiting, notShared

    var label: String {
        switch self {
        case .shared: "Shared"
        case .waiting: "Waiting to share"
        case .notShared: "Not shared"
        }
    }
}

enum SharingReason: String, Codable {
    case sharingOff, noSender, unsupportedSender, rejected, retryExpired, sharingTurnedOff, restored, previouslyShared, reset

    var label: String {
        switch self {
        case .sharingOff: "Private · Sharing was off"
        case .noSender: "Missing sender"
        case .unsupportedSender: "Unsupported sender"
        case .rejected: "Community submission rejected"
        case .retryExpired: "Delivery unconfirmed · Retries stopped"
        case .sharingTurnedOff: "Sharing stopped · Delivery unconfirmed"
        case .restored: "Restored · Sharing history unavailable"
        case .previouslyShared: "Shared before backup"
        case .reset: "Community history reset"
        }
    }
}

struct JunkReport: Codable, Identifiable, Equatable {
    var id: UUID
    var remoteID: Int?
    var createdAt: Date
    var kind: String
    var address: String
    var body: String
    var note: String
    var status: String
    var confirmation: String
    var source: String
    var community: CommunityStatus = .notShared
    var communityReviewDismissed = false
    var sharingReason: SharingReason?
    // Only a save with consent or explicit review may start a retry sequence.
    var sharingAttempts: Int?

    var blockableNumber: Int64? {
        guard kind != "email", let number = BlocklistBuilder.phoneNumber(from: address),
              number >= BlocklistBuilder.minimumBlockable else { return nil }
        return number
    }

    private var senderIssue: SharingReason? {
        let value = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty || value.lowercased() == "unknown" { return .noSender }
        switch kind.lowercased() {
        case "call", "text":
            let digits = value.filter(\.isNumber)
            guard value.count <= 320, value.range(of: #"^[+0-9().\s-]+$"#, options: .regularExpression) != nil,
                  digits.count == 10 || (digits.count == 11 && digits.first == "1")
                    || ((5...6).contains(digits.count) && !value.contains("+")) else { return .unsupportedSender }
        case "email":
            guard value.count <= 254, value.range(of: #"^[^@\s]+@[^@.\s]+(\.[^@.\s]+)+$"#, options: .regularExpression) != nil
            else { return .unsupportedSender }
        default: return .unsupportedSender
        }
        return nil
    }

    var canShare: Bool {
        community == .notShared && remoteID == nil && !hiddenFromLog && senderIssue == nil
            && sharingReason != .previouslyShared && sharingReason != .rejected
    }

    var offerReview: Bool { canShare && !communityReviewDismissed }

    var communityLabel: String {
        guard community == .notShared else { return community.label }
        return (senderIssue ?? sharingReason)?.label ?? "Sharing history unavailable"
    }

    mutating func prepareSharing(enabled: Bool) {
        guard community == .notShared, remoteID == nil, !hiddenFromLog else { return }
        sharingReason = senderIssue ?? (enabled ? nil : .sharingOff)
        if sharingReason == nil {
            community = .waiting
            sharingAttempts = 0
        }
    }

    mutating func recordFailure(retryable: Bool) {
        guard community == .waiting, let attempts = sharingAttempts else { return }
        if !retryable { stopSharing(.rejected) }
        else if attempts >= 19 { stopSharing(.retryExpired) }
        else { sharingAttempts = attempts + 1 }
    }

    mutating func stopSharing(_ reason: SharingReason) {
        guard community == .waiting else { return }
        community = .notShared
        sharingReason = reason
        sharingAttempts = nil
    }

    /// Destinations with a verified web confirmation or a system composer send result.
    var destinationsSent: [String] = []
    var carrierReportSentAt: Date?
    var destinationsAwaitingReceipt: [String] = []
    var destinationsReportedFiled: [String] = []
    var hiddenFromLog = false

    var retainsSubmission: Bool {
        community != .notShared || remoteID != nil || !destinationsSent.isEmpty
            || !destinationsAwaitingReceipt.isEmpty || !destinationsReportedFiled.isEmpty
    }

    var logRemovalTitle: String { retainsSubmission ? "Hide from log" : "Delete from log" }
    var logRemovalConfirmation: String { retainsSubmission ? "Hide entry" : "Delete entry" }
    var logRemovalMessage: String {
        retainsSubmission
            ? "This hides the entry on this iPhone. Your submission and filing history are retained."
            : "This permanently deletes the unsubmitted entry from this iPhone."
    }

    var headline: String { address.isEmpty ? "unknown" : address }

    enum CodingKeys: String, CodingKey {
        case id, remoteID, createdAt, kind, address, body, note, status, confirmation, source, community, destinationsSent
        case communityReviewDismissed
        case sharingAttempts = "communityAttempts"
        case sharingReason = "communityNotSharedReason"
        case carrierReportSentAt, destinationsAwaitingReceipt, destinationsReportedFiled, hiddenFromLog
    }
}

extension JunkReport {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        remoteID = try c.decodeIfPresent(Int.self, forKey: .remoteID)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "text"
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "new"
        confirmation = try c.decodeIfPresent(String.self, forKey: .confirmation) ?? ""
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "app"
        community = try c.decodeIfPresent(CommunityStatus.self, forKey: .community) ?? .notShared
        communityReviewDismissed = try c.decodeIfPresent(Bool.self, forKey: .communityReviewDismissed) ?? false
        sharingReason = try c.decodeIfPresent(String.self, forKey: .sharingReason).flatMap(SharingReason.init(rawValue:))
        sharingAttempts = try c.decodeIfPresent(Int.self, forKey: .sharingAttempts)
        // Older builds queued some history without a review. Require review if consent is unclear.
        if community == .waiting && sharingAttempts == nil { community = .notShared }
        // Older "done" markers could mean only that a webpage opened.
        destinationsSent = try c.decodeIfPresent([String].self, forKey: .destinationsSent) ?? []
        carrierReportSentAt = try c.decodeIfPresent(Date.self, forKey: .carrierReportSentAt)
        destinationsAwaitingReceipt = try c.decodeIfPresent([String].self, forKey: .destinationsAwaitingReceipt) ?? []
        destinationsReportedFiled = try c.decodeIfPresent([String].self, forKey: .destinationsReportedFiled) ?? []
        hiddenFromLog = try c.decodeIfPresent(Bool.self, forKey: .hiddenFromLog) ?? false
    }
}

struct Vault: Codable {
    var profile = Profile()
    var reports: [JunkReport] = []
    fileprivate var storageRevision: Data?
    var visibleReports: [JunkReport] { reports.filter { !$0.hiddenFromLog } }

    private enum CodingKeys: String, CodingKey { case profile, reports }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        profile = try container.decodeIfPresent(Profile.self, forKey: .profile) ?? Profile()
        reports = try container.decodeIfPresent([JunkReport].self, forKey: .reports) ?? []
    }
}

enum Intake {
    static func screenshotCaller(from url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2400,
              ] as CFDictionary) else { return nil }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        // Phone shows caller ID near the top. Never look through the transcript for a number.
        request.regionOfInterest = CGRect(x: 0, y: 0.72, width: 1, height: 0.23)
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return nil }

        let callers = Set((request.results ?? []).compactMap { observation -> String? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let line = candidate.string.replacingOccurrences(
                of: #"\s*[›❯>]\s*$"#, with: "", options: .regularExpression
            )
            return audioCaller(from: line)
        })
        return callers.count == 1 ? callers.first : nil
    }

    /// Every caller number found anywhere in a screenshot of a call history, normalized and
    /// de-duplicated, longest first. Unlike `screenshotCaller` this scans the whole image, so a
    /// screenshot of the Phone app's list yields every number on it. Short digit runs that are not
    /// blockable numbers (verification codes, extensions) are dropped. The image stays on device.
    static func screenshotCallers(from url: URL) -> [String] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3000,
              ] as CFDictionary) else { return [] }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return [] }

        var seen = Set<String>()
        var found: [String] = []
        for observation in request.results ?? [] {
            guard let line = observation.topCandidates(1).first?.string else { continue }
            // Strip trailing repeat-call counts like "(2)" that the Phone app shows on the same line.
            // Without this, "(843) 555-0142 (2)" becomes "+843****1422" (wrong number).
            let cleaned = line.replacingOccurrences(of: #"\s*\(\d+\)\s*$"#, with: "", options: .regularExpression)
            // Extract phone-shaped runs with a bounded pattern that matches US and international formats.
            // The pattern requires 10-15 digits total and doesn't capture trailing digits.
            let pattern = #"^(?:\+?1[\s.-]*)?\(?\d{3}\)?[\s.-]*\d{3}[\s.-]*\d{4}(?!\d)$|^\+\d{7,14}$"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            // Also try to find phone numbers embedded in longer text (for OCR lines with extra content).
            let embeddedPattern = #"(?:\+?1[\s.-]*)?\(?\d{3}\)?[\s.-]*\d{3}[\s.-]*\d{4}(?!\d)|\+\d{7,14}"#
            guard let embeddedRegex = try? NSRegularExpression(pattern: embeddedPattern) else { continue }
            
            var candidates: [String] = []
            // First try whole-line match (most reliable).
            if regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)) != nil {
                candidates.append(cleaned.trimmingCharacters(in: .whitespaces))
            } else {
                // Fall back to embedded matches.
                let matches = embeddedRegex.matches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned))
                for match in matches {
                    guard let tokenRange = Range(match.range, in: cleaned) else { continue }
                    candidates.append(String(cleaned[tokenRange]))
                }
            }
            
            for token in candidates {
                // A phone-shaped run; skip anything that is not a blockable number.
                guard token.range(of: #"[0-9]"#, options: .regularExpression) != nil,
                      let number = audioCaller(from: token) else { continue }
                if seen.insert(number).inserted { found.append(number) }
            }
        }
        return found.sorted { $0.count > $1.count }
    }

    static func contactNumbers(from data: Data) -> [String] {
        guard let contacts = try? CNContactVCardSerialization.contacts(with: data) else { return [] }
        return contactNumbers(from: contacts)
    }

    static func contactNumbers(from contacts: [CNContact]) -> [String] {
        var seen = Set<String>()
        return contacts.filter { $0.isKeyAvailable(CNContactPhoneNumbersKey) }
            .flatMap { $0.phoneNumbers }.compactMap { phone in
            let value = phone.value.stringValue
            let raw = value.lowercased().hasPrefix("tel:") ? String(value.dropFirst(4)) : value
            guard let number = BlocklistBuilder.phoneNumber(from: raw),
                  number >= BlocklistBuilder.minimumBlockable else { return nil }
            let normalized = "+\(number)"
            return seen.insert(normalized).inserted ? normalized : nil
        }
    }

    static func audioCaller(from title: String) -> String? {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let withoutExtension = name.replacingOccurrences(
            of: #"\.(m4a|mp3|wav|aac|caf|aiff)$"#,
            with: "", options: [.regularExpression, .caseInsensitive]
        )
        let numberText = withoutExtension.replacingOccurrences(
            of: #"^(?:voicemail from\s+|caller:\s*|tel:\s*)"#,
            with: "", options: [.regularExpression, .caseInsensitive]
        )
        .replacingOccurrences(of: #"[\u2010-\u2015\u2212]"#, with: "-", options: .regularExpression)
        .replacingOccurrences(of: #"[\u00a0\u202f]"#, with: " ", options: .regularExpression)
        guard numberText.range(of: #"^\d{4}-\d{2}-\d{2}(?:\D|$)"#, options: .regularExpression) == nil,
              let number = BlocklistBuilder.phoneNumber(from: numberText),
              number >= BlocklistBuilder.minimumBlockable else { return nil }
        return "+\(number)"
    }

    static func sharedAudioCaller(_ provider: NSItemProvider, title: String?, caption: String?) async -> String? {
        for candidate in [provider.suggestedName, title, caption].compactMap({ $0 }) {
            if let caller = audioCaller(from: candidate) { return caller }
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            let caller: String? = await withCheckedContinuation { continuation in
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url = item as? URL
                    continuation.resume(returning: url.flatMap { $0.isFileURL ? audioCaller(from: $0.lastPathComponent) : nil })
                }
            }
            if let caller { return caller }
        }

        guard let audioType = provider.registeredTypeIdentifiers.first(where: {
            UTType($0)?.conforms(to: .audio) == true
        }) else { return nil }
        return await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: audioType) { url, _ in
                continuation.resume(returning: url.flatMap { audioCaller(from: $0.lastPathComponent) })
            }
        }
    }

    static func parse(_ raw: String, hint: String = "auto") -> (kind: String, address: String, text: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var kind = hint.lowercased()
        var address = ""
        if let mail = text.range(of: #"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, options: [.regularExpression, .caseInsensitive]) {
            address = String(text[mail])
            if kind == "auto" || kind == "text" || kind == "call" { kind = "email" }
        }
        if address.isEmpty, text.range(of: #"^\d{5,6}$"#, options: .regularExpression) != nil {
            address = text
            if kind == "auto" { kind = "text" }
        }
        if address.isEmpty, let phone = text.range(of: #"\+?\d[\d\s().-]{6,}\d"#, options: .regularExpression) {
            let found = String(text[phone])
            address = cleanNumber(found)
            if kind == "auto" {
                let leftover = text.replacingOccurrences(of: found, with: "")
                let letters = leftover.filter { $0.isLetter || $0.isNumber }
                kind = letters.count <= 6 ? "call" : "text"
            }
        }
        if address.isEmpty, let url = text.range(of: #"https?://[^\s/]+"#, options: [.regularExpression, .caseInsensitive]) {
            address = String(text[url]).replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
            if kind == "auto" { kind = "text" }
        }
        if address.isEmpty { address = "unknown" }
        if kind == "auto" { kind = address.contains("@") ? "email" : "text" }
        return (kind, address, text)
    }

    static func cleanNumber(_ raw: String) -> String {
        let digits = raw.filter { $0.isNumber || $0 == "+" }
        if digits.hasPrefix("+1"), digits.count == 12 { return digits }
        if digits.count == 11, digits.hasPrefix("1") { return "+" + digits }
        if digits.count == 10 { return "+1" + digits }
        return digits
    }
}

enum ComplaintText {
    static let fccFooter = [
        "File at https://consumercomplaints.fcc.gov/hc/en-us/requests/new?ticket_form_id=39744",
        "Issue: Unwanted calls/texts. Sub-issue: All other unwanted calls/texts.",
    ]

    static func packet(report: JunkReport, profile: Profile, sameSender: Int, communitySummary: String? = nil, footer: [String] = fccFooter) -> String {
        let kindWord = ["call": "phone call", "text": "text message", "email": "email"][report.kind] ?? report.kind
        let when = report.createdAt.formatted(date: .long, time: .shortened)
        let body = report.body.count > 600 ? String(report.body.prefix(600)) + " ..." : report.body
        var lines = [
            "UNWANTED COMMUNICATION COMPLAINT",
            String(repeating: "=", count: 40),
            "Complainant: \(profile.name.isEmpty ? "[your name]" : profile.name)",
            "Address: \(profile.street.isEmpty ? "[street]" : profile.street), \(profile.city.isEmpty ? "[city]" : profile.city), \(profile.state) \(profile.zip)",
            "Phone: \(profile.phone.isEmpty ? "[phone]" : profile.phone)   Email: \(profile.email.isEmpty ? "[email]" : profile.email)",
            "",
            "Date/time received: \(when)",
            "Type: unwanted \(kindWord)",
            "Sender / originating number or address: \(report.address)",
            "Reports from this sender in my log: \(sameSender)",
            "",
            "Description:",
            "On \(when) I logged an unwanted \(kindWord) from \(report.address).",
        ]
        if let communitySummary { lines += ["", communitySummary] }
        if !body.isEmpty {
            lines += ["", "Content as received:", "\"\(body.replacingOccurrences(of: "\"", with: "'"))\""]
        }
        if !report.note.isEmpty {
            lines += ["", "Additional information: \(report.note)"]
        }
        lines += [
            "",
            "Requested action: add this sender to the record for enforcement under the Telephone Consumer Protection Act and the Truth in Caller ID Act.",
        ]
        if !footer.isEmpty { lines += [""] + footer }
        return lines.joined(separator: "\n")
    }
}

struct NativeCommunication: Hashable {
    static let source = "native-report"
    let kind: String
    let sender: String?
    let receivedAt: Date
    let body: String?

    var address: String {
        guard let sender = sender?.trimmingCharacters(in: .whitespacesAndNewlines), !sender.isEmpty else {
            return "unknown"
        }
        if sender.range(of: #"^\+?[0-9(). -]*[0-9][0-9(). -]*$"#, options: .regularExpression) != nil {
            return Intake.cleanNumber(sender)
        }
        return sender.lowercased()
    }
}

enum JunkStore {
    private static let lock = NSRecursiveLock()
    /// Team keychain group. The App Store profiles allow 37Y7346V62.*, so the app and the share extension can share the log without an App Group.
    private static let accessGroup = "37Y7346V62.net.sitekings.reportthejunk"
    private static let service = "net.sitekings.reportthejunk.vault"
    /// Set in demo mode (and tests) so nothing touches the real Keychain vault.
    private static var memoryVault: Vault?

    static func useMemory(_ vault: Vault) {
        lock.lock()
        memoryVault = vault
        lock.unlock()
    }

    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ReportTheJunk", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("vault.json")
    }

    static func load() -> Vault {
        lock.lock()
        defer { lock.unlock() }
        if let memoryVault { return memoryVault }
        let stored = keychainRead()
        if let stored, var vault = try? JSONDecoder.iso.decode(Vault.self, from: stored.data) {
            vault.storageRevision = stored.revision
            // Earlier builds also kept a readable copy on disk.
            try? LocalFiles.remove(fileURL)
            return vault
        }
        guard let data = try? Data(contentsOf: fileURL),
              var vault = try? JSONDecoder.iso.decode(Vault.self, from: data) else {
            return Vault()
        }
        // Migrate only when no Keychain item exists. A concurrent erase may create an empty vault.
        if stored == nil, writeVault(data, replacing: nil) == errSecSuccess {
            try? LocalFiles.remove(fileURL)
            return load()
        }
        vault.storageRevision = stored?.revision
        return vault
    }

    @discardableResult
    private static func save(_ vault: Vault, rotateRevision: Bool = false) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if memoryVault != nil {
            memoryVault = vault
            return true
        }
        guard let data = try? JSONEncoder.iso.encode(vault) else { return false }
        let status = writeVault(data, replacing: vault.storageRevision, rotateRevision: rotateRevision)
        if status == errSecSuccess {
            try? LocalFiles.remove(fileURL)
            return true
        }
        // A revision mismatch means an erase or reset won the race. Only unsigned builds
        // without Keychain access may save to a private fallback file.
        guard status == errSecMissingEntitlement else { return false }
        do {
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var url = fileURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }

    private static func keychainQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "vault",
            kSecAttrAccessGroup as String: accessGroup,
        ]
    }

    private static func keychainRead(migrateLegacy: Bool = true) -> (data: Data, revision: Data)? {
        var query = keychainQuery()
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let attributes = item as? [String: Any],
              let data = attributes[kSecValueData as String] as? Data else { return nil }
        if let revision = attributes[kSecAttrGeneric as String] as? Data, !revision.isEmpty {
            return (data, revision)
        }
        guard migrateLegacy else { return nil }
        // Upgrade old items in place without writing any report data.
        let identity = keychainQuery()
        let revision = [kSecAttrGeneric as String: revisionToken()]
        guard SecItemUpdate(identity as CFDictionary, revision as CFDictionary) == errSecSuccess else { return nil }
        return keychainRead(migrateLegacy: false)
    }

    private static func revisionToken() -> Data { Data(UUID().uuidString.utf8) }

    private static func writeVault(_ data: Data, replacing revision: Data?, rotateRevision: Bool = false) -> OSStatus {
        var query = keychainQuery()
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrGeneric as String: rotateRevision ? revisionToken() : (revision ?? revisionToken()),
        ]
        guard let revision else {
            query.merge(attributes) { _, new in new }
            return SecItemAdd(query as CFDictionary, nil)
        }
        query[kSecAttrGeneric as String] = revision
        return SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }

    /// The system's classification extension saves evidence locally. Agency filing takes place in the app.
    static func addNativeCommunications(_ evidence: [NativeCommunication]) -> Bool {
        guard !evidence.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }
        var vault = load()
        for item in evidence {
            let text = item.body ?? ""
            guard !vault.reports.contains(where: {
                $0.source == NativeCommunication.source && $0.kind == item.kind
                    && $0.address == item.address && $0.body == text
                    && abs($0.createdAt.timeIntervalSince(item.receivedAt)) < 1
            }) else { continue }
            vault.reports.insert(JunkReport(
                id: UUID(), remoteID: nil, createdAt: item.receivedAt, kind: item.kind,
                address: item.address, body: text, note: "", status: "new", confirmation: "",
                source: NativeCommunication.source
            ), at: 0)
        }
        if memoryVault != nil {
            memoryVault = vault
            return true
        }
        guard let data = try? JSONEncoder.iso.encode(vault) else { return false }
        return writeVault(data, replacing: vault.storageRevision) == errSecSuccess
    }

    @discardableResult
    static func add(raw: String, hint: String, note: String, source: String) -> JunkReport {
        let parsed = Intake.parse(raw, hint: hint)
        return insert(kind: parsed.kind, address: parsed.address, body: parsed.text, note: note, source: source)
    }

    @discardableResult
    static func addSharedAudio(caller: String?) -> JunkReport {
        insert(kind: "call", address: caller ?? "unknown",
               body: "Shared audio. The recording stays in its original app.", note: "", source: "share")
    }

    static func addSharedContact(caller: String) -> JunkReport {
        insert(kind: "call", address: caller,
               body: "Number imported from a shared contact card.", note: "", source: "share")
    }

    static func addSharedScreenshot(caller: String) -> JunkReport {
        insert(kind: "call", address: caller,
               body: "Caller number confirmed from a shared screenshot.", note: "", source: "share")
    }

    private static func insert(kind: String, address: String, body: String, note: String, source: String) -> JunkReport {
        lock.lock()
        defer { lock.unlock() }
        var vault = load()
        var report = JunkReport(
            id: UUID(),
            remoteID: nil,
            createdAt: Date(),
            kind: kind,
            address: address,
            body: body,
            note: note,
            status: "new",
            confirmation: "",
            source: source
        )
        report.prepareSharing(enabled: SettingsStore.load().communityEnabled)
        vault.reports.insert(report, at: 0)
        save(vault)
        return report
    }

    /// Adds reports from a backup, keeping what is already here. Returns how many were new.
    static func merge(_ reports: [JunkReport]) -> Int {
        lock.lock()
        defer { lock.unlock() }
        var vault = load()
        let known = Set(vault.reports.map(\.id))
        let added = reports.filter { !known.contains($0.id) }
        guard !added.isEmpty else { return 0 }
        vault.reports = (vault.reports + added).sorted { $0.createdAt > $1.createdAt }
        return save(vault) ? added.count : 0
    }

    static func saveProfile(_ profile: Profile) {
        lock.lock()
        defer { lock.unlock() }
        var vault = load()
        vault.profile = profile
        save(vault)
    }

    static func eraseVault() throws {
        lock.lock()
        defer { lock.unlock() }
        if memoryVault != nil {
            memoryVault = Vault()
            return
        }
        try LocalFiles.remove(fileURL)
        let data = try JSONEncoder.iso.encode(Vault())
        // Keep an empty item with a new revision. A suspended extension holding an old
        // snapshot cannot write it back over this item or recreate it with SecItemAdd.
        let query = keychainQuery()
        let replacement: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrGeneric as String: revisionToken(),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, replacement as CFDictionary)
        if status == errSecItemNotFound {
            status = writeVault(data, replacing: nil)
            if status == errSecDuplicateItem {
                status = SecItemUpdate(query as CFDictionary, replacement as CFDictionary)
            }
        }
        guard status == errSecSuccess else { throw LocalEraseError.keychain(status) }
    }

    static func resetSharingHistory() throws {
        lock.lock()
        defer { lock.unlock() }
        var vault = load()
        for i in vault.reports.indices where vault.reports[i].community != .notShared || vault.reports[i].remoteID != nil {
            vault.reports[i].community = .notShared
            vault.reports[i].remoteID = nil
            vault.reports[i].sharingAttempts = nil
            vault.reports[i].sharingReason = .reset
        }
        guard save(vault, rotateRevision: true) else { throw LocalEraseError.storageChanged }
    }

    static func stopPendingShares() {
        lock.lock()
        defer { lock.unlock() }
        var vault = load()
        for index in vault.reports.indices { vault.reports[index].stopSharing(.sharingTurnedOff) }
        save(vault)
    }

    static func report(id: UUID) -> JunkReport? {
        load().reports.first { $0.id == id }
    }

    /// Applies a change to one stored report, reading the latest vault first.
    static func modify(id: UUID, _ change: (inout JunkReport) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var vault = load()
        guard let idx = vault.reports.firstIndex(where: { $0.id == id }) else { return }
        change(&vault.reports[idx])
        save(vault)
    }

    /// Pending and submitted evidence can be hidden locally. It stays available for receipts and blocking.
    @discardableResult
    static func removeFromLog(id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        var vault = load()
        guard let index = vault.reports.firstIndex(where: { $0.id == id }) else { return false }
        let shouldDelete = !vault.reports[index].retainsSubmission
        if shouldDelete {
            vault.reports.remove(at: index)
        } else {
            vault.reports[index].hiddenFromLog = true
        }
        save(vault)
        return shouldDelete
    }
}

extension JSONDecoder {
    static let iso: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

extension JSONEncoder {
    static let iso: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
}
