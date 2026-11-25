import SwiftUI

@main
struct ReportTheJunkApp: App {
    @StateObject private var model = AppModel()

    init() {
        let tabBar = UITabBarAppearance()
        tabBar.configureWithOpaqueBackground()
        tabBar.backgroundColor = UIColor(JunkTheme.ink)
        tabBar.shadowColor = UIColor.white.withAlphaComponent(0.08)
        UITabBar.appearance().standardAppearance = tabBar
        UITabBar.appearance().scrollEdgeAppearance = tabBar
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var vault: Vault
    @Published var busy = false
    @Published var notice = ""

    init() { vault = JunkStore.load() }

    func reload() { vault = JunkStore.load() }

    func saveProfile(_ profile: Profile) {
        vault.profile = profile
        JunkStore.save(vault)
    }

    func add(raw: String, hint: String, note: String) {
        let report = JunkStore.add(raw: raw, hint: hint, note: note, source: "app")
        reload()
        Task {
            await sync(report)
            await refreshCallProtection()
        }
    }

    func refreshCallProtection() async {
        reload()
        let protection = CallProtection()
        await protection.refresh(localReports: vault.reports, profile: vault.profile)
    }

    func save(_ report: JunkReport) {
        JunkStore.update(report)
        reload()
    }

    func sync(_ report: JunkReport) async {
        guard !vault.profile.token.isEmpty else { return }
        do {
            let id = try await ServerClient.push(report, profile: vault.profile)
            var copy = report
            copy.remoteID = id
            JunkStore.update(copy)
            reload()
        } catch {
            notice = error.localizedDescription
        }
    }

    func createAccount(password: String) async {
        busy = true
        defer { busy = false }
        do {
            vault.profile.token = try await ServerClient.signup(vault.profile, password: password)
            JunkStore.save(vault)
            notice = "Account ready. New reports sync to your private log."
        } catch {
            notice = error.localizedDescription
        }
    }

    func signIn(password: String) async {
        busy = true
        defer { busy = false }
        do {
            vault.profile.token = try await ServerClient.login(vault.profile, password: password)
            JunkStore.save(vault)
            notice = "Signed in. New reports will sync."
        } catch {
            notice = error.localizedDescription
        }
    }

    func file(_ report: JunkReport) async {
        guard vault.profile.readyForFCC else {
            notice = "Complete your FCC profile in You before filing."
            return
        }
        busy = true
        defer { busy = false }
        var copy = report
        if copy.remoteID == nil, !vault.profile.token.isEmpty {
            do { copy.remoteID = try await ServerClient.push(copy, profile: vault.profile) }
            catch { notice = error.localizedDescription; return }
        }
        guard let remote = copy.remoteID else {
            notice = "Sign in to file from this phone, or copy the complaint and use the FCC site."
            return
        }
        do {
            try await ServerClient.file(remoteID: remote, profile: vault.profile)
            copy.status = "filing"
            JunkStore.update(copy)
            reload()
            notice = "Filing started. You can leave the app while it finishes."
        } catch {
            notice = error.localizedDescription
        }
    }
}

private enum AppTab: Hashable {
    case log, add, guide, profile
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("setupWizardCompleted.v1") private var setupWizardCompleted = false
    @State private var selection: AppTab = .log
    @State private var showSetupWizard = false

