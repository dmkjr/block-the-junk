import SwiftUI
import UniformTypeIdentifiers

// MARK: - Check a number on this iPhone

struct NumberCheckView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var protection: CallProtection
    @State private var entry = ""
    @State private var checkedNumber: Int64?
    @FocusState private var focused: Bool

    private var number: Int64? {
        BlocklistBuilder.phoneNumber(from: entry).flatMap { $0 >= BlocklistBuilder.minimumBlockable ? $0 : nil }
    }

    var body: some View {
        ZStack {
            JunkBackground()
            ScrollView {
                JunkCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("See how your call protection rules handle a number. The check runs on this iPhone.")
                            .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                        HStack {
                            TextField("Phone number", text: $entry)
                                .keyboardType(.phonePad)
                                .textContentType(.telephoneNumber)
                                .focused($focused)
                                .padding(12)
                                .background(JunkTheme.raised, in: RoundedRectangle(cornerRadius: 12))
                                .accessibilityIdentifier("numberCheck.entry")
                            PasteButton(payloadType: String.self) { if let value = $0.first { entry = value } }
                                .labelStyle(.iconOnly).tint(JunkTheme.mint)
                        }
                        Button("Check number") {
                            focused = false
                            checkedNumber = number
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(number == nil)
                        .accessibilityIdentifier("numberCheck.test")
                        if number == nil, !entry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("Enter a full phone number. Include + and the country code for international numbers.")
                                .font(.caption).foregroundStyle(JunkTheme.secondaryText)
                        }
                        if let checkedNumber { result(checkedNumber) }
                    }
                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Check a number")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
        .onChange(of: number) { _, newNumber in
            if checkedNumber != newNumber { checkedNumber = nil }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = false }.fontWeight(.semibold)
            }
        }
    }

    @ViewBuilder
    private func result(_ number: Int64) -> some View {
        let decision = BlocklistBuilder.decision(for: number, reports: model.vault.reports, settings: model.settings)
        let (icon, color): (String, Color) = switch decision {
        case .allowed: ("checkmark.shield.fill", JunkTheme.mint)
        case .personal, .range, .community: ("hand.raised.fill", JunkTheme.coral)
        case .suspected: ("exclamationmark.triangle.fill", JunkTheme.amber)
        case .noMatch, .unavailable: ("questionmark.circle", JunkTheme.secondaryText)
        }
        Divider()
        Label(decision.label, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(color)
            .accessibilityIdentifier("numberCheck.result")
        if !protection.isCurrent {
            Label(protection.statusDetail, systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(JunkTheme.secondaryText)
                .accessibilityIdentifier("numberCheck.setup")
        }
        Text("This check uses the displayed number. A caller can spoof it.")
            .font(.footnote).foregroundStyle(JunkTheme.secondaryText)

        if decision == .allowed {
            Button("Remove Always Allow") { model.setAllowedNumber(number, allowed: false) }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("numberCheck.removeAllow")
        } else {
            if model.settings.personallyBlockedCallNumbers.contains(number),
               !BlocklistBuilder.localNumbers(model.vault.reports).contains(number) {
                Button("Remove personal block") { model.setPersonalBlock(number, blocked: false) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("numberCheck.removeBlock")
            } else if decision != .personal {
                Button("Block caller", systemImage: "hand.raised.fill") { model.setPersonalBlock(number, blocked: true) }
                    .buttonStyle(.bordered)
                    .tint(JunkTheme.coral)
                    .accessibilityIdentifier("numberCheck.block")
            }
            Button("Always allow", systemImage: "checkmark.shield") { model.setAllowedNumber(number, allowed: true) }
                .buttonStyle(.bordered)
                .tint(JunkTheme.mint)
                .accessibilityIdentifier("numberCheck.allow")
        }
        if String(number).count == 11, String(number).hasPrefix("1") {
            PublishedNumberLookup(number: number).id(number)
        }
    }
}

private struct PublishedNumberLookup: View {
    let number: Int64
    @State private var confirming = false
    @State private var busy = false
    @State private var outcome: String?

    var body: some View {
        Button("Look up in community directory") { confirming = true }
            .buttonStyle(.bordered)
            .disabled(busy)
            .accessibilityIdentifier("numberCheck.directory")
            .alert("Look up this number online?", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Look up") {
                    busy = true
                    outcome = nil
                    Task { await lookup() }
                }
            } message: {
                Text("Send +\(number) and a random installation ID to junk.sitekings.net to check the published directory.")
            }
        if busy { ProgressView("Checking the directory…") }
        if let outcome {
            Text(outcome).font(.footnote).accessibilityIdentifier("numberCheck.directoryResult")
        }
    }

    private func lookup() async {
        defer { busy = false }
        do {
            let response = try await CommunityClient.shared.phoneDirectory(
                mode: .reverse, query: "+\(number)", installID: InstallIDStore().current()
            )
            if !response.unlocked {
                outcome = "The server does not yet support free exact-number lookups."
            } else if let entry = response.results.first(where: { $0.address == "+\(number)" }) {
                outcome = "\(entry.reports) reports from \(entry.distinctReporters) installations."
            } else {
                outcome = "No match in the published directory."
            }
        } catch {
            outcome = error.localizedDescription
        }
    }
}

// MARK: - Number ranges

struct BlockedRangesCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var entry = ""
    @FocusState private var focused: Bool

    private var prefix: Int64? { BlockedPrefixes.parse(entry) }
    private var full: Bool { model.settings.blockedPrefixes.count >= BlockedPrefixes.maxCount }

    var body: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Block a number range").font(.headline)
                Text("Robocallers often copy the first six digits of your own number. Block all 10,000 numbers in a range like (843) 555. Add people you trust in that range to Always Allow first.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                HStack {
                    TextField("Area code and next 3 digits", text: $entry)
                        .keyboardType(.phonePad)
                        .focused($focused)
                        .accessibilityIdentifier("ranges.entry")
                    Button("Block") {
                        guard let prefix, model.setBlockedPrefix(prefix, blocked: true) else { return }
                        entry = ""
                        focused = false
                    }
                    .buttonStyle(.bordered)
                    .disabled(prefix == nil || full)
                    .accessibilityIdentifier("ranges.add")
                }
                if full {
                    Text("You can block up to \(BlockedPrefixes.maxCount) ranges.")
                        .font(.footnote).foregroundStyle(JunkTheme.secondaryText)
                } else if !entry.isEmpty, entry.filter(\.isNumber).count >= 6, prefix == nil {
                    Text("Enter a US area code and the next three digits. Toll-free ranges can’t be blocked.")
                        .font(.footnote).foregroundStyle(JunkTheme.secondaryText)
                }
                ForEach(model.settings.blockedPrefixes.sorted(), id: \.self) { item in
                    HStack {
                        Text(verbatim: BlockedPrefixes.display(item)).monospacedDigit()
                            .accessibilityIdentifier("ranges.row.\(item)")
                        Spacer()
                        Button("Remove", systemImage: "xmark.circle", role: .destructive) {
                            model.setBlockedPrefix(item, blocked: false)
                        }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel(Text(verbatim: "Stop blocking \(BlockedPrefixes.display(item))"))
                    }
                }
            }
        }
    }
}

