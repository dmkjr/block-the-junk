import Foundation
import Security

/// Text filtering choices. Stored on this iPhone; filtering happens on this iPhone and nothing is sent anywhere.
struct MessageFilterSettings: Codable, Equatable {
    static let key = "message-filter.v1"
    static let maxKeywords = 50

    var scamPatterns = true
    var political = false
    var emailSenders = false
    var keywords: [String] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scamPatterns = try c.decodeIfPresent(Bool.self, forKey: .scamPatterns) ?? true
        political = try c.decodeIfPresent(Bool.self, forKey: .political) ?? false
        emailSenders = try c.decodeIfPresent(Bool.self, forKey: .emailSenders) ?? false
        keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
    }

    /// Two characters is the shortest phrase worth matching; anything shorter would hide ordinary texts.
    static func cleanKeyword(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (2...60).contains(value.count) ? value : nil
    }

    mutating func addKeyword(_ raw: String) -> Bool {
        guard let value = Self.cleanKeyword(raw), !keywords.contains(value), keywords.count < Self.maxKeywords else { return false }
        keywords.append(value)
        return true
    }

    static func load(backing: KeyValueBacking = SharedStorage.backing) -> MessageFilterSettings {
        guard let data = backing.data(for: key),
              let value = try? JSONDecoder().decode(MessageFilterSettings.self, from: data) else { return .init() }
        return value
    }

    static func save(_ value: MessageFilterSettings, backing: KeyValueBacking = SharedStorage.backing) {
        backing.set(try? JSONEncoder().encode(value), for: key)
    }
}

/// What the filter knows about senders. Built from the same lists Call Protection uses.
struct MessageFilterLists {
    var allowed: Set<Int64> = []
    var blocked: Set<Int64> = []
    var suspected: Set<Int64> = []
    var prefixes: Set<Int64> = []
    /// Senders of texts the user reported, normalized.
    var reportedSenders: Set<String> = []

    static func load() -> MessageFilterLists {
        let settings = SettingsStore.load()
        let labels = ScreeningLabelsStore.load(ScreeningLabelsStore.directoryKey)
        return MessageFilterLists(
            allowed: settings.allowedCallNumbers,
            blocked: Set(BlocklistStore.load().numbers),
            suspected: Set((labels?.expiresAt ?? .distantPast) > Date() ? labels?.numbers ?? [] : []),
            prefixes: BlockedPrefixes.active(settings.blockedPrefixes),
            reportedSenders: Set(JunkStore.load().reports.filter { $0.kind == "text" }.map { MessageFilter.normalize($0.address) })
        )
    }
}

enum MessageFilter {
    enum Verdict: Equatable {
        case allow(Reason), junk(Reason)
        var isJunk: Bool { if case .junk = self { true } else { false } }
    }

    enum Reason: String {
        case alwaysAllow, noMatch, verificationCode, officialLink
        case reportedSender, blockedNumber, blockedPrefix, keyword, scamPattern, political, emailSender

        var explanation: String {
            switch self {
            case .alwaysAllow: "The sender is on your Always Allow list."
            case .noMatch: "Nothing in this text matched your filters."
            case .verificationCode: "It looks like a verification code, so it is never filtered by scam patterns."
            case .officialLink: "Its links go to an official site."
            case .reportedSender: "You reported a text from this sender."
            case .blockedNumber: "The sender is in your block list."
            case .blockedPrefix: "The sender is in a number range you block."
            case .keyword: "It contains one of your blocked phrases."
            case .scamPattern: "It matches a known scam pattern."
            case .political: "It looks like political fundraising."
            case .emailSender: "It was sent from an email address."
            }
        }
    }

