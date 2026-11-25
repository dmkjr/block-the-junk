import UIKit
import UniformTypeIdentifiers

@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private let label = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.055, green: 0.067, blue: 0.086, alpha: 1)
        label.textColor = .white
        label.font = .preferredFont(forTextStyle: .title3)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.text = "Saving…"
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        Task { await ingest() }
    }

    private func ingest() async {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        var pieces: [String] = []
        for item in items {
            for provider in item.attachments ?? [] {
                if let text = await loadText(provider) { pieces.append(text) }
            }
        }
        let raw = pieces.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            await finish(message: "Nothing to log")
            return
        }
        let report = JunkStore.add(raw: raw, hint: "auto", note: "", source: "share")
        await MainActor.run { label.text = "Saved. Sharing…" }
        // The report is queued before any network call, so a slow or offline send is retried by the app later.
        let status = await withTaskGroup(of: CommunityStatus?.self) { group -> CommunityStatus in
            group.addTask {
                await Telemetry.shared.record("report_saved", ["kind": report.kind, "source": "share"])
                let status = await CommunitySubmitter.shared.reportSaved(report)
                await Telemetry.shared.flush()
                return status
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? .waiting
        }
        let suffix: String
        switch status {
        case .shared: suffix = "Shared with the community."
        case .waiting: suffix = "It will be shared when you're online."
        case .notShared: suffix = "Saved on this iPhone."
        }
        await finish(message: "Logged \(report.kind) from \(report.address). \(suffix)")
    }

    private func loadText(_ provider: NSItemProvider) async -> String? {
        let types = [UTType.plainText.identifier, UTType.url.identifier, UTType.text.identifier]
        for type in types where provider.hasItemConformingToTypeIdentifier(type) {
            let item: NSSecureCoding? = await withCheckedContinuation { cont in
                provider.loadItem(forTypeIdentifier: type, options: nil) { value, _ in
                    cont.resume(returning: value)
                }
            }
            if let text = item as? String { return text }
            if let url = item as? URL { return url.absoluteString }
            if let data = item as? Data, let text = String(data: data, encoding: .utf8) { return text }
        }
        return nil
    }

    @MainActor
    private func finish(message: String) async {
        label.text = message
        try? await Task.sleep(nanoseconds: 700_000_000)
        extensionContext?.completeRequest(returningItems: nil)
    }
}
