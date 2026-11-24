import SwiftUI

@main
struct ReportTheJunkApp: App {
    @StateObject private var model = AppModel()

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
        Task { await sync(report) }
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
            notice = "Account ready. New reports sync to your log."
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
            notice = "Signed in."
        } catch {
            notice = error.localizedDescription
        }
    }

    func file(_ report: JunkReport) async {
        guard vault.profile.readyForFCC else {
            notice = "Add your name, address, phone, and email in Settings first."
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
            notice = "Copied the complaint. Sign in so this phone can file it, or paste it on the FCC site."
            return
        }
        do {
            try await ServerClient.file(remoteID: remote, profile: vault.profile)
            copy.status = "filing"
            JunkStore.update(copy)
            reload()
            notice = "Filing started on the server. It takes about a minute."
        } catch {
            notice = error.localizedDescription
        }
    }
}

struct SiteKingsMark: View {
    var body: some View {
        Text("BY SITEKINGS")
            .font(.caption.weight(.semibold))
            .tracking(1.2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .accessibilityLabel("By SITEKINGS")
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        TabView {
            LogView()
                .tabItem { Label("Log", systemImage: "list.bullet") }
            AddView()
                .tabItem { Label("Add", systemImage: "plus.circle") }
            ShortcutsView()
                .tabItem { Label("Shortcuts", systemImage: "square.stack.3d.up") }
            SettingsView()
                .tabItem { Label("You", systemImage: "person") }
        }
        .tint(Color(red: 0.31, green: 0.79, blue: 0.65))
    }
}

struct LogView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationStack {
            Group {
                if model.vault.reports.isEmpty {
                    ContentUnavailableView("No junk yet", systemImage: "tray",
                                           description: Text("Add one, share from Messages, or run the Log junk shortcut."))
                } else {
                    List(model.vault.reports) { report in
                        NavigationLink {
                            ReportDetail(report: report)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(report.kind.uppercased()).font(.caption.weight(.bold))
                                    Text(report.address).lineLimit(1)
                                    Spacer()
                                    Text(report.status).font(.caption).foregroundStyle(.secondary)
                                }
                                if !report.body.isEmpty {
                                    Text(report.body).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("Report the Junk")
            .safeAreaInset(edge: .bottom) { SiteKingsMark() }
            .onAppear { model.reload() }
        }
    }
}

struct AddView: View {
    @EnvironmentObject var model: AppModel
    @State private var kind = "call"
    @State private var address = ""
    @State private var bodyText = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $kind) {
                    Text("Call").tag("call")
                    Text("Text").tag("text")
                    Text("Email").tag("email")
                }
                TextField(kind == "email" ? "Sender email" : "Number", text: $address)
                TextField("Message or what they said", text: $bodyText, axis: .vertical)
                    .lineLimit(3...8)
                TextField("Voicemail or context", text: $note, axis: .vertical)
                    .lineLimit(2...6)
                Button("Log it") { save() }
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty &&
                              bodyText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .navigationTitle("Log junk")
            .safeAreaInset(edge: .bottom) { SiteKingsMark() }
        }
    }

    private func save() {
        let raw = [address, bodyText].filter { !$0.isEmpty }.joined(separator: "\n")
        model.add(raw: raw, hint: kind, note: note)
        address = ""
        bodyText = ""
        note = ""
    }
}

struct ReportDetail: View {
    @EnvironmentObject var model: AppModel
    let report: JunkReport
    @State private var note = ""
    @State private var copied = false

    var body: some View {
        let current = model.vault.reports.first { $0.id == report.id } ?? report
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(current.kind) from \(current.address)").font(.headline)
                Text(current.body).textSelection(.enabled)
                TextField("Voicemail or context", text: $note, axis: .vertical)
                    .lineLimit(3...8)
                    .textFieldStyle(.roundedBorder)
                Button("Save context") {
                    var copy = current
                    copy.note = note
                    model.save(copy)
                }
                Button(copied ? "Copied" : "Copy complaint") {
                    let n = model.vault.reports.filter { $0.address == current.address }.count
                    UIPasteboard.general.string = ComplaintText.packet(report: current, profile: model.vault.profile, sameSender: n)
                    copied = true
                }
                Button("File with the FCC") { Task { await model.file(current) } }
                    .buttonStyle(.borderedProminent)
                if !model.notice.isEmpty {
                    Text(model.notice).font(.footnote).foregroundStyle(.secondary)
                }
                Link("Open the FCC form", destination: URL(string: "https://consumercomplaints.fcc.gov/hc/en-us/requests/new?ticket_form_id=39744")!)
                    .font(.footnote)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Report")
        .onAppear { note = current.note }
    }
}

struct ShortcutsView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Already on this iPhone") {
                    Text("Installing the app adds two actions to Shortcuts: Log junk, and Log a junk call. You do not import a file.")
                }
                Section("From Messages") {
                    Text("Open the spam text, tap Share, then Report the Junk. The message is saved. The first time, tap More and pin it.")
                }
                Section("What cannot be automatic") {
                    Text("iOS does not let an app read your texts or your call log. A shortcut can run when you tap it, or when you share a message. It cannot watch every incoming text by itself.")
                }
            }
            .navigationTitle("Shortcuts")
            .safeAreaInset(edge: .bottom) { SiteKingsMark() }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var profile = Profile()
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("You, on the FCC form") {
                    TextField("First name", text: $profile.first)
                    TextField("Last name", text: $profile.last)
                    TextField("Street", text: $profile.street)
                    TextField("City", text: $profile.city)
                    TextField("State", text: $profile.state)
                    TextField("ZIP", text: $profile.zip)
                    TextField("Phone that gets the spam", text: $profile.phone)
                    TextField("Email", text: $profile.email)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                }
                Section("Account") {
                    TextField("Server", text: $profile.serverURL)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    SecureField("Password", text: $password)
                    Button(model.busy ? "Working…" : "Create account") {
                        model.saveProfile(profile)
                        Task { await model.createAccount(password: password) }
                    }
                    .disabled(model.busy || password.count < 8)
                    Button("Sign in") {
                        model.saveProfile(profile)
                        Task { await model.signIn(password: password) }
                    }
                    .disabled(model.busy || password.isEmpty)
                    Text(profile.token.isEmpty ? "Not signed in. Reports stay on this phone until you are." : "Signed in. New reports sync.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if !model.notice.isEmpty {
                    Section { Text(model.notice).font(.footnote) }
                }
            }
            .navigationTitle("You")
            .safeAreaInset(edge: .bottom) { SiteKingsMark() }
            .onAppear { profile = model.vault.profile }
            .onDisappear { model.saveProfile(profile) }
        }
    }
}
