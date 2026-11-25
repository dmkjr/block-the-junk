import AppIntents

enum JunkKindOption: String, AppEnum {
    case auto, call, text, email

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Kind")
    static var caseDisplayRepresentations: [JunkKindOption: DisplayRepresentation] = [
        .auto: "Detect",
        .call: "Call",
        .text: "Text",
        .email: "Email",
    ]
}

struct LogJunkIntent: AppIntent {
    static var title: LocalizedStringResource = "Log junk"
    static var description = IntentDescription("Save a spam call, text, or email in Report the Junk.")
    static var openAppWhenRun = false

    @Parameter(title: "Message or number")
    var content: String

    @Parameter(title: "Kind", default: .auto)
    var kind: JunkKindOption

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw $content.needsValueError("Paste the message or the number")
        }
        let report = JunkStore.add(raw: trimmed, hint: kind.rawValue, note: "", source: "shortcut")
        await ShortcutSubmission.share(report)
        return .result(dialog: "Logged \(report.kind) from \(report.address)")
    }
}

struct LogJunkCallIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a junk call"
    static var description = IntentDescription("Save a phone number that called you.")
    static var openAppWhenRun = false

    @Parameter(title: "Number that called")
    var number: String

    @Parameter(title: "What they said", default: "")
    var note: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trimmed = number.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw $number.needsValueError("Enter the number that called")
        }
        let report = JunkStore.add(raw: trimmed, hint: "call", note: note, source: "shortcut")
        await ShortcutSubmission.share(report)
        return .result(dialog: "Logged a call from \(report.address)")
    }
}

enum ShortcutSubmission {
    /// Sends to the community database if it is on; anything that cannot be sent now stays queued for the next launch.
    static func share(_ report: JunkReport) async {
        await Telemetry.shared.record("report_saved", ["kind": report.kind, "source": "shortcut"])
        await CommunitySubmitter.shared.reportSaved(report)
        await Telemetry.shared.flush()
    }
}

struct JunkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogJunkIntent(),
            phrases: [
                "Log junk in \(.applicationName)",
                "Report the junk with \(.applicationName)",
            ],
            shortTitle: "Log junk",
            systemImageName: "exclamationmark.bubble"
        )
        AppShortcut(
            intent: LogJunkCallIntent(),
            phrases: [
                "Log a junk call in \(.applicationName)",
            ],
            shortTitle: "Log a junk call",
            systemImageName: "phone.down"
        )
    }
}
