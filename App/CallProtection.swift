import CallKit
import Foundation

@MainActor
final class CallProtection: ObservableObject {
    static let extensionIdentifier = "net.sitekings.reportthejunk.blocker"

    @Published private(set) var snapshot = BlocklistStore.load()
    @Published private(set) var status: CXCallDirectoryManager.EnabledStatus = .unknown
    @Published private(set) var isRefreshing = false
    @Published var notice = ""

    var statusTitle: String {
        switch status {
        case .enabled: "Protection on"
        case .disabled: "Needs enabling"
        case .unknown: "Check Settings"
        @unknown default: "Check Settings"
        }
    }

    func checkStatus() async {
        status = await withCheckedContinuation { continuation in
            CXCallDirectoryManager.sharedInstance.getEnabledStatusForExtension(
                withIdentifier: Self.extensionIdentifier
            ) { value, _ in
                continuation.resume(returning: value)
            }
        }
        snapshot = BlocklistStore.load()
    }

    func refresh(localReports: [JunkReport], profile: Profile) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var remoteNumbers: [String] = []
        var remoteFailure: String?
        if !profile.token.isEmpty {
            do {
                remoteNumbers = try await ServerClient.blockedCallNumbers(profile: profile)
            } catch {
                remoteFailure = error.localizedDescription
            }
        }

        do {
            let numbers = BlocklistBuilder.numbers(local: localReports, remote: remoteNumbers)
            snapshot = try BlocklistStore.save(numbers: numbers)
            let reloadError = await reloadExtension()
            await checkStatus()

            if let remoteFailure {
                notice = "Updated from this iPhone. Synced reports were unavailable: \(remoteFailure)"
            } else if profile.token.isEmpty {
                notice = "Updated from reports on this iPhone. Sign in to include your reports from other devices."
            } else if reloadError != nil || status != .enabled {
                notice = "Database ready. Enable Junk Call Protection in iPhone Settings to start blocking."
            } else {
                notice = "Call protection updated with \(snapshot.numbers.count) blocked number\(snapshot.numbers.count == 1 ? "" : "s")."
            }
        } catch {
            notice = error.localizedDescription
        }
    }

    func openSettings() async {
        let error = await withCheckedContinuation { continuation in
            CXCallDirectoryManager.sharedInstance.openSettings { error in
                continuation.resume(returning: error)
            }
        }
        if let error {
            notice = error.localizedDescription
        }
    }

    private func reloadExtension() async -> Error? {
        await withCheckedContinuation { continuation in
            CXCallDirectoryManager.sharedInstance.reloadExtension(
                withIdentifier: Self.extensionIdentifier
            ) { error in
                continuation.resume(returning: error)
            }
        }
    }
}
