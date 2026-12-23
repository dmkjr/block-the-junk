import Contacts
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
        let contacts = items.flatMap { $0.attachments ?? [] }
            .filter { $0.hasItemConformingToTypeIdentifier(UTType.contact.identifier) }
        if !contacts.isEmpty {
            var numbers: [String] = []
            for provider in contacts {
                for number in await loadContactNumbers(provider) where !numbers.contains(number) {
                    numbers.append(number)
                }
            }
            confirmContact(numbers: numbers)
            return
        }
        for item in items {
            if let audio = item.attachments?.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.audio.identifier) }) {
                let caller = await Intake.sharedAudioCaller(
                    audio, title: item.attributedTitle?.string, caption: item.attributedContentText?.string
                )
                confirmAudio(caller: caller)
                return
            }
        }
        if let image = items.lazy.flatMap({ $0.attachments ?? [] }).first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }) {
            label.text = "Reading the screenshot…"
            let callers = await screenshotCallers(from: image)
            if callers.isEmpty {
                // Could not read any number. Fall back to the old single-caller confirmation.
                let caller = await screenshotCaller(from: image)
                confirmCall(
                    caller: caller,
                    message: caller == nil
                        ? "Couldn’t identify one caller at the top of the screenshot. Enter the caller’s number to log it."
                        : "Check this number against the caller shown at the top of Phone. The screenshot stays on this device.",
                    allowUnknown: false,
                    makeReport: { $0.map { JunkStore.addSharedScreenshot(caller: $0) } }
                )
            } else {
                ScreenshotImport.pending(numbers: callers)
                await finish(message: "Found \(callers.count) number\(callers.count == 1 ? "" : "s"). Open Block The Junk to choose which ones to block. The image stays on this device.")
            }
            return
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

    private func screenshotCallers(from provider: NSItemProvider) async -> [String] {
        guard let imageType = provider.registeredTypeIdentifiers.first(where: {
            UTType($0)?.conforms(to: .image) == true
        }) else { return [] }
        return await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: imageType) { url, _ in
                // The provider's temporary file is only available during this callback.
                continuation.resume(returning: url.map { Intake.screenshotCallers(from: $0) } ?? [])
            }
        }
    }

    private func screenshotCaller(from provider: NSItemProvider) async -> String? {
        guard let imageType = provider.registeredTypeIdentifiers.first(where: {
            UTType($0)?.conforms(to: .image) == true
        }) else { return nil }
        return await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: imageType) { url, _ in
                // The provider's temporary file is only available during this callback.
                continuation.resume(returning: url.flatMap(Intake.screenshotCaller(from:)))
            }
        }
    }

    private func loadContactNumbers(_ provider: NSItemProvider) async -> [String] {
        let contactType = provider.registeredTypeIdentifiers.first {
            UTType($0)?.conforms(to: .vCard) == true
        } ?? provider.registeredTypeIdentifiers.first {
            UTType($0)?.conforms(to: .contact) == true
        } ?? UTType.contact.identifier

        return await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: contactType, options: nil) { item, _ in
                if let contact = item as? CNContact {
                    continuation.resume(returning: Intake.contactNumbers(from: [contact]))
                    return
                }
                let sizeLimit = 2 * 1024 * 1024
                let data: Data?
                if let url = item as? URL, url.isFileURL,
                   let file = try? FileHandle(forReadingFrom: url) {
                    defer { try? file.close() }
                    data = try? file.read(upToCount: sizeLimit + 1)
                } else if let text = item as? String {
                    data = Data(text.utf8)
                } else {
                    data = item as? Data
                }
                guard let data, data.count <= sizeLimit else {
                    continuation.resume(returning: [])
                    return
                }
                continuation.resume(returning: Intake.contactNumbers(from: data))
            }
        }
    }

    private func confirmContact(numbers: [String]) {
        label.text = "Log a shared number"
        let alert = UIAlertController(
            title: numbers.isEmpty ? "No phone number found" : "Which number was the junk caller?",
            message: numbers.isEmpty
                ? "Include a phone number in Shared Info, or enter it manually in Block The Junk."
                : "Only the number you choose will be used for this report.",
            preferredStyle: .alert
        )
        for number in numbers {
            alert.addAction(UIAlertAction(title: "Log \(number)", style: .default) { [weak self] _ in
                guard let self else { return }
                Task { await self.save(JunkStore.addSharedContact(caller: number)) }
            })
        }
        alert.addAction(UIAlertAction(title: numbers.isEmpty ? "Done" : "Cancel", style: .cancel) { [weak self] _ in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        present(alert, animated: true)
    }

    private func confirmAudio(caller: String?) {
        label.text = "Log shared audio"
        confirmCall(
            caller: caller,
            message: caller == nil
                ? "No caller number came through with this recording. Paste or enter it, or leave it blank to log an unknown caller."
                : "Confirm the caller’s number. The recording stays in its original app.",
            allowUnknown: true,
            makeReport: { JunkStore.addSharedAudio(caller: $0) }
        )
    }

    private func confirmCall(
        caller: String?, message: String, allowUnknown: Bool, makeReport: @escaping (String?) -> JunkReport?
    ) {
        let alert = UIAlertController(title: "Log a call", message: message, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "Caller’s phone number"
            field.keyboardType = .phonePad
            field.text = caller
        }
        let log = UIAlertAction(title: "Add to log", style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            let text = alert?.textFields?.first?.text ?? ""
            guard let report = makeReport(Intake.audioCaller(from: text)) else { return }
            Task { await self.save(report) }
        }
        log.isEnabled = caller != nil || allowUnknown
        if let field = alert.textFields?.first {
            field.addAction(UIAction { [weak field, weak log] _ in
                let text = field?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                log?.isEnabled = (allowUnknown && text.isEmpty) || Intake.audioCaller(from: text) != nil
            }, for: .editingChanged)
        }
        alert.addAction(log)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        present(alert, animated: true)
    }

    private func save(_ report: JunkReport) async {
        guard JunkStore.report(id: report.id) != nil else {
            await finish(message: "Couldn’t save this item. Open Block The Junk or try sharing it again.")
            return
        }
        let suffix = report.community == .waiting
            ? "Open Block The Junk to send it when you’re online."
            : report.communityLabel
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
