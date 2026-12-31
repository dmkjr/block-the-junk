import Foundation

struct BlocklistSnapshot: Codable, Equatable {
    var numbers: [Int64]
    var updatedAt: Date

    static let empty = BlocklistSnapshot(numbers: [], updatedAt: .distantPast)
}

enum BlocklistBuilder {
    static func phoneNumber(from raw: String) -> Int64? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let allowed = CharacterSet(charactersIn: "+-(). ").union(.decimalDigits)
        guard trimmed.unicodeScalars.allSatisfy(allowed.contains) else { return nil }

        let digits = trimmed.filter(\.isNumber)
        let normalized: String
        if digits.count == 10 {
            normalized = "1" + digits
        } else if digits.count == 11 || (trimmed.hasPrefix("+") && (10...15).contains(digits.count)) {
            normalized = digits
        } else {
            return nil
        }
        return Int64(normalized)
    }

    /// Smallest value with 10 digits. Shorter numbers (N11, short codes) are never blocked.
    static let minimumBlockable: Int64 = 1_000_000_000

    static func localNumbers(_ reports: [JunkReport]) -> [Int64] {
        reports
            .filter { $0.kind.lowercased() == "call" && $0.source != NativeCommunication.source }
            .compactMap { phoneNumber(from: $0.address) }
    }

    /// CallKit needs entries ascending and unique.
    static func merge(_ lists: [Int64]...) -> [Int64] {
        Array(Set(lists.joined().filter { $0 >= minimumBlockable })).sorted()
    }

    static func screening(local: [Int64], community: [Int64], suspected: [Int64], allowed: Set<Int64>, prefixes: Set<Int64> = [])
        -> (blocked: [Int64], identified: [Int64]) {
        let blocked = merge(local, community).filter { !allowed.contains($0) }
        let excluded = allowed.union(blocked)
        let active = BlockedPrefixes.active(prefixes)
        let identified = merge(suspected).filter {
            !excluded.contains($0) && !active.contains(BlockedPrefixes.prefix(of: $0))
        }
        return (blocked, identified)
    }

    static func numbers(local reports: [JunkReport], remote: [String]) -> [Int64] {
        merge(localNumbers(reports), remote.compactMap(phoneNumber(from:)))
    }
}

/// The community blocklist last fetched from `/v1/blocklist`.
struct CommunityBlocklistCache: Codable, Equatable {
    var numbers: [Int64]
    var fetchedAt: Date

    static let empty = CommunityBlocklistCache(numbers: [], fetchedAt: .distantPast)
    static let maxAge: TimeInterval = 6 * 60 * 60

    func isStale(now: Date = Date()) -> Bool {
        now.timeIntervalSince(fetchedAt) >= Self.maxAge
    }
}

/// Number lists live in the shared team Keychain group (the same one SharedStorage uses), so the app,
/// Shortcuts and the Call Directory extension read them without an App Group.
/// Encoding: 8-byte little-endian timestamp (seconds since 1970, Double bits) followed by Int64 numbers.
enum NumberListCodec {
    /// Upper bound so one Keychain item stays under ~1.6 MB.
    static let maxNumbers = 200_000

    static func encode(_ numbers: [Int64], date: Date) -> Data {
        var data = Data(capacity: 8 * (numbers.count + 1))
        var stamp = date.timeIntervalSince1970.bitPattern.littleEndian
        withUnsafeBytes(of: &stamp) { data.append(contentsOf: $0) }
        for n in numbers.prefix(maxNumbers) {
            var v = n.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        return data
    }

    static func decode(_ data: Data) -> (numbers: [Int64], date: Date)? {
        guard data.count >= 8, data.count % 8 == 0 else { return nil }
        let words: [UInt64] = data.withUnsafeBytes { raw in
            (0..<(data.count / 8)).map { UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 8, as: UInt64.self)) }
        }
        let date = Date(timeIntervalSince1970: Double(bitPattern: words[0]))
        return (words.dropFirst().map { Int64(bitPattern: $0) }, date)
    }
}

enum CommunityBlocklistStore {
    static let key = "community-blocklist.v2"

    static func load(backing: KeyValueBacking = SharedStorage.backing) -> CommunityBlocklistCache {
        guard let data = backing.data(for: key), let decoded = NumberListCodec.decode(data) else { return .empty }
        return CommunityBlocklistCache(numbers: decoded.numbers, fetchedAt: decoded.date)
    }

    static func save(_ cache: CommunityBlocklistCache, backing: KeyValueBacking = SharedStorage.backing) {
        backing.set(NumberListCodec.encode(BlocklistBuilder.merge(cache.numbers), date: cache.fetchedAt), for: key)
    }
}

/// Number ranges ("neighbor spoofing"): +1 area code + exchange, 10,000 numbers each.
enum BlockedPrefixes {
    static let size: Int64 = 10_000
    /// Call Directory extensions have little memory, so the number of ranges is capped.
    static let maxCount = 10

    /// 18435550123 -> 1843555
    static func prefix(of number: Int64) -> Int64 { number / size }

