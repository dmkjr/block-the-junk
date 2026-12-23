import CallKit
import Contacts
import Foundation

/// A phone call seen by CallKit while the app was running.
struct ObservedCall: Identifiable, Equatable {
    let id: Int64
    let handle: String
    let hasContact: Bool
    let startedAt: Date
    let wasAnswered: Bool

    /// The stored number, available for blocking and reporting.
    var number: Int64? { id }
}

/// Watches every call that arrives or leaves on this iPhone, with or without the app being open.
///
/// Apple never exposes the system call history to third-party apps, and CallKit only tells a
/// third-party app about calls that travel through a provider the app itself hosts — it cannot
/// see the Phone app's calls. So this can only record calls from now on. Each call is written to
/// the shared vault as soon as it ends, labelled from the user's contacts when the number is
/// known. Only the number, the time, and the direction are kept — no audio, no address book
/// contents beyond the name matching that one number.
@MainActor
final class CallObserver: NSObject, ObservableObject {
    @Published private(set) var seen: [ObservedCall] = []

    private let observer = CXCallObserver()
    private var active = [UUID: ActiveCall]()
    private var watching = false
    private var windowStart = Date()

    private struct ActiveCall {
        var number: String
        var startedAt: Date
        var hasContact: Bool
    }

    override init() {
        super.init()
        observer.setDelegate(self, queue: .main)
        load()
    }

    /// Starts recording calls. Safe to call more than once; only the first call starts watching.
    func start() {
        windowStart = Date()
        watching = true
        save()
    }

    var isRecording: Bool { watching }

    /// Calls recorded since recording began, newest first, deduplicated by number.
    var recent: [ObservedCall] {
        var seenNumbers = Set<Int64>()
        return seen
            .filter { $0.startedAt >= windowStart }
            .sorted { $0.startedAt > $1.startedAt }
            .filter { seenNumbers.insert($0.id).inserted }
    }

    var hasRecentCalls: Bool { !recent.isEmpty }

    // MARK: - Persistence

    private static let storeKey = "callObserver.calls"
    private static let windowKey = "callObserver.window"
    private static let limit = 200

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.storeKey),
              let stored = try? JSONDecoder.iso.decode([StoredCall].self, from: data) else { return }
        seen = stored.map {
            ObservedCall(id: $0.id, handle: $0.handle, hasContact: $0.hasContact, startedAt: $0.startedAt, wasAnswered: $0.wasAnswered)
        }
        if let window = UserDefaults.standard.object(forKey: Self.windowKey) as? Date {
            windowStart = window
        }
    }

    private func save() {
        let stored = seen.suffix(Self.limit).map {
            StoredCall(id: $0.id, handle: $0.handle, hasContact: $0.hasContact, startedAt: $0.startedAt, wasAnswered: $0.wasAnswered)
        }
        if let data = try? JSONEncoder.iso.encode(stored) {
            UserDefaults.standard.set(data, forKey: Self.storeKey)
        }
        UserDefaults.standard.set(windowStart, forKey: Self.windowKey)
    }

    private func record(_ call: ActiveCall, answered: Bool) {
        guard let number = BlocklistBuilder.phoneNumber(from: call.number),
              number >= BlocklistBuilder.minimumBlockable else { return }
        let entry = ObservedCall(
            id: number, handle: "+\(number)", hasContact: call.hasContact,
            startedAt: call.startedAt, wasAnswered: answered
        )
        seen.removeAll { $0.id == number && $0.startedAt == entry.startedAt }
        seen.insert(entry, at: 0)
        if seen.count > Self.limit { seen = Array(seen.prefix(Self.limit)) }
        save()
        writeReport(entry)
    }

    /// Writes the call to the shared log so it shows up in Recent callers and feeds Call Protection.
    private func writeReport(_ entry: ObservedCall) {
        let direction = entry.wasAnswered ? "answered" : "missed"
        let label = entry.hasContact ? " (saved contact)" : " (unknown caller)"
        JunkStore.logObservedCall(
            number: entry.id,
            body: "Call \(direction)\(label) recorded by Block The Junk.",
            receivedAt: entry.startedAt
        )
    }
}

extension CallObserver: CXCallObserverDelegate {
    nonisolated func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        Task { @MainActor in
            handle(call)
        }
    }

    private func handle(_ call: CXCall) {
        // CXCall carries no handle and no start date, so only calls that reach this app through
        // its own provider can be logged here. A third-party observer sees nothing from the Phone
        // app; the list fills only when a call travels through a provider this app hosts.
        if call.hasConnected || call.hasEnded {
            if let activeCall = active[call.uuid] {
                active[call.uuid] = nil
                record(ActiveCall(number: activeCall.number, startedAt: activeCall.startedAt, hasContact: activeCall.hasContact),
                       answered: call.hasConnected)
            }
            return
        }
        guard active[call.uuid] == nil else { return }
        active[call.uuid] = ActiveCall(
            number: "unknown",
            startedAt: Date(),
            hasContact: false
        )
    }
}

private struct StoredCall: Codable {
    let id: Int64
    let handle: String
    let hasContact: Bool
    let startedAt: Date
    let wasAnswered: Bool
}

/// Looks up whether a number belongs to a saved contact. Only the name matching that one number is
/// read, and only after the user grants Contacts access.
enum ContactsLookup {
    static func hasContact(for number: String) -> Bool {
        guard let normalized = BlocklistBuilder.phoneNumber(from: number),
              normalized >= BlocklistBuilder.minimumBlockable else { return false }
        guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else { return false }
        let store = CNContactStore()
        let keys = [CNContactPhoneNumbersKey] as [CNKeyDescriptor]
        let request = CNContactFetchRequest(keysToFetch: keys)
        var found = false
        do {
            try store.enumerateContacts(with: request) { contact, stop in
                for phone in contact.phoneNumbers {
                    let raw = phone.value.stringValue
                    let value = raw.lowercased().hasPrefix("tel:") ? String(raw.dropFirst(4)) : raw
                    if let match = BlocklistBuilder.phoneNumber(from: value), match == normalized {
                        found = true
                        stop.pointee = true
                        return
                    }
                }
            }
        } catch {
            return false
        }
        return found
    }
}