    static func normalize(_ sender: String) -> String {
        if let number = BlocklistBuilder.phoneNumber(from: sender) { return "+\(number)" }
        return sender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func classify(sender: String?, body: String?, settings: MessageFilterSettings, lists: MessageFilterLists) -> Verdict {
        let rawSender = sender ?? ""
        let text = (body ?? "").lowercased()
        let number = BlocklistBuilder.phoneNumber(from: rawSender)

        if let number, lists.allowed.contains(number) { return .allow(.alwaysAllow) }
        let normalized = normalize(rawSender)
        if !normalized.isEmpty, normalized != "unknown", lists.reportedSenders.contains(normalized) { return .junk(.reportedSender) }
        if let number {
            if lists.blocked.contains(number) { return .junk(.blockedNumber) }
            if lists.prefixes.contains(BlockedPrefixes.prefix(of: number)) { return .junk(.blockedPrefix) }
        }
        if settings.keywords.contains(where: text.contains) { return .junk(.keyword) }
        if settings.emailSenders, rawSender.contains("@") { return .junk(.emailSender) }

        let hosts = linkHosts(in: body ?? "")
        // Losing a sign-in code is worse than seeing a spam text.
        if hosts.isEmpty, isVerificationCode(text) { return .allow(.verificationCode) }
        if settings.political, isPolitical(text, hosts: hosts) { return .junk(.political) }
        guard settings.scamPatterns, !hosts.isEmpty || asksToReplyForLink(text) else { return .allow(.noMatch) }
        if !hosts.isEmpty, hosts.allSatisfy(isOfficial) { return .allow(.officialLink) }

        let lure = lures.contains(where: text.contains)
        let pressure = pressures.contains(where: text.contains)
        let badLink = hosts.contains(where: isSuspicious)
        let suspectedSender = number.map(lists.suspected.contains) ?? false
        if (lure && badLink) || (lure && pressure && (suspectedSender || asksToReplyForLink(text))) || (suspectedSender && badLink) {
            return .junk(.scamPattern)
        }
        return .allow(.noMatch)
    }

    // MARK: Signals

    private static let lures = [
        "package", "parcel", "delivery", "usps", "fedex", "ups ", "dhl", "toll", "e-zpass", "ezpass", "sunpass", "fastrak",
        "unpaid", "account", "bank", "payment", "refund", "irs", "stimulus", "prize", "winner", "gift card", "crypto", "bitcoin",
        "invest", "loan", "warranty", "medicare", "social security", "netflix", "paypal", "apple id", "icloud", "amazon",
        "job offer", "remote job", "part-time", "recruit", "dmv", "traffic ticket", "fine ",
    ]
    private static let pressures = [
        "immediately", "urgent", "within 12 hours", "within 24 hours", "within 48 hours", "suspended", "locked", "final notice",
        "last notice", "avoid", "late fee", "expire", "act now", "verify your", "confirm your", "update your", "on hold", "overdue",
        "penalt", "legal action", "unable to deliver", "reschedule",
    ]
    private static let shorteners: Set<String> = [
        "bit.ly", "tinyurl.com", "t.ly", "is.gd", "cutt.ly", "rb.gy", "ow.ly", "shorturl.at", "rebrand.ly", "goo.su", "s.id", "tiny.cc",
    ]
    private static let riskyEndings: Set<String> = [
        "top", "xyz", "vip", "icu", "cc", "click", "cyou", "sbs", "cfd", "win", "bond", "lol", "live", "shop", "buzz", "rest", "monster",
        "quest", "loan", "work", "fit", "pw", "tk", "ml", "ga", "cf", "gq", "ru", "cn",
    ]
    /// Brands scammers imitate, with the sites that really belong to them.
    private static let brands: [String: [String]] = [
        "usps": ["usps.com"], "fedex": ["fedex.com"], "dhl": ["dhl.com"], "amazon": ["amazon.com", "amzn.to"],
        "paypal": ["paypal.com"], "netflix": ["netflix.com"], "icloud": ["icloud.com", "apple.com"], "appleid": ["apple.com"],
        "ezpass": ["e-zpassny.com", "ezpassnj.com", "ezpassva.com", "ezpassoh.com", "ezpassmd.com"], "sunpass": ["sunpass.com"],
        "wellsfargo": ["wellsfargo.com"], "bankofamerica": ["bankofamerica.com"], "coinbase": ["coinbase.com"],
        "venmo": ["venmo.com"], "zelle": ["zellepay.com"], "walmart": ["walmart.com"],
    ]
    private static let officialSites: Set<String> = Set(brands.values.joined()).union([
        "ups.com", "chase.com", "citi.com", "capitalone.com", "apple.com", "google.com", "microsoft.com", "costco.com", "target.com",
        "cvs.com", "walgreens.com", "verizon.com", "att.com", "t-mobile.com",
    ])

    static func linkHosts(in text: String) -> [String] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let url = match.url, url.scheme?.hasPrefix("http") == true, let host = url.host?.lowercased() else { return nil }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
    }

    private static func belongs(_ host: String, to site: String) -> Bool { host == site || host.hasSuffix("." + site) }

    static func isOfficial(_ host: String) -> Bool {
        host.hasSuffix(".gov") || host.hasSuffix(".mil") || host.hasSuffix(".edu") || officialSites.contains { belongs(host, to: $0) }
    }

    static func isSuspicious(_ host: String) -> Bool {
        if isOfficial(host) { return false }
        if shorteners.contains(host) || host.contains("xn--") { return true }
        if host.range(of: #"^\d{1,3}(\.\d{1,3}){3}$"#, options: .regularExpression) != nil { return true }
        if let ending = host.split(separator: ".").last, riskyEndings.contains(String(ending)) { return true }
        let squeezed = host.replacingOccurrences(of: "-", with: "")
        return brands.keys.contains(where: squeezed.contains)
    }

    static func isVerificationCode(_ text: String) -> Bool {
        text.range(of: #"\b(\d{4,8}|\d{3}[- ]\d{3})\b"#, options: .regularExpression) != nil
            && ["code", "otp", "passcode", "one-time", "verification", "2fa", "pin"].contains(where: text.contains)
    }

    /// "Reply Y, then reopen the message to activate the link": the trick that gets past iMessage link blocking.
    static func asksToReplyForLink(_ text: String) -> Bool {
        text.range(of: #"reply\s+["'“‘]?(y|1|yes)["'”’]?\b"#, options: .regularExpression) != nil
            && (text.contains("link") || text.contains("safari") || text.contains("reopen"))
    }

    private static func isPolitical(_ text: String, hosts: [String]) -> Bool {
        if hosts.contains(where: { belongs($0, to: "actblue.com") || belongs($0, to: "winred.com") }) { return true }
        let asks = ["chip in", "donate", "donation", "contribute", "pitch in", "match your gift"].contains(where: text.contains)
        let campaign = ["campaign", "election", "ballot", "senate", "congress", "governor", "democrat", "republican", "maga", "voter"]
            .contains(where: text.contains)
        return asks && campaign
    }
}

extension SharedStorage {
    /// The filter must tell "nothing saved yet" apart from "can't read it" so a locked or missing
    /// Keychain never hides a text from someone on the Always Allow list.
    static var isReadable: Bool {
        if AppEnvironment.isOffline { return true }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "net.sitekings.reportthejunk.community",
            kSecAttrAccount as String: SettingsStore.key,
            kSecAttrAccessGroup as String: "37Y7346V62.net.sitekings.reportthejunk",
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }
}