// MARK: - Text filter

struct MessageFilterLink: View {
    var body: some View {
        NavigationLink {
            MessageFilterView()
        } label: {
            JunkCard {
                SettingsLinkRow(
                    title: "Text message filter",
                    detail: "Move scam texts to Junk, privately on this iPhone",
                    icon: "message.badge.filled.fill", color: JunkTheme.sky
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("messageFilter.open")
    }
}

private struct MessageFilterView: View {
    @State private var filter = MessageFilterSettings.load()
    @State private var keyword = ""
    @State private var sample = ""
    @State private var verdict: MessageFilter.Verdict?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    setupCard
                    rulesCard
                    keywordCard
                    testCard
                    SiteKingsMark()
                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Text message filter")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
        .onChange(of: filter) { _, value in
            MessageFilterSettings.save(value)
            verdict = nil
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = false }.fontWeight(.semibold)
            }
        }
    }

    private var setupCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(text: "Turn it on")
                Text("Go to Settings › Apps › Messages › Text Message Filter and choose Block The Junk.")
                    .font(.subheadline)
                    .accessibilityIdentifier("messageFilter.settingsPath")
                Text("iPhone then asks Block The Junk about SMS and MMS texts from people who aren’t in your contacts. The decision is made on this iPhone. Your texts are never uploaded, stored or read by us. iMessages and people in your contacts are never checked.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var rulesCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 14) {
                Eyebrow(text: "What to filter")
                Text("Texts from senders you blocked or reported are always filtered. Always Allow wins over everything here.")
                    .font(.footnote).foregroundStyle(JunkTheme.secondaryText)
                rule("Known scam patterns", "Fake toll, delivery, bank and job texts with risky links. Verification codes are left alone.", $filter.scamPatterns)
                    .accessibilityIdentifier("messageFilter.scams")
                rule("Political fundraising", "Donation requests from campaigns and committees.", $filter.political)
                rule("Texts from email addresses", "Can also catch some alerts sent by email.", $filter.emailSenders)
            }
        }
    }

    private func rule(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(JunkTheme.secondaryText)
            }
        }
        .tint(JunkTheme.mint)
    }

    private var keywordCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Blocked phrases").font(.headline)
                Text("Filter any text that contains one of these words or phrases.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                HStack {
                    TextField("Word or phrase", text: $keyword)
                        .textInputAutocapitalization(.never)
                        .focused($focused)
                        .accessibilityIdentifier("messageFilter.keyword")
                    Button("Add") { if filter.addKeyword(keyword) { keyword = "" } }
                        .buttonStyle(.bordered)
                        .disabled(MessageFilterSettings.cleanKeyword(keyword) == nil || filter.keywords.count >= MessageFilterSettings.maxKeywords)
                        .accessibilityIdentifier("messageFilter.addKeyword")
                }
                ForEach(filter.keywords, id: \.self) { word in
                    HStack {
                        Text(word)
                        Spacer()
                        Button("Remove", systemImage: "xmark.circle", role: .destructive) { filter.keywords.removeAll { $0 == word } }
                            .labelStyle(.iconOnly)
                            .accessibilityLabel("Remove \(word)")
                    }
                }
            }
        }
    }

    private var testCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Try it").font(.headline)
                TextField("Paste a text to see what the filter would do", text: $sample, axis: .vertical)
                    .lineLimit(2...6)
                    .focused($focused)
                    .accessibilityIdentifier("messageFilter.sample")
                Button("Check this text") {
                    focused = false
                    verdict = MessageFilter.classify(sender: nil, body: sample, settings: filter, lists: MessageFilterLists())
                }
                .buttonStyle(.bordered).tint(JunkTheme.mint)
                .disabled(sample.isEmpty)
                .accessibilityIdentifier("messageFilter.test")
                if let verdict {
                    switch verdict {
                    case .junk(let reason): outcome("Would go to Junk", reason, "trash.fill", JunkTheme.coral)
                    case .allow(let reason): outcome("Would be delivered", reason, "checkmark.circle.fill", JunkTheme.mint)
                    }
                }
            }
        }
    }

    private func outcome(_ title: String, _ reason: MessageFilter.Reason, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                .accessibilityIdentifier("messageFilter.verdict")
            Text(reason.explanation).font(.footnote).foregroundStyle(JunkTheme.secondaryText)
        }
    }
}

