import MessageUI
import SafariServices
import SwiftUI

enum DeviceCapabilities {
    /// Demo mode shows the 7726 option so screenshots match a real iPhone.
    static var canSendText: Bool { AppEnvironment.isDemo || MFMessageComposeViewController.canSendText() }
}

struct CommunityPill: View {
    let report: JunkReport

    var body: some View {
        let color = switch report.community {
        case .shared: JunkTheme.mint
        case .waiting: JunkTheme.amber
        case .notShared: JunkTheme.secondaryText
        }
        StatusPill(text: report.communityLabel, color: color)
    }
}

struct SettingsLinkRow: View {
    let title: String
    let detail: String
    let icon: String
    let color: Color
    var showsChevron = true

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 13).fill(color.opacity(0.13)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(JunkTheme.text)
                Text(detail).font(.caption).foregroundStyle(JunkTheme.secondaryText)
            }
            Spacer()
            if showsChevron {
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(JunkTheme.secondaryText)
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Send to more places

private enum ComposeRequest: Identifiable {
    case text(recipient: String, body: String, destination: Destination)
    case mail(recipient: String, subject: String, body: String, destination: Destination)

    var id: String {
        switch self {
        case .text(let r, _, _), .mail(let r, _, _, _): r
        }
    }

    var destination: Destination {
        switch self {
        case .text(_, _, let d), .mail(_, _, _, let d): d
        }
    }
}

struct SendMorePlacesCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    let report: JunkReport
    @State private var compose: ComposeRequest?
    @State private var profilePrompt = false
    @State private var agency: AgencyFilingKind?
    @State private var chooseFTCForm = false
    @State private var showStateComplaint = false
    @State private var preparingComplaint = false
    @State private var copiedCarrierSender = false
    @State private var carrierSendFailed = false

    private var stateRoute: StateComplaintRoute { StateComplaintRoute(state: model.vault.profile.state) }
    private var current: JunkReport { model.vault.reports.first { $0.id == report.id } ?? report }

    private var destinations: [Destination] {
        Destination.guided(for: report, settings: model.settings, canSendText: DeviceCapabilities.canSendText)
    }

    private var pastDestinations: [Destination] {
        let receipts = current.destinationsSent + current.destinationsReportedFiled + current.destinationsAwaitingReceipt
        return Destination.allCases.filter { receipts.contains($0.rawValue) && !destinations.contains($0) }
    }

    var body: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 14) {
                Text("Agency and carrier filing").font(.headline)
                if current.destinationsSent.isEmpty && current.destinationsReportedFiled.isEmpty
                    && current.destinationsAwaitingReceipt.isEmpty {
                    Text("No external filing recorded.")
                        .font(.subheadline)
                        .foregroundStyle(JunkTheme.secondaryText)
                }
                ForEach(pastDestinations) { destination in
                    LabeledContent(destination.shortTitle) {
                        if current.destinationsSent.contains(destination.rawValue) {
                            Text(destination == .fcc || destination == .ftc ? "Submitted" : "Sent")
                        } else if current.destinationsReportedFiled.contains(destination.rawValue) {
                            Text("Reported filed")
                        } else {
                            Text("Awaiting receipt")
                        }
                    }
                    .font(.subheadline)
                }
                if destinations.isEmpty {
                    Text("Manage filing options under You › Where reports go.")
                        .font(.subheadline)
                        .foregroundStyle(JunkTheme.secondaryText)
                } else {
                    Text("Review each report before sending. Opening a form does not submit it.")
                        .font(.subheadline)
                        .foregroundStyle(JunkTheme.secondaryText)
                    if preparingComplaint {
                        ProgressView("Preparing complaint…")
                            .font(.caption)
                    }
                    ForEach(destinations) { destination in
                        row(destination)
                        if destination == .carrier7726 { carrierFollowUp }
                    }
                }
            }
        }
        .alert("Finish your profile first", isPresented: $profilePrompt) {
            Button("Continue with available details") { run(.fcc) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The FCC form asks for your name and mailing address. Add them under You, or fill them in on the form.")
        }
        .confirmationDialog("What are you reporting to the FTC?", isPresented: $chooseFTCForm, titleVisibility: .visible) {
            Button("Unwanted call") { agency = .ftcUnwantedCall }
            Button("Scam or fraud") { agency = .ftcFraud }
        }
        .sheet(item: $agency) { kind in
            FCCFilingView(
                kind: kind,
                draft: FCCDraft(profile: model.vault.profile, report: report,
                                description: packet(for: kind.destination, includeFooter: false),
                                communitySummary: model.communitySummary(for: report)),
                fallbackPacket: packet(for: kind.destination),
                attempted: { model.recordAgencyAttempt(kind.destination, on: report) },
                rejected: { model.clearRejectedAgencyAttempt(kind.destination, on: report) },
                reportedFiled: { model.recordAgencyConfirmationFromUser(kind.destination, on: report) },
                submitted: { model.markSent(kind.destination, on: report) }
            )
        }
        .sheet(isPresented: $showStateComplaint) {
            StateComplaintFilingView(route: stateRoute, packet: packet(for: .stateAG, includeFooter: false)) {
                model.recordAgencyConfirmationFromUser(.stateAG, on: report)
            }
        }
        .sheet(item: $compose) { request in
            switch request {
            case .text(let recipient, let body, let destination):
                MessageComposer(recipient: recipient, body: body) { result in
                    carrierSendFailed = result == .failed
                    if result == .sent { model.markSent(destination, on: report) }
                }
                .ignoresSafeArea()
            case .mail(let recipient, let subject, let body, let destination):
                MailComposer(recipient: recipient, subject: subject, body: body) { sent in
                    if sent { model.markSent(destination, on: report) }
                }
                .ignoresSafeArea()
            }
        }
    }

    private func row(_ destination: Destination) -> some View {
        let done = current.destinationsSent.contains(destination.rawValue)
        let filed = current.destinationsReportedFiled.contains(destination.rawValue)
        let pending = current.destinationsAwaitingReceipt.contains(destination.rawValue)
        let agencyForm = destination == .fcc || destination == .ftc
        return Button {
            if destination == .fcc, !model.vault.profile.readyForFCC {
                profilePrompt = true
            } else {
                run(destination)
            }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: destination.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(done ? JunkTheme.mint : JunkTheme.sky)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 12).fill((done ? JunkTheme.mint : JunkTheme.sky).opacity(0.13)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(destination.shortTitle).font(.headline).foregroundStyle(JunkTheme.text)
                    Text(destination == .stateAG ? stateComplaintDetail : destination.detail)
                        .font(.caption)
                        .foregroundStyle(JunkTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 6)
                if done {
                    StatusPill(text: agencyForm ? "Submitted" : "Sent", color: JunkTheme.mint)
                } else if filed {
                    StatusPill(text: "Reported filed", color: JunkTheme.sky)
                } else if pending {
                    StatusPill(text: "Awaiting receipt", color: JunkTheme.amber)
                } else {
                    StatusPill(text: agencyForm ? "Review" : nextAction(for: destination), color: JunkTheme.sky)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16).fill(JunkTheme.raised))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(done || filed || preparingComplaint)
        .accessibilityIdentifier("destination.\(destination.rawValue)")
    }

    private func nextAction(for destination: Destination) -> String {
        if destination == .carrier7726 { return "Ready to send" }
        if destination == .stateAG && stateRoute.requiresSouthCarolinaAccount { return "Sign-in required" }
        return "To send"
    }

    private var carrierFollowUp: some View {
        VStack(alignment: .leading, spacing: 8) {
            if carrierSendFailed {
                Label("The text couldn’t be sent. Tap Your carrier (7726) to try again.", systemImage: "exclamationmark.circle")
                    .foregroundStyle(JunkTheme.coral)
            }
            if current.destinationsSent.contains(Destination.carrier7726.rawValue) {
                if let date = current.carrierReportSentAt {
                    Text("Text sent \(date.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(JunkTheme.mint)
                        .accessibilityIdentifier("carrier.sentDate")
                }
                Text("If 7726 asks for the sender, reply in Messages with the number or short code shown on the original text.")
            }
            if let sender = Destination.carrierSender(for: current) {
                Button {
                    UIPasteboard.general.string = sender
                    copiedCarrierSender = true
                } label: {
                    Label(copiedCarrierSender ? "Sender copied" : "Copy sender number", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .tint(JunkTheme.mint)
                .accessibilityIdentifier("carrier.copySender")
            }
        }
        .font(.footnote)
        .foregroundStyle(JunkTheme.secondaryText)
        .padding(.horizontal, 12)
    }

    private var stateComplaintDetail: String {
        guard let state = stateRoute.name else { return "Add your state under You or choose it from the directory." }
        return "Prepare and file with consumer protection in \(state)."
    }

    private func run(_ destination: Destination) {
        Task { await Telemetry.shared.record("destination_opened", ["destination": destination.rawValue, "kind": report.kind]) }
        switch destination.action(for: report) {
        case .automatic:
            return
        case .fccForm:
            prepareComplaint { agency = .fcc }
        case .ftcForm:
            prepareComplaint {
                if report.kind.lowercased() == "call" { chooseFTCForm = true }
                else { agency = .ftcFraud }
            }
        case .stateComplaint:
            prepareComplaint { showStateComplaint = true }
        case .open(let url):
            openURL(url)
        case .textMessage(let recipient):
            carrierSendFailed = false
            compose = .text(recipient: recipient, body: report.body, destination: destination)
        case .email(let recipient):
            let subject = "Phishing report: \(report.address)"
            if MFMailComposeViewController.canSendMail() {
                compose = .mail(recipient: recipient, subject: subject, body: report.body, destination: destination)
            } else {
                var components = URLComponents()
                components.scheme = "mailto"
                components.path = recipient
                components.queryItems = [
                    URLQueryItem(name: "subject", value: subject),
                    URLQueryItem(name: "body", value: report.body),
                ]
                if let url = components.url {
                    openURL(url)
                }
            }
        }
    }

    private func prepareComplaint(_ open: @escaping () -> Void) {
        preparingComplaint = true
        Task {
            await model.refreshCommunityLookup(for: report)
            preparingComplaint = false
            open()
        }
    }

    private func packet(for destination: Destination, includeFooter: Bool = true) -> String {
        let count = model.vault.reports.filter { $0.address == report.address }.count
        let footer: [String]
        switch destination {
        case .ftc:
            footer = [
                "File at https://reportfraud.ftc.gov",
                "Do Not Call complaints: https://www.donotcall.gov/report.html",
            ]
        case .stateAG:
            footer = ["State consumer complaint: \(stateRoute.url.absoluteString)"]
        default:
            footer = ComplaintText.fccFooter
        }
        return ComplaintText.packet(report: report, profile: model.vault.profile, sameSender: count,
                                    communitySummary: model.communitySummary(for: report), footer: includeFooter ? footer : [])
    }
}

private struct StateComplaintFilingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var copied = false
    @State private var showPortal = false
    @State private var confirmFiled = false
    let route: StateComplaintRoute
    let packet: String
    let reportedFiled: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(route.name ?? "Choose your state", systemImage: "scalemass.fill")
                        .accessibilityIdentifier("stateComplaint.jurisdiction")
                    Text(instructions)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if route.requiresSouthCarolinaAccount {
                        Button(copied ? "Complaint copied" : "Copy complaint") {
                            UIPasteboard.general.string = packet
                            copied = true
                        }
                        .accessibilityIdentifier("stateComplaint.copy")
                        Button("Sign in or register in browser") { openURL(route.url) }
                            .accessibilityIdentifier("stateComplaint.openPortal")
                    } else {
                        Button(route.name == nil ? "Copy complaint and choose state" : "Copy complaint and open portal") {
                            UIPasteboard.general.string = packet
                            showPortal = true
                        }
                        .accessibilityIdentifier("stateComplaint.openPortal")
                    }
                }
                Section {
                    Button("Already filed?") { confirmFiled = true }
                        .accessibilityIdentifier("stateComplaint.alreadyFiled")
                } footer: {
                    Text("After the state confirms your filing, record it in your evidence log.")
                }
            }
            .navigationTitle("State complaint")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .sheet(isPresented: $showPortal) {
                StateComplaintBrowser(url: route.url)
                    .ignoresSafeArea()
            }
            .alert("Record a filing you already confirmed?", isPresented: $confirmFiled) {
                Button("I received confirmation") {
                    reportedFiled()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private var instructions: String {
        if route.requiresSouthCarolinaAccount {
            return "Copy your complaint, then sign in or register with South Carolina Consumer Affairs in your browser. Paste your complaint into the state’s form."
        }
        if route.name == nil {
            return "Add a state under You for direct routing, or choose your state in the directory. Paste your prepared complaint into the state’s form."
        }
        return "Follow your state’s filing instructions and paste your prepared complaint into its form."
    }
}

private struct StateComplaintBrowser: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ viewController: SFSafariViewController, context: Context) {}
}