    var body: some View {
        TabView(selection: $selection) {
            LogView(addAction: { selection = .add })
                .tag(AppTab.log)
                .tabItem { Label("Reports", systemImage: "shield.checkered") }
            AddView(savedAction: { selection = .log })
                .tag(AppTab.add)
                .tabItem { Label("Report", systemImage: "plus.circle.fill") }
            GuideView(addAction: { selection = .add })
                .tag(AppTab.guide)
                .tabItem { Label("How it works", systemImage: "sparkles.rectangle.stack") }
            SettingsView()
                .tag(AppTab.profile)
                .tabItem { Label("You", systemImage: "person.crop.circle") }
        }
        .tint(JunkTheme.mint)
        .fullScreenCover(isPresented: $showSetupWizard) {
            SetupWizard(
                onComplete: {
                    setupWizardCompleted = true
                    showSetupWizard = false
                },
                onSkip: {
                    setupWizardCompleted = true
                    showSetupWizard = false
                }
            )
            .environmentObject(model)
        }
        .onAppear {
            let arguments = ProcessInfo.processInfo.arguments
            guard !arguments.contains("--skip-onboarding") else { return }
            let profileIsBlank = [model.vault.profile.first, model.vault.profile.last, model.vault.profile.email, model.vault.profile.phone]
                .allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            if arguments.contains("--force-onboarding") || (!setupWizardCompleted && profileIsBlank && model.vault.reports.isEmpty) {
                showSetupWizard = true
            }
        }
        .task { await model.refreshCallProtection() }
    }
}

struct LogView: View {
    @EnvironmentObject private var model: AppModel
    let addAction: () -> Void

    private var reportsThisWeek: Int {
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? .distantPast
        return model.vault.reports.filter { $0.createdAt >= weekAgo }.count
    }

    var body: some View {
        NavigationStack {
            ZStack {
                JunkBackground()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        LogHero(reportCount: model.vault.reports.count, weeklyCount: reportsThisWeek)
                        if model.vault.reports.isEmpty {
                            EmptyLogView(addAction: addAction)
                        } else {
                            reportsList
                        }
                        SiteKingsMark()
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 18)
                }
                .refreshable { model.reload() }
            }
            .navigationTitle("Report the Junk")
            .navigationBarTitleDisplayMode(.inline)
            .junkNavigationStyle()
            .onAppear { model.reload() }
        }
    }

    private var reportsList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("YOUR EVIDENCE LOG")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(JunkTheme.secondaryText)
                Spacer()
                Text("\(model.vault.reports.count) total")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(JunkTheme.secondaryText)
            }
            ForEach(model.vault.reports) { report in
                NavigationLink {
                    ReportDetail(report: report)
                } label: {
                    ReportRow(report: report)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct LogHero: View {
    let reportCount: Int
    let weeklyCount: Int

    var body: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 7) {
                        Eyebrow(text: "Your consumer shield")
                        Text("Turn junk into evidence.")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(JunkTheme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Capture the sender, preserve the message, and build an FCC-ready record.")
                            .font(.subheadline)
                            .foregroundStyle(JunkTheme.secondaryText)
                    }
                    Spacer(minLength: 0)
                    JunkHeroArtwork(compact: true)
                }
                HStack(spacing: 10) {
                    metric(value: "\(reportCount)", label: "saved", icon: "archivebox.fill")
                    metric(value: "\(weeklyCount)", label: "this week", icon: "calendar")
                }
            }
        }
    }

    private func metric(value: String, label: String, icon: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).foregroundStyle(JunkTheme.mint)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(JunkTheme.text)
            Text(label).font(.caption).foregroundStyle(JunkTheme.secondaryText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Capsule().fill(JunkTheme.raised))
    }
}

private struct EmptyLogView: View {
    let addAction: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            JunkCard {
                VStack(alignment: .leading, spacing: 18) {
                    Eyebrow(text: "How it works")
                    FeatureRow(number: "01", title: "Capture", detail: "Log a call, paste a message, or share directly from Messages.", icon: "square.and.pencil")
                    Divider().overlay(JunkTheme.line)
                    FeatureRow(number: "02", title: "Organize", detail: "We preserve the sender, timestamp, content, and your context in one private record.", icon: "tray.full.fill", color: JunkTheme.sky)
                    Divider().overlay(JunkTheme.line)
                    FeatureRow(number: "03", title: "Take action", detail: "Copy a complaint packet or file through your signed-in account when you are ready.", icon: "paperplane.fill", color: JunkTheme.coral)
                }
            }
            Button(action: addAction) {
                PrimaryButtonLabel(title: "Report your first junk", icon: "plus")
            }
            .accessibilityIdentifier("empty.addReport")
        }
    }
}

