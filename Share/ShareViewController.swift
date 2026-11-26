import UIKit
import UniformTypeIdentifiers

@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private let label = UILabel()
    private var started = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.055, green: 0.067, blue: 0.086, alpha: 1)
        label.textColor = .white
        label.font = .preferredFont(forTextStyle: .title3)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.text = "Reading shared item…"
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        Task { await ingest() }
    }

    private func ingest() async {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        for item in items {
            if let audio = item.attachments?.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.audio.identifier) }) {
                let caller = [audio.suggestedName, item.attributedTitle?.string]
                    .compactMap { $0 }
                    .compactMap(Intake.audioCaller(from:))
                    .first
                confirmAudio(caller: caller)
                return
            }
        }
        var pieces: [String] = []
        for item in items {
            var itemPieces: [String] = []
            for provider in item.attachments ?? [] {
                if let text = await loadText(provider) { itemPieces.append(text) }
            }
            if itemPieces.isEmpty, let text = item.attributedContentText?.string { itemPieces.append(text) }
            pieces.append(contentsOf: itemPieces)
        }
        let raw = pieces.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            await finish(message: "Nothing to log")
            return
        }
        await save(JunkStore.add(raw: raw, hint: "auto", note: "", source: "share"))
    }

    private func confirmAudio(caller: String?) {
        label.text = "Log shared audio"
        let alert = UIAlertController(
            title: "Log a call",
            message: "Confirm the caller’s number, or leave it blank if unknown. The recording stays in its original app.",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "Caller’s phone number"
            field.keyboardType = .phonePad
            field.text = caller
        }
        let log = UIAlertAction(title: "Add to log", style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            let text = alert?.textFields?.first?.text ?? ""
            Task { await self.save(JunkStore.addSharedAudio(caller: Intake.audioCaller(from: text))) }
        }
        if let field = alert.textFields?.first {
            field.addAction(UIAction { [weak field, weak log] _ in
                let text = field?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                log?.isEnabled = text.isEmpty || Intake.audioCaller(from: text) != nil
            }, for: .editingChanged)
        }
        alert.addAction(log)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        present(alert, animated: true)
    }

    private func save(_ report: JunkReport) async {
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
            if let url = item as? URL, !url.isFileURL { return url.absoluteString }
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
