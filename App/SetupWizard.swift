import SwiftUI

struct SetupWizard: View {
    private enum Step: Int, CaseIterable {
        case welcome, identity, address, destinations, protection, review

        var title: String {
            switch self {
            case .welcome: "Welcome"
            case .identity: "About you"
            case .address: "Your address"
            case .destinations: "Where reports go"
            case .protection: "Block junk calls"
            case .review: "Ready to report"
            }
        }

        var eyebrow: String {
            switch self {
            case .welcome: "A two-minute setup"
            case .identity: "Step 1 of 4"
            case .address: "Step 2 of 4"
            case .destinations: "Step 3 of 4"
            case .protection: "Step 4 of 4"
            case .review: "Setup review"
            }
        }
    }

    private enum Field: Int, CaseIterable {
        case first, last, email, phone, street, city, state, zip
    }

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.welcome
    @State private var profile = Profile()
    @EnvironmentObject private var callProtection: CallProtection
    @FocusState private var focusedField: Field?

    let onComplete: () -> Void
    let onSkip: () -> Void

    var body: some View {
        ZStack {
            JunkBackground()
            VStack(spacing: 0) {
                wizardHeader
                ScrollViewReader { proxy in
                    ScrollView {
                        stepContent
                            .padding(.horizontal, 20)
                            .padding(.top, 18)
                            .padding(.bottom, 28)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: focusedField) { _, field in
                        guard let field else { return }
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(field, anchor: .center)
                        }
                    }
                }
                wizardFooter
            }
        }
        .preferredColorScheme(.dark)
        .toolbar { keyboardToolbar }
        .onAppear { profile = model.vault.profile }
        .interactiveDismissDisabled()
    }

    private var wizardHeader: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    moveBack()
                } label: {
                    Image(systemName: step == .welcome ? "xmark" : "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(JunkTheme.raised))
                }
                .foregroundStyle(JunkTheme.text)
                .accessibilityLabel(step == .welcome ? "Set up later" : "Previous step")

                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "shield.lefthalf.filled")
                    Text("REPORT THE JUNK")
                }
                .font(.caption.weight(.bold))
                .tracking(1.1)
                .foregroundStyle(JunkTheme.mint)
                Spacer()
                Color.clear.frame(width: 42, height: 42)
            }

            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? JunkTheme.mint : JunkTheme.line)
                        .frame(height: 5)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(JunkTheme.ink.opacity(0.96))
        .overlay(alignment: .bottom) { Divider().overlay(JunkTheme.line) }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .welcome: welcomeStep
        case .identity: identityStep
        case .address: addressStep
        case .destinations: destinationsStep
        case .protection: protectionStep
        case .review: reviewStep
        }
    }

    private var welcomeStep: some View {
        VStack(spacing: 24) {
            JunkHeroArtwork()
                .padding(.top, 12)
            VStack(spacing: 10) {
                Eyebrow(text: step.eyebrow)
                Text("Let’s make every report count.")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                Text("Every report joins a shared junk database and goes to the places that can act on it. Your personal details stay on this iPhone.")
                    .font(.body)
                    .foregroundStyle(JunkTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            JunkCard {
                VStack(alignment: .leading, spacing: 17) {
                    FeatureRow(number: "01", title: "Complaint details (optional)", detail: "Your name and address fill the complaints you send yourself. They never leave this iPhone.", icon: "person.text.rectangle")
                    Divider().overlay(JunkTheme.line)
                    FeatureRow(number: "02", title: "Choose where reports go", detail: "The community database, the FCC, the FTC, your carrier, and more. All on to start.", icon: "paperplane.fill", color: JunkTheme.sky)
                    Divider().overlay(JunkTheme.line)
                    FeatureRow(number: "03", title: "Turn on call protection", detail: "Let iOS block numbers you and the community reported.", icon: "phone.down.fill", color: JunkTheme.coral)
                }
            }
        }
        .accessibilityIdentifier("wizard.welcome")
    }

    private var identityStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(
                title: "Who should appear on the complaint?",
                detail: "Optional. These fill the complaint text you send to the FCC or FTC yourself. They stay on this iPhone and are never sent to Report the Junk."
            )
            JunkCard {
                VStack(spacing: 14) {
                    wizardField("First name", text: $profile.first, field: .first, contentType: .givenName)
                    wizardField("Last name", text: $profile.last, field: .last, contentType: .familyName)
                    wizardField("Email", text: $profile.email, field: .email, contentType: .emailAddress, keyboard: .emailAddress)
                    wizardField("Phone receiving the junk", text: $profile.phone, field: .phone, contentType: .telephoneNumber, keyboard: .phonePad)
                }
            }
            privacyNote("You can skip this and add it later under You.")
        }
    }

    private var addressStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(
                title: "Where should the FCC identify you?",
                detail: "Optional. The FCC form asks for a mailing address. It stays on this iPhone."
            )
            JunkCard {
                VStack(spacing: 14) {
                    wizardField("Street address", text: $profile.street, field: .street, contentType: .streetAddressLine1)
                    wizardField("City", text: $profile.city, field: .city, contentType: .addressCity)
                    HStack(spacing: 10) {
                        wizardField("State", text: $profile.state, field: .state, contentType: .addressState)
                        wizardField("ZIP", text: $profile.zip, field: .zip, contentType: .postalCode, keyboard: .numbersAndPunctuation)
                    }
                }
            }
            privacyNote("This completes the details for an FCC-ready complaint packet. You can skip it for now.")
        }
    }

    private var destinationsStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(
                title: "Where should your reports go?",
                detail: "Everything starts on. Turn off anything you don’t want. You can change this anytime under You."
            )
            DestinationToggleList()
            PrivacySummary()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("wizard.destinations")
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(
                title: "You’re ready to report junk.",
                detail: "Save a call, text, or email and it goes where you chose. Open any report to send it to more places."
            )
            JunkCard {
                VStack(alignment: .leading, spacing: 16) {
                    readinessRow(
                        "Complaint details",
                        detail: identityComplete && addressComplete ? "\(profile.name) • \(profile.city), \(profile.state)" : "Optional • add later under You",
                        ready: identityComplete && addressComplete,
                        color: JunkTheme.mint,
                        pendingColor: JunkTheme.amber
                    )
                    Divider().overlay(JunkTheme.line)
                    readinessRow(
                        "Where reports go",
                        detail: enabledDestinations.isEmpty ? "Nothing selected" : enabledDestinations.map(\.shortTitle).joined(separator: ", "),
                        ready: !enabledDestinations.isEmpty,
                        color: JunkTheme.sky
                    )
                    Divider().overlay(JunkTheme.line)
                    readinessRow(
                        "Junk Call Protection",
                        detail: callProtection.status == .enabled ? "Enabled in iPhone Settings" : "List ready • enable in iPhone Settings",
                        ready: callProtection.status == .enabled,
                        color: JunkTheme.coral
                    )
                }
            }
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "hand.raised.fill").foregroundStyle(JunkTheme.mint)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Only the junk is shared").font(.headline)
                    Text("The sender, message, and time go to the community database. Complaints to the FCC, FTC, and others open for you to review and send.")
                        .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                }
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 22).fill(JunkTheme.mint.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(JunkTheme.mint.opacity(0.2)))
        }
        .accessibilityIdentifier("wizard.review")
    }

    private var enabledDestinations: [Destination] {
        Destination.visible(canSendText: DeviceCapabilities.canSendText).filter(model.settings.isEnabled)
    }

    private var protectionStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(
                title: "Stop reported junk before it rings.",
                detail: "Report the Junk gives iOS a list of numbers you reported and, if you allow it, numbers the community reported. iOS blocks exact caller-ID matches."
            )
            JunkCard {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 16) {
                        ZStack {
                            Circle().fill(JunkTheme.coral.opacity(0.16))
                            Image(systemName: "phone.down.fill")
                                .font(.system(size: 32, weight: .semibold))
                                .foregroundStyle(JunkTheme.coral)
                        }
                        .frame(width: 72, height: 72)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(callProtection.statusTitle).font(.title3.bold())
                            Text("\(callProtection.snapshot.numbers.count.formatted()) reported number\(callProtection.snapshot.numbers.count == 1 ? "" : "s") ready")
                                .font(.subheadline)
                                .foregroundStyle(JunkTheme.secondaryText)
                        }
                    }
                    Divider().overlay(JunkTheme.line)
                    Label("iOS compares the incoming caller ID locally. Report the Junk does not receive, record, or listen to the call.", systemImage: "lock.shield.fill")
                        .font(.subheadline)
                        .foregroundStyle(JunkTheme.secondaryText)
                    Button {
                        Task { await callProtection.openSettings() }
                    } label: {
                        Label("Open iPhone Settings", systemImage: "gearshape.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(JunkTheme.mint)
                }
            }
            privacyNote("Apple requires you to enable Junk Call Protection once in Settings. You can turn it off at any time.")
        }
        .task { await callProtection.checkStatus() }
        .accessibilityIdentifier("wizard.protection")
    }

    private var wizardFooter: some View {
        VStack(spacing: 8) {
            Button(action: primaryAction) {
                PrimaryButtonLabel(title: primaryTitle, icon: primaryIcon)
            }
            .disabled(!canContinue)
            .opacity(canContinue ? 1 : 0.45)
            .accessibilityIdentifier("wizard.continue")

            if step == .welcome {
                Button("Set up later") {
                    model.saveProfile(profile)
                    onSkip()
                    dismiss()
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(JunkTheme.secondaryText)
            } else {
                Text(step == .review ? "You can change this anytime under You." : "Your progress is saved on this iPhone.")
                    .font(.caption)
                    .foregroundStyle(JunkTheme.secondaryText)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider().overlay(JunkTheme.line) }
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: "Start setup"
        case .identity: identityStarted ? "Save and continue" : "Skip for now"
        case .address: addressStarted ? "Save and continue" : "Skip for now"
        case .destinations: "Continue"
        case .protection: callProtection.isRefreshing ? "Preparing…" : "Prepare protection"
        case .review: "Finish setup"
        }
    }

    private var primaryIcon: String {
        switch step {
        case .welcome: "arrow.right"
        case .identity, .address: "checkmark"
        case .destinations: "arrow.right"
        case .protection: "shield.checkered"
        case .review: "checkmark.shield.fill"
        }
    }

    private var canContinue: Bool {
        switch step {
        case .welcome, .destinations, .review, .identity, .address: true
        case .protection: !callProtection.isRefreshing
        }
    }

    private var identityStarted: Bool {
        [profile.first, profile.last, profile.email, profile.phone].contains { !$0.trimmed.isEmpty }
    }

    private var addressStarted: Bool {
        [profile.street, profile.city, profile.state, profile.zip].contains { !$0.trimmed.isEmpty }
    }

    private var identityComplete: Bool {
        [profile.first, profile.last, profile.email, profile.phone].allSatisfy { !$0.trimmed.isEmpty }
    }

    private var addressComplete: Bool {
        [profile.street, profile.city, profile.state, profile.zip].allSatisfy { !$0.trimmed.isEmpty }
    }

    private func stepHeading(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Eyebrow(text: step.eyebrow)
            Text(title)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.body)
                .foregroundStyle(JunkTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func wizardField(
        _ title: String,
        text: Binding<String>,
        field: Field,
        contentType: UITextContentType?,
        keyboard: UIKeyboardType = .default
    ) -> some View {
        TextField(title, text: text)
            .textContentType(contentType)
            .keyboardType(keyboard)
            .textInputAutocapitalization(keyboard == .emailAddress ? .never : .words)
            .focused($focusedField, equals: field)
            .submitLabel(.next)
            .onSubmit { focusNext() }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 15).fill(JunkTheme.raised))
            .id(field)
            .accessibilityIdentifier("wizard.\(field)")
    }

    private func privacyNote(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.fill").foregroundStyle(JunkTheme.mint)
            Text(text).font(.footnote).foregroundStyle(JunkTheme.secondaryText)
        }
        .padding(.horizontal, 4)
    }

    private func readinessRow(_ title: String, detail: String, ready: Bool, color: Color = JunkTheme.mint, pendingColor: Color = JunkTheme.secondaryText) -> some View {
        HStack(spacing: 13) {
            Image(systemName: ready ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(ready ? color : pendingColor)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(JunkTheme.secondaryText).lineLimit(2)
            }
        }
    }

    @ToolbarContentBuilder
    private var keyboardToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            Button(action: focusPrevious) { Image(systemName: "chevron.up") }
                .disabled(previousField() == nil)
                .accessibilityLabel("Previous field")
            Button(action: focusNext) { Image(systemName: "chevron.down") }
                .disabled(nextField() == nil)
                .accessibilityLabel("Next field")
            Spacer()
            Button("Done") { focusedField = nil }.fontWeight(.semibold)
        }
    }

    private func primaryAction() {
        focusedField = nil
        model.saveProfile(profile)
        if step == .protection {
            Task {
                await model.refreshCallProtection(force: true)
                withAnimation(.easeInOut(duration: 0.25)) { step = .review }
            }
            return
        }
        if step == .review {
            Task { await Telemetry.shared.record("setup_completed", ["count": String(enabledDestinations.count)]) }
            onComplete()
            dismiss()
        } else if let next = Step(rawValue: step.rawValue + 1) {
            withAnimation(.easeInOut(duration: 0.25)) { step = next }
        }
    }

    private func moveBack() {
        focusedField = nil
        model.saveProfile(profile)
        if step == .welcome {
            onSkip()
            dismiss()
        } else if let previous = Step(rawValue: step.rawValue - 1) {
            withAnimation(.easeInOut(duration: 0.25)) { step = previous }
        }
    }

    private func fieldsForStep() -> [Field] {
        switch step {
        case .identity: [.first, .last, .email, .phone]
        case .address: [.street, .city, .state, .zip]
        default: []
        }
    }

    private func previousField() -> Field? {
        guard let focusedField,
              let index = fieldsForStep().firstIndex(of: focusedField), index > 0 else { return nil }
        return fieldsForStep()[index - 1]
    }

    private func nextField() -> Field? {
        guard let focusedField,
              let index = fieldsForStep().firstIndex(of: focusedField), index + 1 < fieldsForStep().count else { return nil }
        return fieldsForStep()[index + 1]
    }

    private func focusPrevious() {
        if let previous = previousField() { focusedField = previous }
    }

    private func focusNext() {
        if let next = nextField() { focusedField = next } else { focusedField = nil }
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