private struct ReportRow: View {
    let report: JunkReport

    private var icon: String {
        switch report.kind { case "call": "phone.down.fill"; case "email": "envelope.badge.fill"; default: "message.badge.fill" }
    }

    private var tint: Color {
        switch report.kind { case "call": JunkTheme.coral; case "email": JunkTheme.sky; default: JunkTheme.mint }
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 46, height: 46)
                .background(RoundedRectangle(cornerRadius: 14).fill(tint.opacity(0.12)))
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(report.headline).font(.headline).foregroundStyle(JunkTheme.text).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(JunkTheme.secondaryText)
                }
                Text(report.body.isEmpty ? "No message content" : report.body)
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                    .lineLimit(2)
                HStack {
                    StatusPill(text: report.status, color: report.status == "new" ? tint : JunkTheme.mint)
                    Spacer()
                    Text(report.createdAt, style: .relative).font(.caption).foregroundStyle(JunkTheme.secondaryText)
                }
            }
        }
        .padding(15)
        .background(
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .fill(JunkTheme.surface)
                .overlay(RoundedRectangle(cornerRadius: 21).stroke(JunkTheme.line))
        )
    }
}

struct AddView: View {
    private enum Field: Int, CaseIterable { case address, message, note }

    @EnvironmentObject private var model: AppModel
    @State private var kind = "call"
    @State private var address = ""
    @State private var bodyText = ""
    @State private var note = ""
    @State private var saved = false
    @FocusState private var focusedField: Field?
    let savedAction: () -> Void