// MARK: - Export and back up

/// Lists and evidence only. The complaint profile is deliberately left out.
struct ListBackup: Codable {
    var format = 1
    var reports: [JunkReport]
    var blockedNumbers: [Int64]
    var allowedNumbers: [Int64]
    var blockedPrefixes: [Int64]
    var keywords: [String]

    /// Restored entries must not claim the new installation shared them.
    static func decode(_ data: Data) throws -> ListBackup {
        var backup = try JSONDecoder.iso.decode(ListBackup.self, from: data)
        for index in backup.reports.indices {
            let original = backup.reports[index]
            let wasShared = original.community == .shared || original.remoteID != nil || original.sharingReason == .previouslyShared
            backup.reports[index].community = .notShared
            backup.reports[index].sharingReason = wasShared ? .previouslyShared : .restored
            backup.reports[index].sharingAttempts = nil
            backup.reports[index].remoteID = nil
        }
        return backup
    }
}

enum EvidenceCSV {
    static func make(_ reports: [JunkReport]) -> String {
        let dates = ISO8601DateFormatter()
        let rows = reports.map { r in
            [dates.string(from: r.createdAt), r.kind, r.address, r.body, r.note, (r.destinationsSent + r.destinationsReportedFiled).joined(separator: " ")]
                .map(field).joined(separator: ",")
        }
        return (["received,type,sender,message,notes,filed_with"] + rows).joined(separator: "\r\n") + "\r\n"
    }