struct ReportProtectionReceipt: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var protection: CallProtection
    let report: JunkReport

    var body: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Personal protection").font(.headline)
                if let number = report.blockableNumber {
                    protectionStatus(for: number)
                } else {
                    Text("This report has no phone number eligible for call blocking.")
                        .font(.subheadline)
                        .foregroundStyle(JunkTheme.secondaryText)
                        .accessibilityIdentifier("receipt.protection")
                }
            }
        }
    }

    @ViewBuilder
    private func protectionStatus(for number: Int64) -> some View {
        if model.settings.allowedCallNumbers.contains(number) {
            Label("On your Always Allow list", systemImage: "checkmark.shield")
                .foregroundStyle(JunkTheme.mint)
                .accessibilityIdentifier("receipt.protection")
        } else {
            let explicitBlock = model.settings.personallyBlockedCallNumbers.contains(number)
            let reportedBlock = BlocklistBuilder.localNumbers(model.vault.reports).contains(number)
            if explicitBlock || reportedBlock {
                Label("On your personal block list", systemImage: "hand.raised.fill")
                    .accessibilityIdentifier("receipt.protection")
                Text(protection.isCurrent
                     ? "iPhone has loaded your current call protection list."
                     : protection.statusDetail)
                    .font(.caption)
                    .foregroundStyle(JunkTheme.secondaryText)
                if explicitBlock && !reportedBlock {
                    Button("Remove personal block") { model.setPersonalBlock(number, blocked: false) }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("receipt.removeBlock")
                }
                Button("Always allow") { model.setAllowedNumber(number, allowed: true) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("receipt.allow")
            } else {
                Button("Block caller", systemImage: "hand.raised.fill") {
                    model.setPersonalBlock(number, blocked: true)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("receipt.block")
            }
        }
    }
}

struct CommunityReceipt: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmSharing = false
    @State private var sharing = false
    let report: JunkReport

    var body: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Community sharing").font(.headline)
                CommunityPill(report: report)
                    .accessibilityIdentifier("receipt.community")
                if report.canShare {
                    if model.settings.communityEnabled {
                        Button("Share this report", systemImage: "person.3.fill") { confirmSharing = true }
                            .buttonStyle(.bordered)
                            .disabled(sharing)
                            .accessibilityIdentifier("receipt.share")
                    } else {
                        NavigationLink("Manage community sharing") { DestinationsView() }
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
        }
        .alert("Share this report with the community?", isPresented: $confirmSharing) {
            Button("Keep private", role: .cancel) {}
            Button("Share this report") {
                sharing = true
                Task {
                    await model.shareReviewedReport(report)
                    sharing = false
                }
            }
        } message: {
            Text("Share the sender, report type, message, time, app version, and anonymous installation ID. Your reporting profile and notes stay on this iPhone.")
        }
    }
}

