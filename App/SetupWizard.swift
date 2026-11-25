import SwiftUI

struct SetupWizard: View {
    private enum Step: Int, CaseIterable {
        case welcome, identity, address, account, protection, review

        var title: String {
            switch self {
            case .welcome: "Welcome"
            case .identity: "About you"
            case .address: "Your address"
            case .account: "Protect your reports"
            case .protection: "Block junk calls"
            case .review: "Ready to report"
            }
        }

        var eyebrow: String {
            switch self {
            case .welcome: "A two-minute setup"
            case .identity: "Step 1 of 4"
            case .address: "Step 2 of 4"
            case .account: "Step 3 of 4"
            case .protection: "Step 4 of 4"
            case .review: "Setup review"
            }
        }
    }

    private enum Field: Int, CaseIterable {
        case first, last, email, phone, street, city, state, zip, password
    }

    private enum AccountMode: String, CaseIterable {
        case create = "Create account"
        case signIn = "Sign in"
    }

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.welcome
    @State private var profile = Profile()
    @State private var password = ""
    @State private var accountMode = AccountMode.create
    @StateObject private var callProtection = CallProtection()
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
        case .account: accountStep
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
                Text("Add your information once. Report the Junk will use it to prepare a complete FCC complaint whenever you need one.")
                    .font(.body)
                    .foregroundStyle(JunkTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            JunkCard {
                VStack(alignment: .leading, spacing: 17) {
                    FeatureRow(number: "01", title: "Tell us who you are", detail: "Your name and contact details identify the complainant.", icon: "person.text.rectangle")
                    Divider().overlay(JunkTheme.line)
                    FeatureRow(number: "02", title: "Add your filing address", detail: "The FCC requires a complete mailing address.", icon: "house.fill", color: JunkTheme.sky)
                    Divider().overlay(JunkTheme.line)
                    FeatureRow(number: "03", title: "Choose private or synced", detail: "Keep reports on-device, or sign in to start filings from the app.", icon: "lock.shield.fill", color: JunkTheme.coral)
                    Divider().overlay(JunkTheme.line)
                    FeatureRow(number: "04", title: "Turn on call protection", detail: "Let iOS block exact matches from your reported-number database.", icon: "phone.down.fill", color: JunkTheme.mint)
                }
            }
        }
        .accessibilityIdentifier("wizard.welcome")
    }

    private var identityStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(
                title: "Who should appear on the complaint?",
                detail: "Use the same contact details you would give the FCC. We never submit them without your action."
            )
            JunkCard {
                VStack(spacing: 14) {
                    wizardField("First name", text: $profile.first, field: .first, contentType: .givenName)
                    wizardField("Last name", text: $profile.last, field: .last, contentType: .familyName)
                    wizardField("Email", text: $profile.email, field: .email, contentType: .emailAddress, keyboard: .emailAddress)
                    wizardField("Phone receiving the junk", text: $profile.phone, field: .phone, contentType: .telephoneNumber, keyboard: .phonePad)
                }
            }
            privacyNote("Your email and phone become part of the complaint packet. They stay on this device unless you create or sign in to an account.")
        }
    }

    private var addressStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(
                title: "Where should the FCC identify you?",
                detail: "A complete mailing address is required before a complaint can be filed."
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
            privacyNote("This completes the eight details needed to generate an FCC-ready complaint packet.")
        }
    }

    private var accountStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(
                title: profile.token.isEmpty ? "How do you want to use your reports?" : "Your account is connected.",
                detail: profile.token.isEmpty
                    ? "On-device reports can be copied into the FCC form. A signed-in account can also sync reports and start filing from this phone."
                    : "Your reports can sync securely and filing can be started from the app."
            )
            if profile.token.isEmpty {
                JunkCard {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("Account action", selection: $accountMode) {
                            ForEach(AccountMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        Label(profile.email, systemImage: "envelope.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(JunkTheme.secondaryText)

                        SecureField(accountMode == .create ? "Create a password (8+ characters)" : "Password", text: $password)
                            .textContentType(accountMode == .create ? .newPassword : .password)
                            .focused($focusedField, equals: .password)
                            .submitLabel(.done)
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 15).fill(JunkTheme.raised))
                            .id(Field.password)
                            .accessibilityIdentifier("wizard.password")

                        Button {
                            connectAccount()
                        } label: {
                            PrimaryButtonLabel(
                                title: model.busy ? "Connecting…" : accountMode.rawValue,
                                icon: accountMode == .create ? "person.badge.plus" : "person.crop.circle.badge.checkmark"
                            )
                        }
                        .disabled(model.busy || (accountMode == .create ? password.count < 8 : password.isEmpty))
                        .opacity(model.busy || (accountMode == .create ? password.count < 8 : password.isEmpty) ? 0.45 : 1)
                        .accessibilityIdentifier("wizard.connectAccount")

                        if !model.notice.isEmpty {
                            Label(model.notice, systemImage: "info.circle")
                                .font(.footnote)
                                .foregroundStyle(JunkTheme.secondaryText)
                        }
                    }
                }
                privacyNote("You can continue without an account. Your setup will still be ready to create and copy complaint packets.")
            } else {
                JunkCard {
                    VStack(spacing: 18) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 58))
                            .foregroundStyle(JunkTheme.mint)
                        Text("Signed in and ready")
                            .font(.title2.bold())
                        Text("New reports can sync, and you can start FCC filing from an evidence detail screen.")
                            .font(.subheadline)
                            .foregroundStyle(JunkTheme.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(
                title: profile.token.isEmpty ? "Your complaint profile is ready." : "You’re ready to capture and file.",
                detail: profile.token.isEmpty
                    ? "Reports will stay on this iPhone. Open any report to copy its completed complaint packet into the FCC form."
                    : "Your profile and account are complete. The next junk call or message can become a filing-ready record."
            )
            JunkCard {
                VStack(alignment: .leading, spacing: 16) {
                    readinessRow("Contact details", detail: "\(profile.name) • \(profile.email)", ready: identityComplete)
                    Divider().overlay(JunkTheme.line)
                    readinessRow("Filing address", detail: "\(profile.city), \(profile.state) \(profile.zip)", ready: addressComplete)
                    Divider().overlay(JunkTheme.line)
                    readinessRow(
                        profile.token.isEmpty ? "On-device filing" : "Sync and in-app filing",
                        detail: profile.token.isEmpty ? "Copy packets into the FCC form" : "Account connected",
                        ready: true,
                        color: profile.token.isEmpty ? JunkTheme.sky : JunkTheme.mint
                    )
                    Divider().overlay(JunkTheme.line)
                    readinessRow(
                        "Junk Call Protection",
                        detail: callProtection.status == .enabled ? "Enabled in iPhone Settings" : "Database ready • enable in iPhone Settings",
                        ready: callProtection.status == .enabled,
                        color: JunkTheme.coral
                    )
                }
            }
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "hand.tap.fill").foregroundStyle(JunkTheme.mint)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing is filed automatically").font(.headline)
                    Text("You always review the evidence and choose whether to copy or submit a complaint.")
                        .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                }
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 22).fill(JunkTheme.mint.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(JunkTheme.mint.opacity(0.2)))
        }
        .accessibilityIdentifier("wizard.review")
    }

    private var protectionStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(
                title: "Stop reported junk before it rings.",
                detail: "Report the Junk prepares a private database from call reports on this iPhone and your synced account. Apple’s CallKit blocks exact caller-ID matches."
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
                            Text("\(callProtection.snapshot.numbers.count) reported number\(callProtection.snapshot.numbers.count == 1 ? "" : "s") ready")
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
            } else if step == .account && profile.token.isEmpty {
                Text("Continue without an account")
                    .font(.caption)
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
        case .identity, .address: "Save and continue"
        case .account: profile.token.isEmpty ? "Continue without account" : "Continue"
        case .protection: callProtection.isRefreshing ? "Preparing…" : "Prepare protection"
        case .review: "Finish setup"
        }
    }

    private var primaryIcon: String {
        switch step {
        case .welcome: "arrow.right"
        case .identity, .address: "checkmark"
        case .account: profile.token.isEmpty ? "iphone" : "arrow.right"
        case .protection: "shield.checkered"
        case .review: "checkmark.shield.fill"
        }
    }

    private var canContinue: Bool {
        switch step {
        case .welcome, .account, .review: true
        case .protection: !callProtection.isRefreshing
        case .identity: identityComplete
        case .address: addressComplete
        }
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

    private func readinessRow(_ title: String, detail: String, ready: Bool, color: Color = JunkTheme.mint) -> some View {
        HStack(spacing: 13) {
            Image(systemName: ready ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(ready ? color : JunkTheme.secondaryText)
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
                await callProtection.refresh(localReports: model.vault.reports, profile: profile)
                withAnimation(.easeInOut(duration: 0.25)) { step = .review }
            }
            return
        }
        if step == .review {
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

    private func connectAccount() {
        focusedField = nil
        model.notice = ""
        model.saveProfile(profile)
        Task {
            if accountMode == .create {
                await model.createAccount(password: password)
            } else {
                await model.signIn(password: password)
            }
            profile = model.vault.profile
        }
    }

    private func fieldsForStep() -> [Field] {
        switch step {
        case .identity: [.first, .last, .email, .phone]
        case .address: [.street, .city, .state, .zip]
        case .account: [.password]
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