    /// Accepts "843 555", "(843) 555", "+1 843-555" or a full number in the range.
    static func parse(_ raw: String) -> Int64? {
        let allowed = CharacterSet(charactersIn: "+-(). ").union(.decimalDigits)
        guard raw.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        var digits = raw.filter(\.isNumber)
        if digits.count == 7 || digits.count == 11, digits.hasPrefix("1") { digits.removeFirst() }
        if digits.count == 10 { digits = String(digits.prefix(6)) }
        guard digits.range(of: "^[2-9](?!11)[0-9]{2}[2-9](?!11)[0-9]{2}$", options: .regularExpression) != nil else { return nil }
        // Toll-free ranges carry banks, pharmacies and doctors. Blocking 10,000 of them at once is never the right tool.
        guard !["800", "833", "844", "855", "866", "877", "888"].contains(digits.prefix(3)) else { return nil }
        return Int64("1" + digits)
    }

    static func display(_ prefix: Int64) -> String {
        let digits = String(prefix).dropFirst()
        return "(\(digits.prefix(3))) \(digits.suffix(3))-xxxx"
    }

    /// The ranges the Call Directory extension can actually load. Saved settings may contain
    /// more entries from older backups; inactive entries must not affect counts or screening.
    static func active(_ prefixes: Set<Int64>) -> Set<Int64> {
        Set(prefixes.sorted().prefix(maxCount))
    }

    /// Numbers these ranges add beyond the ones already blocked or always allowed.
    static func addedCount(_ prefixes: Set<Int64>, blocked: [Int64], allowed: Set<Int64>) -> Int {
        let active = Self.active(prefixes)
        let taken = Set(blocked.filter { active.contains(prefix(of: $0)) })
            .union(allowed.filter { active.contains(prefix(of: $0)) })
        return active.count * Int(size) - taken.count
    }

    /// Walks the explicit list and the ranges together, ascending and unique, without building the full list in memory.
    static func forEachBlocked(numbers: [Int64], prefixes: Set<Int64>, allowed: Set<Int64>, _ body: (Int64) -> Void) {
        let active = Self.active(prefixes)
        var index = 0
        func drain(below limit: Int64) {
            while index < numbers.count, numbers[index] < limit {
                if !active.contains(prefix(of: numbers[index])) { body(numbers[index]) }
                index += 1
            }
        }
        for prefix in active.sorted() {
            let start = prefix * size
            drain(below: start)
            for number in start..<(start + size) where !allowed.contains(number) { body(number) }
        }
        drain(below: .max)
    }
}

enum BlocklistStore {
    static let key = "call-blocklist.v1"

    static func load(backing: KeyValueBacking = SharedStorage.backing) -> BlocklistSnapshot {
        guard let data = backing.data(for: key), let decoded = NumberListCodec.decode(data) else { return .empty }
        return BlocklistSnapshot(numbers: decoded.numbers, updatedAt: decoded.date)
    }

    @discardableResult
    static func save(numbers: [Int64], at date: Date = Date(), backing: KeyValueBacking = SharedStorage.backing) throws -> BlocklistSnapshot {
        let merged = Array(BlocklistBuilder.merge(numbers).prefix(NumberListCodec.maxNumbers))
        backing.set(NumberListCodec.encode(merged, date: date), for: key)
        return BlocklistSnapshot(numbers: merged, updatedAt: date)
    }
}


enum ScreeningLabelsStore {
    static let sourceKey = "screening-source.v1"
    static let directoryKey = "screening-labels.v1"

    static func load(_ key: String, backing: KeyValueBacking = SharedStorage.backing)
        -> (numbers: [Int64], expiresAt: Date)? {
        guard let data = backing.data(for: key), let decoded = NumberListCodec.decode(data) else { return nil }
        return (decoded.numbers, decoded.date)
    }

    static func save(_ key: String, numbers: [Int64], expiresAt: Date, backing: KeyValueBacking = SharedStorage.backing) {
        backing.set(NumberListCodec.encode(BlocklistBuilder.merge(numbers), date: expiresAt), for: key)
    }
}

enum CallDecision: Equatable {
    case allowed, personal, range, community, suspected, noMatch, unavailable

    var label: String {
        switch self {
        case .allowed: "Always allowed"
        case .personal: "Would block · Personal list"
        case .range: "Would block · Number range"
        case .community: "Would block · Confirmed community list"
        case .suspected: "Suspected spam · Warning only"
        case .noMatch: "No match in your enabled lists"
        case .unavailable: "Update needed to check this number"
        }
    }
}

extension BlocklistBuilder {
    /// Explain the configured rules. The phone's extension status is displayed separately.
    static func decision(for number: Int64, reports: [JunkReport], settings: CommunitySettings,
                         backing: KeyValueBacking = SharedStorage.backing, now: Date = Date()) -> CallDecision {
        guard number >= minimumBlockable else { return .unavailable }
        if settings.allowedCallNumbers.contains(number) { return .allowed }
        if settings.personallyBlockedCallNumbers.contains(number) || localNumbers(reports).contains(number) {
            return .personal
        }
        if BlockedPrefixes.active(settings.blockedPrefixes).contains(BlockedPrefixes.prefix(of: number)) {
            return .range
        }
        if settings.blockCommunityNumbers {
            let cache = CommunityBlocklistStore.load(backing: backing)
            if cache.numbers.contains(number) { return .community }
            if cache.isStale(now: now) { return .unavailable }
        }
        if settings.identifySuspectedSpam {
            guard let labels = ScreeningLabelsStore.load(ScreeningLabelsStore.sourceKey, backing: backing),
                  // NumberListCodec stores Unix seconds. Compare in that same time base.
                  labels.expiresAt.timeIntervalSince1970 > now.timeIntervalSince1970 else { return .unavailable }
            if labels.numbers.contains(number) { return .suspected }
        }
        return .noMatch
    }
}