struct PrivateReportsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let reports = model.vault.visibleReports.filter(\.offerReview)
        List {
            Section {
                ForEach(reports) { report in
                    NavigationLink {
                        ReportDetail(report: report)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(report.headline).font(.headline)
                            Text(report.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(JunkTheme.secondaryText)
                        }
                    }
                    .accessibilityIdentifier("privateReport.row")
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Keep private") {
                            JunkStore.modify(id: report.id) { $0.communityReviewDismissed = true }
                            model.reload()
                        }
                    }
                }
            } header: {
                Text(reports.isEmpty ? "No private reports available to share." : "Choose a report to review and share individually.")
            }
            if !model.settings.communityEnabled {
                NavigationLink("Manage community sharing") { DestinationsView() }
            }
        }
        .scrollContentBackground(.hidden)
        .background(JunkBackground())
        .navigationTitle("Review private reports")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
    }
}

struct SavedReportSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let reportID: UUID

    var body: some View {
        NavigationStack {
            ZStack {
                JunkBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let report = model.vault.reports.first(where: { $0.id == reportID }) {
                            JunkCard {
                                HStack(spacing: 14) {
                                    Image(systemName: "checkmark.shield.fill")
                                        .font(.system(size: 40))
                                        .foregroundStyle(JunkTheme.mint)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("Report saved")
                                            .font(.title2.bold())
                                            .accessibilityIdentifier("save.confirmation")
                                        Text(report.headline)
                                            .font(.subheadline)
                                            .foregroundStyle(JunkTheme.secondaryText)
                                    }
                                }
                            }
                            ReportProtectionReceipt(report: report)
                            CommunityReceipt(report: report)
                            SendMorePlacesCard(report: report)
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Report receipt")
            .navigationBarTitleDisplayMode(.inline)
            .junkNavigationStyle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("sheet.done")
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct MessageComposer: UIViewControllerRepresentable {
    let recipient: String
    let body: String
    let onFinish: (MessageComposeResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.recipients = [recipient]
        controller.body = body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: (MessageComposeResult) -> Void
        init(onFinish: @escaping (MessageComposeResult) -> Void) { self.onFinish = onFinish }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            onFinish(result)
            controller.dismiss(animated: true)
        }
    }
}

private struct MailComposer: UIViewControllerRepresentable {
    let recipient: String
    let subject: String
    let body: String
    let onFinish: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.setToRecipients([recipient])
        controller.setSubject(subject)
        controller.setMessageBody(body, isHTML: false)
        controller.mailComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: (Bool) -> Void
        init(onFinish: @escaping (Bool) -> Void) { self.onFinish = onFinish }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            onFinish(result == .sent)
            controller.dismiss(animated: true)
        }
    }
}