    /// Spam text is attacker-controlled: quote it, and stop spreadsheets from running it as a formula.
    static func field(_ raw: String) -> String {
        var value = raw
        if let first = value.first, "=+-@\t\r".contains(first) { value = "'" + value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

struct BackupView: View {
    @EnvironmentObject private var model: AppModel
    @State private var files: (backup: URL, csv: URL)?
    @State private var importing = false
    @State private var notice = ""

    var body: some View {
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    JunkCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Eyebrow(text: "Take it with you")
                            Text("Your log stays on this iPhone and is left out of iCloud backups, so save a backup before you change phones. Your name and address are never included.")
                                .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                            if let files {
                                ShareLink(item: files.backup) { Label("Save a backup file", systemImage: "externaldrive.fill").frame(maxWidth: .infinity) }
                                    .buttonStyle(.borderedProminent).tint(JunkTheme.mint).foregroundStyle(JunkTheme.ink)
                                    .accessibilityIdentifier("backup.export")
                                ShareLink(item: files.csv) { Label("Export evidence as a spreadsheet", systemImage: "tablecells").frame(maxWidth: .infinity) }
                                    .buttonStyle(.bordered).tint(JunkTheme.mint)
                                    .accessibilityIdentifier("backup.csv")
                            }
                            Button { importing = true } label: {
                                Label("Restore from a backup", systemImage: "arrow.down.doc").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered).tint(JunkTheme.sky)
                            .accessibilityIdentifier("backup.import")
                            if !notice.isEmpty {
                                Label(notice, systemImage: "info.circle.fill").font(.footnote).foregroundStyle(JunkTheme.secondaryText)
                            }
                        }
                    }
                    SiteKingsMark()
                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Export and back up")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
        .onAppear(perform: prepare)
        .onDisappear(perform: cleanUp)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { restore($0) }
    }

    private var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("export", isDirectory: true) }

    private func prepare() {
        let settings = model.settings
        let backup = ListBackup(
            reports: model.vault.reports, blockedNumbers: settings.personallyBlockedCallNumbers.sorted(),
            allowedNumbers: settings.allowedCallNumbers.sorted(), blockedPrefixes: settings.blockedPrefixes.sorted(),
            keywords: MessageFilterSettings.load().keywords
        )
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let json = folder.appendingPathComponent("Block The Junk backup.json")
        let csv = folder.appendingPathComponent("Block The Junk evidence.csv")
        do {
            try JSONEncoder.iso.encode(backup).write(to: json, options: [.atomic, .completeFileProtection])
            try Data(EvidenceCSV.make(model.vault.visibleReports).utf8).write(to: csv, options: [.atomic, .completeFileProtection])
            files = (json, csv)
        } catch {
            notice = "Couldn’t prepare the export. Try again."
        }
    }

    private func cleanUp() {
        files = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private func restore(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count < 20_000_000, let backup = try? ListBackup.decode(data) else {
            notice = "That file isn’t a Block The Junk backup."
            return
        }
        let added = model.restore(backup)
        notice = "Restored your lists and \(added) new \(added == 1 ? "entry" : "entries")."
        prepare()
    }
}