    private var canSave: Bool {
        !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                JunkBackground()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            AddHero()
                            typePicker
                            reportFields
                            evidenceTip
                            SiteKingsMark()
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 24)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: focusedField) { _, newField in
                        guard let newField else { return }
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(newField, anchor: .center)
                        }
                    }
                }
            }
            .navigationTitle("Report junk")
            .navigationBarTitleDisplayMode(.inline)
            .junkNavigationStyle()
            .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
            .toolbar { keyboardToolbar }
            .overlay { savedOverlay }
        }
    }

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("WHAT REACHED YOU?")
                .font(.caption.weight(.bold))
                .tracking(1.2)
                .foregroundStyle(JunkTheme.secondaryText)
            HStack(spacing: 9) {
                typeButton("call", title: "Call", icon: "phone.down.fill")
                typeButton("text", title: "Text", icon: "message.fill")
                typeButton("email", title: "Email", icon: "envelope.fill")
            }
        }
    }

    private func typeButton(_ value: String, title: String, icon: String) -> some View {
        Button { kind = value } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                Text(title).font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 72)
            .foregroundStyle(kind == value ? JunkTheme.ink : JunkTheme.secondaryText)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(kind == value ? JunkTheme.mint : JunkTheme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(kind == value ? .clear : JunkTheme.line))
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(kind == value ? .isSelected : [])
    }

    private var reportFields: some View {
        JunkCard {
            VStack(spacing: 18) {
                HStack {
                    Eyebrow(text: "The evidence")
                    Spacer()
                    Button("Paste", systemImage: "doc.on.clipboard") { paste() }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(JunkTheme.mint)
                        .accessibilityIdentifier("report.paste")
                }
                LabeledInput(kind == "email" ? "Sender email" : "Sender or number", icon: "person.crop.circle.badge.questionmark") {
                    TextField(kind == "email" ? "sender@example.com" : "(555) 123-4567", text: $address)
                        .textInputAutocapitalization(.never)
                        .keyboardType(kind == "email" ? .emailAddress : .phonePad)
                        .textContentType(kind == "email" ? .emailAddress : .telephoneNumber)
                        .focused($focusedField, equals: .address)
                        .submitLabel(.next)
                        .onSubmit { focusNext() }
                        .accessibilityIdentifier("report.address")
                }
                .id(Field.address)
                LabeledInput("What they sent or said", icon: "quote.bubble") {
                    TextField("Paste the message or summarize the call", text: $bodyText, axis: .vertical)
                        .lineLimit(3...7)
                        .focused($focusedField, equals: .message)
                        .submitLabel(.next)
                        .accessibilityIdentifier("report.message")
                }
                .id(Field.message)
                LabeledInput("Helpful context (optional)", icon: "waveform.badge.mic") {
                    TextField("Voicemail, company name, or why it was unwanted", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                        .focused($focusedField, equals: .note)
                        .submitLabel(.done)
                        .accessibilityIdentifier("report.note")
                }
                .id(Field.note)
            }
        }
    }

    private var evidenceTip: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.shield.fill").font(.title3).foregroundStyle(JunkTheme.mint)
            VStack(alignment: .leading, spacing: 3) {
                Text("Private by default").font(.subheadline.weight(.semibold)).foregroundStyle(JunkTheme.text)
                Text("This report stays on your iPhone unless you sign in and choose to sync or file it.")
                    .font(.caption).foregroundStyle(JunkTheme.secondaryText)
            }
        }
        .padding(.horizontal, 4)
    }

    private var saveBar: some View {
        VStack(spacing: 7) {
            Button(action: save) {
                PrimaryButtonLabel(title: "Save to evidence log", icon: "tray.and.arrow.down.fill")
            }
            .disabled(!canSave)
            .opacity(canSave ? 1 : 0.45)
            .accessibilityIdentifier("report.save")
            if focusedField == nil {
                Text("You decide if and when a report is filed.")
                    .font(.caption2)
                    .foregroundStyle(JunkTheme.secondaryText)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, focusedField == nil ? 8 : 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider().overlay(JunkTheme.line) }
    }

    @ToolbarContentBuilder
    private var keyboardToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            Button(action: focusPrevious) { Image(systemName: "chevron.up") }
                .disabled(focusedField == .address)
                .accessibilityLabel("Previous field")
                .accessibilityIdentifier("keyboard.previous")
            Button(action: focusNext) { Image(systemName: "chevron.down") }
                .disabled(focusedField == .note)
                .accessibilityLabel("Next field")
                .accessibilityIdentifier("keyboard.next")
            Spacer()
            Button("Done") { focusedField = nil }
                .fontWeight(.semibold)
                .accessibilityIdentifier("keyboard.done")
        }
    }

    @ViewBuilder
    private var savedOverlay: some View {
        if saved {
            VStack(spacing: 12) {
                Image(systemName: "checkmark.shield.fill").font(.system(size: 48)).foregroundStyle(JunkTheme.mint)
                Text("Evidence saved")
                    .font(.title3.bold())
                    .accessibilityIdentifier("save.confirmation")
                Text("It is ready in your report log.").font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
            }
            .padding(26)
            .background(RoundedRectangle(cornerRadius: 24).fill(JunkTheme.raised))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(JunkTheme.line))
            .shadow(color: .black.opacity(0.4), radius: 30)
            .transition(.scale.combined(with: .opacity))
            .accessibilityElement(children: .contain)
        }
    }

    private func focusNext() {
        guard let current = focusedField,
              let index = Field.allCases.firstIndex(of: current),
              index + 1 < Field.allCases.count else {
            focusedField = nil
            return
        }
        focusedField = Field.allCases[index + 1]
    }

    private func focusPrevious() {
        guard let current = focusedField,
              let index = Field.allCases.firstIndex(of: current), index > 0 else { return }
        focusedField = Field.allCases[index - 1]
    }

    private func paste() {
        guard let raw = UIPasteboard.general.string, !raw.isEmpty else { return }
        let parsed = Intake.parse(raw, hint: kind)
        kind = parsed.kind
        if parsed.address != "unknown" { address = parsed.address }
        bodyText = parsed.text
    }

    private func save() {
        guard canSave else { return }
        focusedField = nil
        let raw = [address, bodyText].filter { !$0.isEmpty }.joined(separator: "\n")
        model.add(raw: raw, hint: kind, note: note)
        address = ""
        bodyText = ""
        note = ""
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { saved = true }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            await MainActor.run {
                withAnimation { saved = false }
                savedAction()
            }
        }
    }
}