// MARK: - Where reports go

struct DestinationToggleList: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 12) {
            ForEach(Destination.visible(canSendText: DeviceCapabilities.canSendText)) { destination in
                JunkCard {
                    Toggle(isOn: Binding(
                        get: { model.settings.isEnabled(destination) },
                        set: { model.setDestination(destination, enabled: $0) }
                    )) {
                        HStack(alignment: .top, spacing: 13) {
                            Image(systemName: destination.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(destination.mode == .automatic ? JunkTheme.mint : JunkTheme.sky)
                                .frame(width: 40, height: 40)
                                .background(RoundedRectangle(cornerRadius: 12).fill(
                                    (destination.mode == .automatic ? JunkTheme.mint : JunkTheme.sky).opacity(0.13)
                                ))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(destination.title).font(.headline).foregroundStyle(JunkTheme.text)
                                Text(destination.detail)
                                    .font(.caption)
                                    .foregroundStyle(JunkTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 6) {
                                    StatusPill(
                                        text: destination == .stateAG && StateComplaintRoute(state: model.vault.profile.state).requiresSouthCarolinaAccount
                                            ? "Sign-in required" : destination.stepLabel,
                                        color: destination.mode == .automatic ? JunkTheme.mint : JunkTheme.sky
                                    )
                                    Text(destination.kindsLabel)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(JunkTheme.secondaryText)
                                }
                            }
                        }
                    }
                    .tint(JunkTheme.mint)
                    .accessibilityIdentifier("toggle.\(destination.rawValue)")
                }
            }
        }
    }
}

