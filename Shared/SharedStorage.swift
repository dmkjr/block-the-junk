import Foundation
import Security

/// Small key/value storage shared by the app, the Share extension and Shortcuts.
/// The Share extension has the team Keychain group but no app group, so community state lives in the Keychain.
protocol KeyValueBacking: AnyObject {
    func data(for key: String) -> Data?
    func set(_ data: Data?, for key: String)
    func remove(_ key: String) throws
}

extension KeyValueBacking {
    func remove(_ key: String) throws { set(nil, for: key) }
}

enum LocalEraseError: Error {
    case inProgress, storageChanged, keychain(OSStatus)
}

enum LocalFiles {
    static func remove(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError {
            // The file has already been removed.
        }
    }
}

final class MemoryBacking: KeyValueBacking {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    init() {}

    func data(for key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return values[key]
    }

    func set(_ data: Data?, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        values[key] = data
    }
}

final class KeychainBacking: KeyValueBacking {
    private let accessGroup = "37Y7346V62.net.sitekings.reportthejunk"
    private let service = "net.sitekings.reportthejunk.community"
    private let lock = NSLock()

    /// Used only if the Keychain group is unavailable (for example an unsigned simulator build).
    private var fallbackDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ReportTheJunk/community", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func data(for key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data {
            return data
        }
        return try? Data(contentsOf: fallbackDirectory.appendingPathComponent(key))
    }

    func set(_ data: Data?, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        let query = baseQuery(key)
        SecItemDelete(query as CFDictionary)
        let file = fallbackDirectory.appendingPathComponent(key)
        guard let data else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if SecItemAdd(add as CFDictionary, nil) == errSecSuccess {
            try? FileManager.default.removeItem(at: file)
        } else {
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    func remove(_ key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        let status = SecItemDelete(baseQuery(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw LocalEraseError.keychain(status)
        }
        try LocalFiles.remove(fallbackDirectory.appendingPathComponent(key))
    }

    private func baseQuery(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecAttrAccessGroup as String: accessGroup,
        ]
    }
}

enum SharedStorage {
    static let backing: KeyValueBacking = AppEnvironment.isOffline ? MemoryBacking() : KeychainBacking()
}

/// Random UUID v4 created on the device. Groups one install's submissions; not linked to a person.
struct InstallIDStore {
    static let key = "install_id"
    static let devicePresenceKey = "device_presence_id"
    let backing: KeyValueBacking
    private let storageKey: String

    init(backing: KeyValueBacking = SharedStorage.backing, key: String = InstallIDStore.key) {
        self.backing = backing
        storageKey = key
    }

    func current() -> String { existing() ?? regenerate() }

    func existing() -> String? {
        guard let data = backing.data(for: storageKey),
              let value = String(data: data, encoding: .utf8), Self.isValid(value) else { return nil }
        return value
    }

    func clear() { backing.set(nil, for: storageKey) }

    @discardableResult
    func regenerate() -> String {
        let value = UUID().uuidString.lowercased()
        backing.set(Data(value.utf8), for: storageKey)
        return value
    }

    static func isValid(_ value: String) -> Bool {
        guard let uuid = UUID(uuidString: value) else { return false }
        // Version nibble must be 4.
        return uuid.uuid.6 >> 4 == 4
    }
}

/// Per-install preferences. Guided destinations are available by default. Sharing requires opt-in.
struct CommunitySettings: Codable, Equatable {
    var disabledDestinations: Set<String> = []
    var shareCommunityReports = false
    var shareUsage = false
    var blockCommunityNumbers = false
    var identifySuspectedSpam = true
    var allowedCallNumbers: Set<Int64> = []
    var personallyBlockedCallNumbers: Set<Int64> = []
    var blockedPrefixes: Set<Int64> = []

    init() {}

    private enum CodingKeys: String, CodingKey {
        case disabledDestinations, shareCommunityReports, blockCommunityNumbers, identifySuspectedSpam, allowedCallNumbers
        case personallyBlockedCallNumbers, blockedPrefixes
        case shareUsage = "shareUsageOptIn"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        disabledDestinations = try c.decodeIfPresent(Set<String>.self, forKey: .disabledDestinations) ?? []
        shareCommunityReports = try c.decodeIfPresent(Bool.self, forKey: .shareCommunityReports) ?? false
        shareUsage = try c.decodeIfPresent(Bool.self, forKey: .shareUsage) ?? false
        // Older saved settings retain the defaults they were created with.
        blockCommunityNumbers = try c.decodeIfPresent(Bool.self, forKey: .blockCommunityNumbers) ?? true
        identifySuspectedSpam = try c.decodeIfPresent(Bool.self, forKey: .identifySuspectedSpam) ?? false
        allowedCallNumbers = try c.decodeIfPresent(Set<Int64>.self, forKey: .allowedCallNumbers) ?? []
        personallyBlockedCallNumbers = try c.decodeIfPresent(Set<Int64>.self, forKey: .personallyBlockedCallNumbers) ?? []
        blockedPrefixes = try c.decodeIfPresent(Set<Int64>.self, forKey: .blockedPrefixes) ?? []
    }

    func isEnabled(_ destination: Destination) -> Bool {
        destination == .community ? shareCommunityReports : !disabledDestinations.contains(destination.rawValue)
    }

    mutating func set(_ destination: Destination, enabled: Bool) {
        if destination == .community {
            shareCommunityReports = enabled
            return
        }
        if enabled {
            disabledDestinations.remove(destination.rawValue)
        } else {
            disabledDestinations.insert(destination.rawValue)
        }
    }

    var communityEnabled: Bool { isEnabled(.community) }
}

enum SettingsStore {
    static let key = "settings"

    static func load(backing: KeyValueBacking = SharedStorage.backing) -> CommunitySettings {
        guard let data = backing.data(for: key),
              let settings = try? JSONDecoder().decode(CommunitySettings.self, from: data) else {
            return CommunitySettings()
        }
        return settings
    }

    static func save(_ settings: CommunitySettings, backing: KeyValueBacking = SharedStorage.backing) {
        backing.set(try? JSONEncoder().encode(settings), for: key)
    }
}