private struct AddHero: View {
    var body: some View {
        HStack(spacing: 14) {
            JunkHeroArtwork(compact: true)
            VStack(alignment: .leading, spacing: 7) {
                Eyebrow(text: "Capture it while it is fresh")
                Text("Build a clean record in under a minute.").font(.title2.bold()).foregroundStyle(JunkTheme.text)
                Text("A sender and message are enough to start. Add context if it helps tell the story.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
            }
        }
        .padding(.vertical, 6)
    }
}

struct ReportDetail: View {
    @EnvironmentObject private var model: AppModel
    let report: JunkReport
    @State private var note = ""
    @State private var copied = false
    @FocusState private var noteFocused: Bool

    var body: some View {
        let current = model.vault.reports.first { $0.id == report.id } ?? report
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    detailHeader(current)
                    if !current.body.isEmpty { messageCard(current.body) }
                    contextCard(current)
                    actionCard(current)
                    SiteKingsMark()
                }
                .padding(18)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Evidence detail")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { noteFocused = false }.fontWeight(.semibold)
            }
        }
        .onAppear { note = current.note }
    }

    private func detailHeader(_ current: JunkReport) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: current.kind == "call" ? "phone.down.fill" : current.kind == "email" ? "envelope.fill" : "message.fill")
                        .foregroundStyle(JunkTheme.coral)
                    Text(current.kind.uppercased()).font(.caption.weight(.bold)).tracking(1.1)
                    Spacer()
                    StatusPill(text: current.status)
                }
                Text(current.headline).font(.title2.bold()).textSelection(.enabled)
                Label(current.createdAt.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
            }
        }
    }

    private func messageCard(_ message: String) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(text: "Content as received")
                Text(message).font(.body).foregroundStyle(JunkTheme.text).textSelection(.enabled)
            }
        }
    }

    private func contextCard(_ current: JunkReport) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Eyebrow(text: "Your context")
                TextField("Add voicemail details, a company name, or notes", text: $note, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($noteFocused)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 15).fill(JunkTheme.raised))
                Button("Save context", systemImage: "checkmark.circle") {
                    var copy = current
                    copy.note = note
                    model.save(copy)
                    noteFocused = false
                }
                .foregroundStyle(JunkTheme.mint)
            }
        }
    }

    private func actionCard(_ current: JunkReport) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 14) {
                Eyebrow(text: "Choose your next step")
                Text("Nothing is sent without your action.").font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                Button {
                    let count = model.vault.reports.filter { $0.address == current.address }.count
                    UIPasteboard.general.string = ComplaintText.packet(report: current, profile: model.vault.profile, sameSender: count)
                    copied = true
                } label: {
                    Label(copied ? "Complaint copied" : "Copy complaint packet", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(JunkTheme.mint)
                Button { Task { await model.file(current) } } label: {
                    PrimaryButtonLabel(title: model.busy ? "Starting filing…" : "File with the FCC", icon: "paperplane.fill")
                }
                .disabled(model.busy)
                if !model.notice.isEmpty {
                    Label(model.notice, systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(JunkTheme.secondaryText)
                }
                Link(destination: URL(string: "https://consumercomplaints.fcc.gov/hc/en-us/requests/new?ticket_form_id=39744")!) {
                    Label("Open the FCC form instead", systemImage: "safari")
                        .font(.footnote.weight(.semibold)).foregroundStyle(JunkTheme.sky)
                }
            }
        }
    }
}