struct PrivacySummary: View {
    var body: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 13) {
                Eyebrow(text: "Our privacy promise")
                Text("Your profile stays on this iPhone. You choose whether to share junk reports and usage statistics.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(JunkTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Label {
                    Text("**Community reports:** when enabled, we receive the reported sender, the message, its type and time, the app version, and a random installation ID you can reset.")
                } icon: {
                    Image(systemName: "arrow.up.circle.fill").foregroundStyle(JunkTheme.mint)
                }
                .font(.footnote)
                .foregroundStyle(JunkTheme.secondaryText)
                Label {
                    Text("**Usage statistics:** when enabled, basic app events and a separate anonymous activity count help us understand how the app is used. Your profile can fill complaints you choose to submit.")
                } icon: {
                    Image(systemName: "lock.fill").foregroundStyle(JunkTheme.mint)
                }
                .font(.footnote)
                .foregroundStyle(JunkTheme.secondaryText)
            }
        }
    }
}

struct DestinationsView: View {
    var body: some View {
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Eyebrow(text: "Where reports go")
                        Text("One report. Every place that can act on it.")
                            .font(.title2.bold())
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Choose filing options and whether to share new reports with the community. Review earlier private reports one at a time in Log.")
                            .font(.subheadline)
                            .foregroundStyle(JunkTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    DestinationToggleList()
                    PrivacySummary()
                    NavigationLink {
                        PrivacyView()
                    } label: {
                        Label("Privacy details", systemImage: "hand.raised.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(JunkTheme.sky)
                    }
                    SiteKingsMark()
                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Where reports go")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
    }
}

// MARK: - Privacy

struct PrivacyView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmReset = false
    @State private var confirmErase = false
    @State private var resetting = false
    @State private var installID = ""

    var body: some View {
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PrivacySummary()
                    JunkCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle(isOn: Binding(get: { model.settings.shareUsage }, set: { model.setShareUsage($0) })) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Share anonymous usage statistics").font(.headline)
                                    Text("Share simple usage totals, including a 30-day count of active installations. The count uses a random token separate from your reports.")
                                        .font(.caption)
                                        .foregroundStyle(JunkTheme.secondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .tint(JunkTheme.mint)
                            .disabled(model.erasingLocalData)
                            .accessibilityIdentifier("toggle.usage")
                        }
                    }
                    JunkCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Eyebrow(text: "Anonymous ID")
                            Text("A random ID made on this iPhone. It lets you delete what you shared. It is not linked to you.")
                                .font(.subheadline)
                                .foregroundStyle(JunkTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(installID.isEmpty ? "—" : String(installID.prefix(8)) + "…")
                                .font(.callout.monospaced())
                                .foregroundStyle(JunkTheme.text)
                            Button {
                                confirmReset = true
                            } label: {
                                Label(resetting ? "Resetting…" : "Reset anonymous ID", systemImage: "arrow.counterclockwise")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(JunkTheme.coral)
                            .disabled(resetting || model.erasingLocalData)
                            .accessibilityIdentifier("privacy.resetID")
                            if !model.notice.isEmpty {
                                Label(model.notice, systemImage: "info.circle.fill")
                                    .font(.footnote)
                                    .foregroundStyle(JunkTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    JunkCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Eyebrow(text: "On this iPhone")
                            Text("Delete your log, profile, preferences and downloaded protection lists from this iPhone.")
                                .font(.subheadline)
                                .foregroundStyle(JunkTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                            Button(role: .destructive) {
                                confirmErase = true
                            } label: {
                                Label(model.erasingLocalData ? "Deleting…" : "Delete local data", systemImage: "trash")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(JunkTheme.coral)
                            .disabled(resetting || model.erasingLocalData)
                            .accessibilityIdentifier("privacy.eraseLocalData")
                        }
                    }
                    Link(destination: ServiceEndpoint.privacyPolicy) {
                        Label("Read the privacy policy", systemImage: "safari")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(JunkTheme.sky)
                    }
                    .accessibilityIdentifier("privacy.policyLink")
                    SiteKingsMark()
                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
        .onAppear {
            model.notice = ""
            installID = InstallIDStore().existing() ?? ""
        }
        .confirmationDialog("Reset anonymous ID?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Delete shared data and reset", role: .destructive) {
                resetting = true
                Task {
                    _ = await model.resetInstallID()
                    installID = InstallIDStore().current()
                    resetting = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the reports and usage statistics this iPhone shared, then makes a new ID. Your log on this iPhone stays.")
        }
        .alert("Delete local data?", isPresented: $confirmErase) {
            Button("Delete from this iPhone", role: .destructive) {
                Task {
                    await model.eraseLocalData()
                    installID = InstallIDStore().existing() ?? ""
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently erases your data on this iPhone, including the anonymous ID. Previously shared data stays on the server. To delete it, cancel and use Reset anonymous ID first. Once the ID is erased, this app can no longer delete data it shared under that ID.")
        }
    }
}

// MARK: - Call Protection

struct NativeReportingSetupCard: View {
    var body: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("Report from Phone and Messages", systemImage: "exclamationmark.bubble")
                    .font(.headline)
                    .foregroundStyle(JunkTheme.mint)
                    .accessibilityIdentifier("nativeReporting.heading")
                Text("Open Settings › Apps › Phone › SMS/Call Reporting and select Block The Junk.")
                    .font(.subheadline)
                    .accessibilityIdentifier("nativeReporting.settingsPath")
                Text("In Phone, swipe left on a recent call and tap Report when available. In Messages, use Report Messages when offered. Tap Done to save the evidence. Then open Block The Junk › Protect › Recent callers and choose Report spam to review and file a complaint. Opening a form does not submit it.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CallProtectionSetupDirections: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Turn on Block The Junk in iPhone Settings").font(.headline)
            Text("Go to Settings › Apps › Phone › Call Blocking & Identification and turn on Junk Call Protection. Return to Block The Junk to check the status.")
                .font(.subheadline)
                .foregroundStyle(JunkTheme.secondaryText)
                .accessibilityIdentifier("protection.extensionDirections")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ProtectionStatusSummary: View {
    @EnvironmentObject private var protection: CallProtection

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            StatusPill(text: protection.statusTitle, color: protection.isCurrent ? JunkTheme.mint : JunkTheme.coral)
                .accessibilityIdentifier("protection.status")
            Text(protection.statusDetail)
                .font(.subheadline)
                .foregroundStyle(JunkTheme.secondaryText)
            if let date = protection.lastLoadedAt {
                Text("Last loaded by iPhone: \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote)
                    .foregroundStyle(JunkTheme.secondaryText)
                    .accessibilityIdentifier("protection.lastLoaded")
            }
            if !protection.notice.isEmpty {
                Label(protection.notice, systemImage: "info.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(JunkTheme.secondaryText)
                    .accessibilityIdentifier("protection.notice")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ProtectionCoverageSummary: View {
    @EnvironmentObject private var protection: CallProtection
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        if protection.isCurrent {
            VStack(alignment: .leading, spacing: 8) {
                if dynamicType.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        blocks
                        labels
                    }
                } else {
                    HStack(spacing: 18) {
                        blocks
                        labels
                    }
                }
                Text(protection.labelsUnavailable ? "Update protection to download current labels." : "\(protection.coveredCount.formatted()) total numbers in your protection lists")
                    .font(.footnote)
                    .foregroundStyle(JunkTheme.secondaryText)
                    .accessibilityIdentifier("protection.coveredCount")
            }
        } else {
            Text("Counts appear after iPhone loads your protection lists.")
                .font(.footnote)
                .foregroundStyle(JunkTheme.secondaryText)
                .accessibilityIdentifier("protection.coveragePending")
        }
    }

    private var blocks: some View {
        metric("\(protection.blockedCount.formatted()) numbers to block", icon: "phone.down.fill")
            .accessibilityIdentifier("protection.blockedCount")
    }

    private var labels: some View {
        metric(protection.labelsUnavailable ? "Labels unavailable" : "\(protection.suspectedCount.formatted()) spam labels", icon: "tag.fill")
            .accessibilityIdentifier("protection.labelCount")
    }

    private func metric(_ title: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(JunkTheme.mint).accessibilityHidden(true)
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(JunkTheme.text)
        .accessibilityElement(children: .combine)
    }
}

struct RecentCallersLink: View {
    var identifier = "recentCallers.open"
    var body: some View {
        NavigationLink {
            RecentCallersView()
        } label: {
            JunkCard {
                SettingsLinkRow(
                    title: "Recent callers",
                    detail: "Block a number or review a report",
                    icon: "clock.arrow.circlepath",
                    color: JunkTheme.mint
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

private struct RecentCallersView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var protection: CallProtection
    @FocusState private var numberFocused: Bool
    @State private var entry = ""
    @State private var draft: Caller?
    @State private var pendingRemoval: Caller?

    private struct Caller: Identifiable {
        let id: Int64
        var address: String { "+\(id)" }
    }

    private var recentReports: ArraySlice<JunkReport> {
        var seen = Set<Int64>()
        return model.vault.visibleReports
            .filter { $0.kind == "call" }
            .sorted { $0.createdAt > $1.createdAt }
            .filter {
                guard let number = blockableNumber($0.address) else { return false }
                return seen.insert(number).inserted
            }
            .prefix(20)
    }

    private var enteredNumber: Int64? { blockableNumber(entry) }

    var body: some View {
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    numberCard
                    historyCard
                    if !model.settings.personallyBlockedCallNumbers.isEmpty {
                        personalBlocksCard
                    }
                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Recent callers")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
        .onAppear { model.reload() }
        .sheet(item: $draft) { caller in
            AddView(caller: caller.address, closeAction: { draft = nil })
        }
        .alert("Remove personal block?", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        ), presenting: pendingRemoval) { caller in
            Button("Keep block", role: .cancel) {}
            Button("Remove", role: .destructive) { model.setPersonalBlock(caller.id, blocked: false) }
        } message: { _ in
            Text("Call reports and community protection can still block this number. Use Always Allow in Call Protection to let it through.")
        }
    }

    private var numberCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Add a caller").font(.headline)
                Text("Copy a number from Phone and paste it here, or share a contact card or call-details screenshot to Block The Junk.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                HStack {
                    TextField("Caller’s number", text: $entry)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .textFieldStyle(.roundedBorder)
                        .focused($numberFocused)
                        .accessibilityIdentifier("recentCallers.number")
                    PasteButton(payloadType: String.self) { values in
                        if let value = values.first { entry = value }
                    }
                    .labelStyle(.iconOnly)
                    .tint(JunkTheme.mint)
                }
                if let enteredNumber {
                    VStack(alignment: .leading, spacing: 8) {
                        blockAction(enteredNumber)
                        newReportButton(enteredNumber)
                    }
                } else if !entry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Enter a full phone number. Include + and the country code for an international number.")
                        .font(.caption)
                        .foregroundStyle(JunkTheme.secondaryText)
                }
            }
        }
    }

    private var historyCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 14) {
                Text("Logged calls").font(.headline)
                Text("Calls you’ve shared or logged here. Your full history is in the Phone app.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                if recentReports.isEmpty {
                    Text("No callers logged yet.").font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                }
                ForEach(recentReports) { report in
                    if let number = blockableNumber(report.address) {
                        Divider()
                        VStack(alignment: .leading, spacing: 8) {
                            Text(report.address).font(.subheadline.weight(.semibold))
                            Text("Logged \(report.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(JunkTheme.secondaryText)
                            blockAction(number)
                            NavigationLink {
                                ReportDetail(report: report)
                            } label: {
                                Label("Report spam", systemImage: "doc.text")
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("recentCallers.review.\(number)")
                        }
                    }
                }
            }
        }
    }

    private var personalBlocksCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Personal blocks").font(.headline)
                Text(protection.isCurrent
                     ? "iPhone has loaded the current protection list."
                     : "Enable or update Call Protection to load your blocks on this iPhone.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                ForEach(model.settings.personallyBlockedCallNumbers.sorted(), id: \.self) { number in
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text(Caller(id: number).address).font(.subheadline.weight(.semibold))
                        if let report = recentReports.first(where: { blockableNumber($0.address) == number }) {
                            NavigationLink {
                                ReportDetail(report: report)
                            } label: {
                                Label("Report spam", systemImage: "doc.text")
                            }
                            .buttonStyle(.bordered)
                        } else {
                            newReportButton(number)
                        }
                        Button("Remove personal block", systemImage: "minus.circle", role: .destructive) {
                            pendingRemoval = Caller(id: number)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("recentCallers.remove.\(number)")
                    }
                }
            }
        }
    }

    private func newReportButton(_ number: Int64) -> some View {
        Button("Report spam", systemImage: "doc.text") {
            numberFocused = false
            draft = Caller(id: number)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("recentCallers.newReport.\(number)")
    }

    @ViewBuilder
    private func blockAction(_ number: Int64) -> some View {
        if model.settings.allowedCallNumbers.contains(number) {
            VStack(alignment: .leading, spacing: 8) {
                Label("On Always Allow", systemImage: "checkmark.shield")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                HStack {
                    Button("Remove from Always Allow", systemImage: "xmark.circle", role: .destructive) {
                        model.setAllowedNumber(number, allowed: false)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("recentCallers.removeAllowed.\(number)")
                    Button("Block caller", systemImage: "hand.raised.fill") {
                        numberFocused = false
                        model.setAllowedNumber(number, allowed: false)
                        model.setPersonalBlock(number, blocked: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(JunkTheme.coral)
                    .foregroundStyle(JunkTheme.ink)
                    .accessibilityIdentifier("recentCallers.blockAfterRemove.\(number)")
                }
            }
        } else if model.settings.personallyBlockedCallNumbers.contains(number) {
            Label("On your personal block list", systemImage: "hand.raised.fill")
                .font(.subheadline)
                .foregroundStyle(JunkTheme.mint)
                .accessibilityIdentifier("recentCallers.blocked.\(number)")
        } else {
            Button("Block caller", systemImage: "hand.raised.fill") {
                numberFocused = false
                model.setPersonalBlock(number, blocked: true)
            }
            .buttonStyle(.borderedProminent)
            .tint(JunkTheme.mint)
            .foregroundStyle(JunkTheme.ink)
            .accessibilityIdentifier("recentCallers.block.\(number)")
        }
    }

    private func blockableNumber(_ raw: String) -> Int64? {
        guard let number = BlocklistBuilder.phoneNumber(from: raw),
              number >= BlocklistBuilder.minimumBlockable else { return nil }
        return number
    }
}

struct CallProtectionView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var protection: CallProtection
    @Environment(\.scenePhase) private var scenePhase
    @State private var allowNumber = ""
    @FocusState private var allowNumberFocused: Bool

    var body: some View {
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statusCard
                    RecentCallersLink()
                    MessageFilterLink()
                    NativeReportingSetupCard()
                    screeningCard
                    BlockedRangesCard()
                    unknownCallerCard
                    communityCard
                    allowlistCard
                    Label("iOS compares the incoming caller ID on your iPhone. Block The Junk never receives, records, or listens to calls. Numbers shorter than 10 digits, like 911, are never blocked.", systemImage: "lock.shield.fill")
                        .font(.footnote)
                        .foregroundStyle(JunkTheme.secondaryText)
                        .padding(.horizontal, 4)
                    SiteKingsMark()
                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Call Protection")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
        .task {
            await model.refreshCallProtection(force: false)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await model.refreshCallProtection(force: false) }
        }
    }

    private var statusCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16).fill(JunkTheme.coral.opacity(0.14))
                        Image(systemName: "phone.down.fill").font(.title2).foregroundStyle(JunkTheme.coral)
                    }
                    .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 5) {
                        Eyebrow(text: "Junk Call Protection")
                        Text("Block junk calls before they ring").font(.title3.bold())
                    }
                }
                ProtectionStatusSummary()
                if protection.status != .enabled {
                    CallProtectionSetupDirections()
                }
                ProtectionCoverageSummary()
                Text("Blocking includes your personal blocks, reported numbers, and any confirmed community numbers you enable. Spam labels combine community, FCC, and FTC reports. Always Allow removes numbers from both totals.")
                    .font(.footnote)
                    .foregroundStyle(JunkTheme.secondaryText)
                VStack(spacing: 10) {
                    Button {
                        Task { await protection.openSettings() }
                    } label: {
                        Label("Open Call Blocking & Identification", systemImage: "gearshape.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(JunkTheme.mint)
                    .foregroundStyle(JunkTheme.ink)
                    .accessibilityIdentifier("protection.settings")

                    Button {
                        Task { await model.refreshCallProtection(force: true) }
                    } label: {
                        Label(protection.isRefreshing ? "Updating…" : "Update protection", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(JunkTheme.mint)
                    .disabled(protection.isRefreshing)
                    .accessibilityIdentifier("protection.refresh")
                }
            }
        }
    }

    private var screeningCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(
                    get: { model.settings.identifySuspectedSpam },
                    set: { model.setSuspectedLabels($0) }
                )) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Label suspected spam").font(.headline)
                        Text("Show a label for numbers with recent FCC, FTC, or corroborated community reports.")
                            .font(.caption)
                            .foregroundStyle(JunkTheme.secondaryText)
                    }
                }
                .tint(JunkTheme.mint)
                .accessibilityIdentifier("protection.suspectedLabels")
            }
        }
    }

    private var unknownCallerCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("Screen unknown callers with iPhone").font(.headline)
                Text("On iOS 26, go to Settings › Apps › Phone › Screen Unknown Callers and choose Ask Reason for Calling. iPhone asks unknown callers why they’re calling before your phone rings.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                    .accessibilityIdentifier("protection.unknownCallerDirections")
                Link("Apple’s call screening guide", destination: URL(string: "https://support.apple.com/guide/iphone/screen-and-block-calls-iphe4b3f7823/ios")!)
                    .font(.subheadline)
            }
        }
    }

    private var allowlistCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Always allow").font(.headline)
                Text("Exclude trusted numbers from Block The Junk’s lists on this iPhone.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                HStack {
                    TextField("Trusted phone number", text: $allowNumber)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .focused($allowNumberFocused)
                        .accessibilityIdentifier("protection.allowNumber")
                    Button("Add") {
                        guard let number = BlocklistBuilder.phoneNumber(from: allowNumber) else { return }
                        model.setAllowedNumber(number, allowed: true)
                        allowNumber = ""
                        allowNumberFocused = false
                    }
                    .buttonStyle(.bordered)
                    .disabled(BlocklistBuilder.phoneNumber(from: allowNumber) == nil)
                    .accessibilityIdentifier("protection.addAllowed")
                }
                ForEach(model.settings.allowedCallNumbers.sorted(), id: \.self) { number in
                    HStack {
                        Text(verbatim: "+\(number)").monospacedDigit()
                        Spacer()
                        Button("Remove", systemImage: "xmark.circle", role: .destructive) {
                            model.setAllowedNumber(number, allowed: false)
                        }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel(Text(verbatim: "Remove +\(number) from always allow"))
                        .accessibilityIdentifier("protection.removeAllowed.\(number)")
                    }
                }
            }
        }
    }

    private var communityCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(
                    get: { model.settings.blockCommunityNumbers },
                    set: { model.setBlockCommunityNumbers($0) }
                )) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Block confirmed community spam").font(.headline)
                        Text("Adds numbers that were reviewed and corroborated by at least three app installations.")
                            .font(.caption)
                            .foregroundStyle(JunkTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(JunkTheme.mint)
                .accessibilityIdentifier("protection.communityToggle")
                if model.settings.blockCommunityNumbers {
                    HStack(spacing: 10) {
                        metric(value: protection.community.numbers.count.formatted(), label: "community", icon: "person.3.fill")
                        metric(value: updated(protection.community.fetchedAt), label: "", icon: "icloud.and.arrow.down")
                    }
                }
            }
        }
    }

    private func updated(_ date: Date) -> String {
        guard date != .distantPast else { return "never" }
        return date.formatted(.relative(presentation: .named))
    }

    private func metric(value: String, label: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).foregroundStyle(JunkTheme.mint)
            Text(value).font(.subheadline.bold().monospacedDigit()).lineLimit(1)
            if !label.isEmpty {
                Text(label).font(.caption).foregroundStyle(JunkTheme.secondaryText).lineLimit(1)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(Capsule().fill(JunkTheme.raised))
    }
}
