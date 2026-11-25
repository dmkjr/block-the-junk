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
        } else if digits.count == 11 || (trimmed.hasPrefix("+") && (8...15).contains(digits.count)) {
            normalized = digits
        } else {
            return nil
        }
        return Int64(normalized)
    }

    static func numbers(local reports: [JunkReport], remote: [String]) -> [Int64] {
        let localNumbers = reports
            .filter { $0.kind.lowercased() == "call" }
            .compactMap { phoneNumber(from: $0.address) }
        return Array(Set(localNumbers + remote.compactMap(phoneNumber(from:)))).sorted()
    }
}

enum BlocklistStore {
    static let appGroupID = "group.net.sitekings.reportthejunk"

    private static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appendingPathComponent("call-blocklist.json")
    }

    static func load() -> BlocklistSnapshot {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder.blocklist.decode(BlocklistSnapshot.self, from: data) else {
            return .empty
        }
        return snapshot
    }

    static func save(numbers: [Int64], at date: Date = Date()) throws -> BlocklistSnapshot {
        guard let fileURL else {
            throw CocoaError(.fileNoSuchFile, userInfo: [
                NSLocalizedDescriptionKey: "The shared call-protection container is unavailable."
            ])
        }
        let snapshot = BlocklistSnapshot(numbers: Array(Set(numbers)).sorted(), updatedAt: date)
        let data = try JSONEncoder.blocklist.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
        return snapshot
    }
}

private extension JSONDecoder {
    static let blocklist: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

private extension JSONEncoder {
    static let blocklist: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()
}