struct GuideView: View {
    let addAction: () -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                JunkBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        guideHero
                        captureOptions
                        nextSteps
                        limitsCard
                        Button(action: addAction) {
                            PrimaryButtonLabel(title: "Report junk now", icon: "plus")
                        }
                        SiteKingsMark()
                    }
                    .padding(18)
                }
            }
            .navigationTitle("How it works")
            .navigationBarTitleDisplayMode(.inline)
            .junkNavigationStyle()
        }
    }

    private var guideHero: some View {
        JunkCard {
            HStack(spacing: 18) {
                JunkHeroArtwork(compact: true)
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow(text: "You stay in control")
                    Text("One place for every unwanted call, text, and email.").font(.title2.bold())
                    Text("Report the Junk turns scattered spam into a useful evidence trail.")
                        .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                }
            }
        }
    }

    private var captureOptions: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 18) {
                Eyebrow(text: "Three easy ways to capture")
                FeatureRow(number: "01", title: "Share from Messages", detail: "Open the spam message, tap Share, then choose Report the Junk. Pin it from More the first time.", icon: "square.and.arrow.up", color: JunkTheme.sky)
                Divider().overlay(JunkTheme.line)
                FeatureRow(number: "02", title: "Use Shortcuts", detail: "The app adds Log junk and Log a junk call actions. No shortcut file import is needed.", icon: "square.stack.3d.up.fill")
                Divider().overlay(JunkTheme.line)
                FeatureRow(number: "03", title: "Enter it here", detail: "Choose Report, paste the content, and add whatever context you remember.", icon: "keyboard.fill", color: JunkTheme.coral)
            }
        }
    }

    private var nextSteps: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 16) {
                Eyebrow(text: "From evidence to action")
                Text("Save first. Decide later.").font(.title3.bold())
                Text("Every entry becomes a dated record. When you are ready, open it to copy an FCC-ready complaint or file through your signed-in account.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                HStack(spacing: 10) {
                    StatusPill(text: "Capture", color: JunkTheme.sky)
                    Image(systemName: "arrow.right").foregroundStyle(JunkTheme.secondaryText)
                    StatusPill(text: "Review")
                    Image(systemName: "arrow.right").foregroundStyle(JunkTheme.secondaryText)
                    StatusPill(text: "File", color: JunkTheme.coral)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var limitsCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.raised.fill").foregroundStyle(JunkTheme.mint)
            VStack(alignment: .leading, spacing: 4) {
                Text("Built around iPhone privacy").font(.headline)
                Text("The app cannot read your call log or messages. Optional Call Protection gives iOS a preloaded list of reported numbers; iOS checks the caller ID and the app never receives or listens to the call.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 22).fill(JunkTheme.mint.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(JunkTheme.mint.opacity(0.22)))
    }
}

struct SettingsView: View {
    private enum Field: Int, CaseIterable {
        case first, last, street, city, state, zip, phone, email, password
    }

    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var callProtection = CallProtection()
    @State private var profile = Profile()
    @State private var password = ""
    @State private var showSetupWizard = false
    @FocusState private var focusedField: Field?

    var body: some View {
        NavigationStack {
            ZStack {
                JunkBackground()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            profileProgress
                            callProtectionCard
                            identityCard
                            accountCard
                            if !model.notice.isEmpty { noticeCard }
                            SiteKingsMark()
                        }
                        .padding(18)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: focusedField) { _, value in
                        guard let value else { return }
                        withAnimation { proxy.scrollTo(value, anchor: .center) }
                    }
                }
            }
            .navigationTitle("You")
            .navigationBarTitleDisplayMode(.inline)
            .junkNavigationStyle()
            .toolbar { settingsKeyboardToolbar }
            .onAppear { profile = model.vault.profile }
            .task { await callProtection.checkStatus() }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await callProtection.checkStatus() }
            }
            .onDisappear { model.saveProfile(profile) }
            .fullScreenCover(isPresented: $showSetupWizard, onDismiss: {
                profile = model.vault.profile
            }) {
                SetupWizard(
                    onComplete: { showSetupWizard = false },
                    onSkip: { showSetupWizard = false }
                )
                .environmentObject(model)
            }
        }
    }

    private var completedFields: Int {
        [profile.first, profile.last, profile.street, profile.city, profile.state, profile.zip, profile.phone, profile.email]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    private var profileProgress: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Eyebrow(text: "FCC profile")
                        Text(profile.readyForFCC ? "Ready to file" : "Complete once, reuse anytime").font(.title3.bold())
                    }
                    Spacer()
                    ZStack {
                        Circle().stroke(JunkTheme.line, lineWidth: 7)
                        Circle()
                            .trim(from: 0, to: Double(completedFields) / 8.0)
                            .stroke(JunkTheme.mint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(completedFields)/8").font(.caption.bold().monospacedDigit())
                    }
                    .frame(width: 58, height: 58)
                }
                Text("Your details are used to prepare a complaint. They remain on this iPhone until you sign in and choose to file.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                Button("Open setup assistant", systemImage: "wand.and.stars") {
                    model.saveProfile(profile)
                    showSetupWizard = true
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(JunkTheme.mint)
                .accessibilityIdentifier("profile.openSetupWizard")
            }
        }
    }

    private var identityCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 14) {
                Eyebrow(text: "Your contact details")
                settingsField("First name", text: $profile.first, field: .first, contentType: .givenName)
                settingsField("Last name", text: $profile.last, field: .last, contentType: .familyName)
                settingsField("Street", text: $profile.street, field: .street, contentType: .streetAddressLine1)
                settingsField("City", text: $profile.city, field: .city, contentType: .addressCity)
                HStack(spacing: 10) {
                    settingsField("State", text: $profile.state, field: .state, contentType: .addressState)
                    settingsField("ZIP", text: $profile.zip, field: .zip, contentType: .postalCode)
                }
                settingsField("Phone receiving junk", text: $profile.phone, field: .phone, contentType: .telephoneNumber, keyboard: .phonePad)
                settingsField("Email", text: $profile.email, field: .email, contentType: .emailAddress, keyboard: .emailAddress)
            }
        }
    }

    private var callProtectionCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16)
                            .fill(JunkTheme.coral.opacity(0.14))
                        Image(systemName: "phone.down.fill")
                            .font(.title2)
                            .foregroundStyle(JunkTheme.coral)
                    }
                    .frame(width: 52, height: 52)

                    VStack(alignment: .leading, spacing: 5) {
                        Eyebrow(text: "Junk Call Protection")
                        Text("Block numbers you’ve reported")
                            .font(.title3.bold())
                    }
                    Spacer(minLength: 0)
                    StatusPill(
                        text: callProtection.statusTitle,
                        color: callProtection.status == .enabled ? JunkTheme.mint : JunkTheme.coral
                    )
                }

                Text("Report the Junk builds a private blocking database from call reports on this iPhone and, when signed in, your synced reports. iOS blocks exact caller-ID matches before they ring.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)

                HStack(spacing: 10) {
                    protectionMetric(value: "\(callProtection.snapshot.numbers.count)", label: "numbers", icon: "number")
                    protectionMetric(value: lastProtectionUpdate, label: "updated", icon: "clock.fill")
                }

                HStack(spacing: 10) {
                    Button {
                        model.saveProfile(profile)
                        Task {
                            await callProtection.refresh(localReports: model.vault.reports, profile: profile)
                        }
                    } label: {
                        Label(callProtection.isRefreshing ? "Updating…" : "Update database", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(JunkTheme.mint)
                    .foregroundStyle(JunkTheme.ink)
                    .disabled(callProtection.isRefreshing)
                    .accessibilityIdentifier("protection.refresh")

                    Button {
                        Task { await callProtection.openSettings() }
                    } label: {
                        Label("iPhone Settings", systemImage: "gearshape.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(JunkTheme.mint)
                    .accessibilityIdentifier("protection.settings")
                }

                if !callProtection.notice.isEmpty {
                    Label(callProtection.notice, systemImage: "info.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(JunkTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var lastProtectionUpdate: String {
        guard callProtection.snapshot.updatedAt != .distantPast else { return "never" }
        return callProtection.snapshot.updatedAt.formatted(.relative(presentation: .named))
    }

    private func protectionMetric(value: String, label: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).foregroundStyle(JunkTheme.mint)
            Text(value).font(.subheadline.bold().monospacedDigit())
            Text(label).font(.caption).foregroundStyle(JunkTheme.secondaryText)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(Capsule().fill(JunkTheme.raised))
    }

    private var accountCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Eyebrow(text: "Optional sync account")
                    Spacer()
                    StatusPill(text: profile.token.isEmpty ? "On-device" : "Signed in", color: profile.token.isEmpty ? JunkTheme.sky : JunkTheme.mint)
                }
                Text("Sign in only if you want reports synced and filing started from this phone.")
                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .focused($focusedField, equals: .password)
                    .submitLabel(.done)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 15).fill(JunkTheme.raised))
                    .id(Field.password)
                HStack(spacing: 10) {
                    Button(model.busy ? "Working…" : "Create account") {
                        model.saveProfile(profile)
                        Task {
                            await model.createAccount(password: password)
                            profile.token = model.vault.profile.token
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(JunkTheme.mint)
                    .foregroundStyle(JunkTheme.ink)
                    .disabled(model.busy || password.count < 8)
                    Button("Sign in") {
                        model.saveProfile(profile)
                        Task {
                            await model.signIn(password: password)
                            profile.token = model.vault.profile.token
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(JunkTheme.mint)
                    .disabled(model.busy || password.isEmpty)
                }
            }
        }
    }

    private var noticeCard: some View {
        Label(model.notice, systemImage: "info.circle.fill")
            .font(.subheadline)
            .foregroundStyle(JunkTheme.text)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(JunkTheme.sky.opacity(0.12)))
    }

    private func settingsField(
        _ title: String,
        text: Binding<String>,
        field: Field,
        contentType: UITextContentType?,
        keyboard: UIKeyboardType = .default
    ) -> some View {
        TextField(title, text: text)
            .textContentType(contentType)
            .keyboardType(keyboard)
            .textInputAutocapitalization(keyboard == .emailAddress || keyboard == .URL ? .never : .words)
            .focused($focusedField, equals: field)
            .submitLabel(field == .password ? .done : .next)
            .onSubmit { focusNextSetting() }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 15).fill(JunkTheme.raised))
            .id(field)
    }

    @ToolbarContentBuilder
    private var settingsKeyboardToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            Button(action: focusPreviousSetting) { Image(systemName: "chevron.up") }
                .disabled(focusedField == .first)
                .accessibilityLabel("Previous field")
            Button(action: focusNextSetting) { Image(systemName: "chevron.down") }
                .disabled(focusedField == .password)
                .accessibilityLabel("Next field")
            Spacer()
            Button("Done") {
                focusedField = nil
                model.saveProfile(profile)
            }
            .fontWeight(.semibold)
        }
    }

    private func focusNextSetting() {
        guard let current = focusedField,
              let index = Field.allCases.firstIndex(of: current),
              index + 1 < Field.allCases.count else {
            focusedField = nil
            model.saveProfile(profile)
            return
        }
        focusedField = Field.allCases[index + 1]
    }

    private func focusPreviousSetting() {
        guard let current = focusedField,
              let index = Field.allCases.firstIndex(of: current), index > 0 else { return }
        focusedField = Field.allCases[index - 1]
    }
}
