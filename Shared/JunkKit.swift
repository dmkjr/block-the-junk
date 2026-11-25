import Foundation

enum ServiceEndpoint {
    // Reversible masking keeps the full address out of source literals and string tables.
    static let baseURL: URL = {
        let mask: [UInt8] = [0x71, 0xc4, 0x39, 0xab, 0x85, 0x5e, 0x26, 0xd3, 0x98, 0x4b, 0xf6]
        let bytes: [UInt8] = [
            0x19, 0xb0, 0x4d, 0xdb, 0xbf, 0x71, 0x09, 0xbe, 0xf9, 0x28, 0xdb, 0x43,
            0xea, 0x4a, 0xc5, 0xea, 0x29, 0x0b, 0xa3, 0xf1, 0x25, 0x93, 0x12, 0xab,
            0x57, 0xce, 0xab, 0x2a, 0x55, 0xfd, 0xf6, 0x2e, 0x82, 0x4b, 0xfc, 0x0e,
            0x92, 0xb4,
        ]
        let decoded = bytes.enumerated().map { $0.element ^ mask[$0.offset % mask.count] }
        return URL(string: String(decoding: decoded, as: UTF8.self))!
    }()

    static func matchesLegacyAddress(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.caseInsensitiveCompare(baseURL.absoluteString) == .orderedSame
            || trimmed.caseInsensitiveCompare(baseURL.absoluteString + "/") == .orderedSame
    }
}

struct Profile: Codable, Equatable {
    var first = ""
    var last = ""
    var street = ""
    var city = ""
    var state = ""
    var zip = ""
    var phone = ""
    var email = ""
    var token = ""

    var name: String { "\(first) \(last)".trimmingCharacters(in: .whitespaces) }
    var readyForFCC: Bool {
        [first, last, street, city, state, zip, phone, email].allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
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

    var headline: String { address.isEmpty ? "unknown" : address }
}

struct Vault: Codable {
    var profile = Profile()
    var reports: [JunkReport] = []

    private enum CodingKeys: String, CodingKey { case profile, reports }
    private enum LegacyProfileKeys: String, CodingKey { case serverURL }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        profile = try container.decode(Profile.self, forKey: .profile)
        reports = try container.decode([JunkReport].self, forKey: .reports)
        let legacyProfile = try container.nestedContainer(keyedBy: LegacyProfileKeys.self, forKey: .profile)
        if let address = try? legacyProfile.decode(String.self, forKey: .serverURL),
           !ServiceEndpoint.matchesLegacyAddress(address) {
            // Credentials and report identifiers belong to the old service.
            profile.token = ""
            for index in reports.indices {
                reports[index].remoteID = nil
            }
        }
    }
}

enum Intake {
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
    static func packet(report: JunkReport, profile: Profile, sameSender: Int) -> String {
        let kindWord = ["call": "phone call", "text": "text message", "email": "email"][report.kind] ?? report.kind
        let when = report.createdAt.formatted(date: .long, time: .shortened)
        let body = report.body.count > 600 ? String(report.body.prefix(600)) + " ..." : report.body
        var lines = [
            "UNWANTED COMMUNICATION COMPLAINT",
            String(repeating: "=", count: 40),
            "Complainant: \(profile.name.isEmpty ? "[your name]" : profile.name)",
            "Address: \(profile.street), \(profile.city), \(profile.state) \(profile.zip)",
            "Phone: \(profile.phone.isEmpty ? "[phone]" : profile.phone)   Email: \(profile.email.isEmpty ? "[email]" : profile.email)",
            "",
            "Date/time received: \(when)",
            "Type: unwanted \(kindWord)",
            "Sender / originating number or address: \(report.address)",
            "Reports from this sender in my log: \(sameSender)",
            "",
            "Description:",
            "On \(when) I received an unwanted \(kindWord) from \(report.address). I did not consent to receive this communication and I have no business relationship with the sender.",
        ]
        if !body.isEmpty {
            lines += ["", "Content as received:", "\"\(body.replacingOccurrences(of: "\"", with: "'"))\""]
        }
        if !report.note.isEmpty {
            lines += ["", "Additional information: \(report.note)"]
        }
        lines += [
            "",
            "Requested action: add this sender to the record for enforcement under the Telephone Consumer Protection Act and the Truth in Caller ID Act.",
            "",
            "File at https://consumercomplaints.fcc.gov/hc/en-us/requests/new?ticket_form_id=39744",
            "Issue: Unwanted calls/texts. Sub-issue: All other unwanted calls/texts.",
        ]
        return lines.joined(separator: "\n")
    }
}

enum JunkStore {
    private static let lock = NSLock()
    /// Team keychain group. The App Store profiles allow 37Y7346V62.*, so the app and the share extension can share the log without an App Group.
    private static let accessGroup = "37Y7346V62.net.sitekings.reportthejunk"
    private static let service = "net.sitekings.reportthejunk.vault"

    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ReportTheJunk", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("vault.json")
    }

    static func load() -> Vault {
        lock.lock()
        defer { lock.unlock() }
        if let data = keychainRead(), let vault = try? JSONDecoder.iso.decode(Vault.self, from: data) {
            return vault
        }
        guard let data = try? Data(contentsOf: fileURL),
              let vault = try? JSONDecoder.iso.decode(Vault.self, from: data) else {
            return Vault()
        }
        keychainWrite(data)
        return vault
    }

    static func save(_ vault: Vault) {
        lock.lock()
        defer { lock.unlock() }
        let data = (try? JSONEncoder.iso.encode(vault)) ?? Data()
        keychainWrite(data)
        try? data.write(to: fileURL, options: .atomic)
    }

    private static func keychainQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "vault",
            kSecAttrAccessGroup as String: accessGroup,
        ]
    }

    private static func keychainRead() -> Data? {
        var query = keychainQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    private static func keychainWrite(_ data: Data) {
        let query = keychainQuery()
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    @discardableResult
    static func add(raw: String, hint: String, note: String, source: String) -> JunkReport {
        let parsed = Intake.parse(raw, hint: hint)
        var vault = load()
        let report = JunkReport(
            id: UUID(),
            remoteID: nil,
            createdAt: Date(),
            kind: parsed.kind,
            address: parsed.address,
            body: parsed.text,
            note: note,
            status: "new",
            confirmation: "",
            source: source
        )
        vault.reports.insert(report, at: 0)
        save(vault)
        return report
    }

    static func update(_ report: JunkReport) {
        var vault = load()
        guard let idx = vault.reports.firstIndex(where: { $0.id == report.id }) else { return }
        vault.reports[idx] = report
        save(vault)
    }
}

private extension JSONDecoder {
    static let iso: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

private extension JSONEncoder {
    static let iso: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
}
