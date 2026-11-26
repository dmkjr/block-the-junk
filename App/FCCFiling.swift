import SwiftUI
import WebKit

struct FCCDraft {
    static let url = URL(string: "https://consumercomplaints.fcc.gov/hc/en-us/requests/new?ticket_form_id=39744")!

    let profile: Profile
    let report: JunkReport
    let description: String

    var fields: [String: String] {
        let medium = report.kind == "text" ? "text" : "call"
        let phone = Self.formattedPhone(profile.phone)
        return [
            "request[anonymous_requester_email]": profile.email,
            "request[subject]": String("Unwanted \(medium) from \(report.headline)".prefix(90)),
            "request[description]": description,
            "request[custom_fields][22539594]": profile.first,
            "request[custom_fields][22704720]": profile.last,
            "request[custom_fields][22554824]": profile.street,
            "request[custom_fields][22554844]": profile.city,
            "request[custom_fields][22540124]": profile.zip,
            "request[custom_fields][22625614]": phone,
            "request[custom_fields][22615094]": phone,
            "request[custom_fields][22664804]": Self.formattedPhone(report.address),
        ].mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    var choices: [String: String] {
        let state = profile.state.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            "22619354": "Unwanted Calls/Texts (including do not call and spoofing)",
            "360000167206": "All Other Unwanted Calls/Texts",
            "22540114": Self.states[state.uppercased()] ?? state,
            "22636844": "No",
        ]
    }

    static let states = [
        "AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California",
        "CO": "Colorado", "CT": "Connecticut", "DE": "Delaware", "DC": "District of Columbia",
        "FL": "Florida", "GA": "Georgia", "HI": "Hawaii", "ID": "Idaho", "IL": "Illinois",
        "IN": "Indiana", "IA": "Iowa", "KS": "Kansas", "KY": "Kentucky", "LA": "Louisiana",
        "ME": "Maine", "MD": "Maryland", "MA": "Massachusetts", "MI": "Michigan", "MN": "Minnesota",
        "MS": "Mississippi", "MO": "Missouri", "MT": "Montana", "NE": "Nebraska", "NV": "Nevada",
        "NH": "New Hampshire", "NJ": "New Jersey", "NM": "New Mexico", "NY": "New York",
        "NC": "North Carolina", "ND": "North Dakota", "OH": "Ohio", "OK": "Oklahoma", "OR": "Oregon",
        "PA": "Pennsylvania", "RI": "Rhode Island", "SC": "South Carolina", "SD": "South Dakota",
        "TN": "Tennessee", "TX": "Texas", "UT": "Utah", "VT": "Vermont", "VA": "Virginia",
        "WA": "Washington", "WV": "West Virginia", "WI": "Wisconsin", "WY": "Wyoming",
        "AS": "American Samoa", "GU": "Guam", "MP": "Northern Mariana Islands",
        "PR": "Puerto Rico", "VI": "Virgin Islands",
    ]

    private static func formattedPhone(_ value: String) -> String {
        var digits = value.filter { $0.isASCII && $0.isNumber }
        if digits.count == 11, digits.first == "1" { digits.removeFirst() }
        guard digits.count == 10 else { return "" }
        return "\(digits.prefix(3))-\(digits.dropFirst(3).prefix(3))-\(digits.suffix(4))"
    }

    static func trusts(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme == "https" && url.host == Self.url.host && (url.port == nil || url.port == 443)
    }
}

enum AgencyFilingKind: String, Identifiable {
    case fcc, ftcUnwantedCall, ftcFraud

    var id: String { rawValue }
    var destination: Destination { self == .fcc ? .fcc : .ftc }
    var title: String { self == .fcc ? "FCC complaint" : "FTC report" }
    var url: URL {
        switch self {
        case .fcc: FCCDraft.url
        case .ftcUnwantedCall: URL(string: "https://www.donotcall.gov/report.html")!
        case .ftcFraud: URL(string: "https://reportfraud.ftc.gov/assistant")!
        }
    }
    var origins: [String] {
        switch self {
        case .fcc: ["https://consumercomplaints.fcc.gov"]
        case .ftcUnwantedCall: ["https://www.donotcall.gov", "https://donotcall.gov"]
        case .ftcFraud: ["https://reportfraud.ftc.gov"]
        }
    }

    func trusts(_ url: URL?) -> Bool {
        guard let url, let host = url.host, url.scheme == "https",
              url.port == nil || url.port == 443 else { return false }
        return origins.contains("https://" + host)
    }

    var receiptScript: String {
        switch self {
        case .fcc:
            return #"""
            return [...document.querySelectorAll('[data-test-id="notification"], [role="alert"], [role="status"], .notification-notice, .notification-success, main h1, main h2')]
              .some(e => visible(e) && [e, ...e.querySelectorAll('strong, h1, h2, p')].some(text =>
                /^(?:your )?(?:request|complaint) (?:was|has been) successfully submitted[.!]?$/i.test(text.textContent.trim())));
            """#
        case .ftcUnwantedCall:
            return "return visible(document.querySelector('#StepTwoAcceptedPanel'));"
        case .ftcFraud:
            return #"""
            return location.pathname === '/form/confirmation' &&
              [...document.querySelectorAll('h1,h2,h3,p,strong')].some(e => visible(e) &&
                /^(?:your report has been successfully submitted|thank you for submitting your report)[.!]?$/i.test(e.textContent.trim()));
            """#
        }
    }

    var submitSelector: String {
        switch self {
        case .fcc: "#new_request [type=submit], #new-request-form [type=submit]"
        case .ftcUnwantedCall: "#StepTwoSubmitButton"
        case .ftcFraud: "app-root button"
        }
    }

    func prefillArguments(_ draft: FCCDraft) -> [String: Any] {
        if self == .fcc { return ["fields": draft.fields, "choices": draft.choices] }
        let p = draft.profile
        let report = draft.report
        let state = p.state.trimmingCharacters(in: .whitespacesAndNewlines)
        let stateCode = FCCDraft.states.first(where: { $0.value.caseInsensitiveCompare(state) == .orderedSame })?.key ?? state.uppercased()
        let phone = draft.fields["request[custom_fields][22625614]"] ?? ""
        let caller = draft.fields["request[custom_fields][22664804]"] ?? ""
        // The log timestamp is when a user saved the evidence, which may differ from the call time.
        let note = [
            "Caller ID: \(report.headline)",
            report.body, report.note,
        ].filter { !$0.isEmpty }.joined(separator: "\n")
        let fields: [String: String]
        if self == .ftcUnwantedCall {
            fields = [
                "#PhoneTextBox": phone, "#CallerPhoneNumberTextBox": caller,
                "#FirstNameTextBox": p.first, "#LastNameTextBox": p.last, "#StreetAddressTextBox": p.street,
                "#CityTextBox": p.city, "#StateDropDownList": stateCode, "#ZipCodeTextBox": p.zip,
                "#CommentTextBox": String(note.prefix(1000)),
            ]
        } else {
            let contactMethod = ["call": "Phone Call", "text": "Text", "email": "Email"][report.kind.lowercased()] ?? ""
            fields = [
                "#rdcontact": contactMethod, "#rcphone": caller, "#rayfirstName": p.first, "#raylastName": p.last, "#reportAboutYouAddress": p.street,
                "#raycity": p.city, "#rayotherState": state, "#USZipCode": p.zip,
                "#rayphone": phone, "#rayemail": p.email, "textarea[formcontrolname=comments]": String(note.prefix(1000)),
            ]
        }
        return ["fields": fields.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                "origins": origins, "isUnwantedCall": self == .ftcUnwantedCall]
    }
}

struct FCCFilingView: View {
    @Environment(\.dismiss) private var dismiss
    var kind: AgencyFilingKind = .fcc
    let draft: FCCDraft
    let fallbackPacket: String
    let attempted: () -> Void
    let reportedFiled: () -> Void
    let submitted: () -> Void
    @State private var state = FCCFormState.loading
    @State private var formInstance = UUID()
    @State private var copied = false
    @State private var confirmAlreadyFiled = false
    @State private var requiredFieldRequest = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(state.message(for: kind))
                        .accessibilityIdentifier("fcc.filingStatus")
                    if kind == .fcc && (state == .review || state == .manual) {
                        Button("Next required field") { requiredFieldRequest += 1 }
                            .accessibilityIdentifier("fcc.nextRequiredField")
                    }
                    if state != .submitted {
                        Button("Already filed?") { confirmAlreadyFiled = true }
                            .accessibilityIdentifier("agency.alreadyFiled")
                    }
                }
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.thinMaterial)
                if AppEnvironment.isOffline {
                    Spacer()
                } else {
                    FCCWebForm(kind: kind, draft: draft, requiredFieldRequest: requiredFieldRequest, attempted: {
                        attempted()
                        state = .awaitingReceipt
                    }) { value in
                        state = value
                        if value == .submitted { submitted() }
                    }
                    .id(formInstance)
                }
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                if state == .unavailable {
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Retry form") {
                            guard !AppEnvironment.isOffline else { return }
                            state = .loading
                            formInstance = UUID()
                        }
                    }
                }
                if state == .manual || state == .unavailable {
                    ToolbarItem(placement: .primaryAction) {
                        Button(copied ? "Copied" : "Copy complaint") {
                            UIPasteboard.general.string = fallbackPacket
                            copied = true
                        }
                    }
                }
            }
            .alert("Record a filing you already confirmed?", isPresented: $confirmAlreadyFiled) {
                Button("I received confirmation") {
                    reportedFiled()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This records your confirmation in the log. It does not send another report.")
            }
        }
        .onAppear {
            if AppEnvironment.isOffline { state = .unavailable }
        }
    }
}

private enum FCCFormState: Equatable {
    case loading, review, manual, unavailable, awaitingReceipt, unconfirmed, submitted

    func message(for kind: AgencyFilingKind) -> String {
        let agency = kind.destination.shortTitle
        return switch self {
        case .loading: "Preparing the official \(agency) form…"
        case .review:
            switch kind {
            case .fcc: "Review your details and confirm you’re filing for yourself. Complete any required answers, then check the FCC declaration and tap Submit."
            case .ftcUnwantedCall: "Review the prefilled number. Enter when the call happened and answer the remaining questions before submitting."
            case .ftcFraud: "Review the prefilled details and answer any remaining questions before submitting."
            }
        case .manual: "Some fields may need your input. You can copy your complaint and paste it into the form below."
        case .unavailable: "The \(agency) form couldn’t load. Retry here when you’re connected."
        case .awaitingReceipt: "Waiting for \(agency) confirmation. Review any errors the form shows."
        case .unconfirmed: "No confirmation came back. Check your confirmation before trying again."
        case .submitted: "\(agency) confirmed that your report was submitted."
        }
    }
}

private struct FCCWebForm: UIViewRepresentable {
    let kind: AgencyFilingKind
    let draft: FCCDraft
    let requiredFieldRequest: Int
    let attempted: () -> Void
    let update: (FCCFormState) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(kind: kind, draft: draft, attempted: attempted, update: update) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, contentWorld: .defaultClient, name: "fccReceipt")
        config.userContentController.addUserScript(WKUserScript(
            source: context.coordinator.receiptObserver,
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient
        ))
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: kind.url, timeoutInterval: 25))
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.revealRequiredField(in: uiView, request: requiredFieldRequest)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.navigationDelegate = nil
        uiView.stopLoading()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "fccReceipt", contentWorld: .defaultClient)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let kind: AgencyFilingKind
        let draft: FCCDraft
        let attempted: () -> Void
        let update: (FCCFormState) -> Void
        private var attemptedPrefill = false
        private var submitAttempted = false
        private var confirmed = false
        private var lastRequiredFieldRequest = 0

        init(kind: AgencyFilingKind, draft: FCCDraft, attempted: @escaping () -> Void, update: @escaping (FCCFormState) -> Void) {
            self.kind = kind
            self.draft = draft
            self.attempted = attempted
            self.update = update
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.targetFrame?.isMainFrame == true && !kind.trusts(action.request.url) {
                decisionHandler(.cancel)
                return
            }
            if kind == .fcc, action.targetFrame?.isMainFrame == true,
               action.navigationType == .formSubmitted, action.request.httpMethod == "POST" {
                recordAttempt()
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard kind.trusts(webView.url), !confirmed, !submitAttempted,
                  kind != .fcc || !attemptedPrefill else { return }
            attemptedPrefill = true
            Task {
                let prepared = try? await webView.callAsyncJavaScript(
                    kind == .fcc ? Self.prefillScript : Self.ftcPrefillScript, arguments: kind.prefillArguments(draft),
                    contentWorld: .page
                ) as? Bool
                if !confirmed && !submitAttempted { update(prepared == true ? .review : .manual) }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if response.isForMainFrame, let http = response.response as? HTTPURLResponse,
               http.statusCode >= 400 {
                showLoadFailure()
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            let origin = message.frameInfo.securityOrigin
            guard message.name == "fccReceipt", message.frameInfo.isMainFrame,
                  origin.protocol == "https", origin.port == 0 || origin.port == 443,
                  kind.origins.contains("https://" + origin.host),
                  let event = message.body as? String, !confirmed else { return }
            if event == "attempt" {
                recordAttempt()
            } else if event == "receipt", submitAttempted || attemptedPrefill {
                confirmed = true
                update(.submitted)
            }
        }

        private func recordAttempt() {
            guard !submitAttempted, !confirmed else { return }
            submitAttempted = true
            attempted()
        }

        func revealRequiredField(in webView: WKWebView, request: Int) {
            guard kind == .fcc, request > lastRequiredFieldRequest, kind.trusts(webView.url) else { return }
            lastRequiredFieldRequest = request
            webView.evaluateJavaScript(Self.revealRequiredFieldScript, completionHandler: nil)
        }

        private static let revealRequiredFieldScript = #"""
        (() => {
          if (location.origin !== 'https://consumercomplaints.fcc.gov') return;
          const form = document.querySelector('form#new_request, form#new-request-form, #new-request-form form');
          if (!form) return;
          const visible = e => !!e?.getClientRects().length && getComputedStyle(e).visibility === 'visible';
          const role = form.querySelector('#request_custom_fields_22636844');
          const attest = form.querySelector('input[type="checkbox"][name="request[custom_fields][22625624]"]');
          for (const field of form.elements) {
            if (field.disabled || !field.matches('input,select,textarea')) continue;
            const wrapper = field.closest('.form-field, .form-group');
            const required = field === role || field === attest || field.required ||
              field.getAttribute('aria-required') === 'true' || wrapper?.matches('.required') ||
              wrapper?.querySelector('[aria-required="true"]');
            if (!required) continue;
            const widget = wrapper?.querySelector('a.nesty-input, [role="combobox"]');
            const editor = field.name === 'request[description]' ? wrapper?.querySelector('[contenteditable="true"]') : null;
            const target = [widget, editor, field].find(visible);
            if (!target) continue;
            if (field.type === 'hidden' && target === field) continue;
            const empty = field.type === 'checkbox' ? !field.checked :
              field.type === 'radio' ? !Array.from(form.elements).some(e => e.name === field.name && e.checked) :
              !((target === editor ? editor.textContent : field.value) || '').trim() || field.value === '-';
            if (!empty) continue;
            target.scrollIntoView({block: 'center'});
            target.focus({preventScroll: true});
            return;
          }
          const submit = [...form.querySelectorAll('[type="submit"]')].find(visible);
          submit?.scrollIntoView({block: 'center'});
        })()
        """#

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            showLoadFailure()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            showLoadFailure()
        }

        private func showLoadFailure() {
            if !confirmed { update(submitAttempted ? .unconfirmed : .unavailable) }
        }

        var receiptObserver: String {
            let origins = String(decoding: (try? JSONEncoder().encode(kind.origins)) ?? Data("[]".utf8), as: UTF8.self)
            return """
        (() => {
          if (!\(origins).includes(location.origin)) return;
          const post = event => window.webkit.messageHandlers.fccReceipt.postMessage(event);
          const visible = element => !!element?.getClientRects().length
              && getComputedStyle(element).visibility === 'visible';
          document.addEventListener('click', event => {
            if (!event.isTrusted) return;
            const button = event.target.closest('\(kind.submitSelector)');
            if (visible(button) && !button.disabled &&
                /^submit(?: report| complaint)?$/i.test((button.value || button.textContent).trim())) post('attempt');
          }, true);
          document.addEventListener('submit', event => {
            if (event.isTrusted && event.target.matches('#new_request, #new-request-form')) post('attempt');
          }, true);
          const hasReceipt = () => { \(kind.receiptScript) };
          const observer = new MutationObserver(checkReceipt);
          function checkReceipt() {
            if (!hasReceipt()) return;
            observer.disconnect();
            post('receipt');
          }
          observer.observe(document.body, {childList: true, subtree: true, characterData: true, attributes: true});
          checkReceipt();
        })();
        """
        }

        private static let ftcPrefillScript = #"""
        if (!origins.includes(location.origin)) return false;
        if (isUnwantedCall ? location.pathname !== '/report.html'
                           : !['/assistant', '/form/main'].includes(location.pathname)) return false;
        if (window.__rtjFTCForm) return true;
        window.__rtjFTCForm = true;

        const touched = new WeakSet();
        const visible = element => !!element?.getClientRects().length
            && getComputedStyle(element).visibility === 'visible';
        function fill() {
          if (!origins.includes(location.origin)) return;
          if (isUnwantedCall ? location.pathname !== '/report.html'
                             : location.pathname !== '/form/main') return;
          for (const [selector, value] of Object.entries(fields)) {
            const field = document.querySelector(selector);
            if (!value || !visible(field) || field.disabled || field.readOnly || touched.has(field)) continue;
            if (field.value && field.value !== '-') {
              touched.add(field);
              continue;
            }
            const option = field.tagName === 'SELECT'
              ? [...field.options].find(option => option.value === value || option.textContent.trim() === value)
              : null;
            if (field.tagName === 'SELECT' && !option) continue;
            touched.add(field);
            field.value = option?.value ?? (field.maxLength > 0 ? value.slice(0, field.maxLength) : value);
            for (const event of ['input', 'change']) field.dispatchEvent(new Event(event, {bubbles: true}));
          }
          if (isUnwantedCall) {
            const intro = document.querySelector('#MainContinueButton');
            if (visible(intro) && !touched.has(intro)) { touched.add(intro); intro.click(); }
            const call = document.querySelector('#PhoneCallRadioButton');
            if (visible(call) && !touched.has(call)) {
              touched.add(call);
              if (!document.querySelector('input[name="TextMsg"]:checked')) call.click();
            }
          }
        }
        new MutationObserver(fill).observe(document.body, {childList: true, subtree: true, attributes: true});
        fill();
        return true;
        """#

        private static let prefillScript = #"""
        const allowedPage = () => location.origin === 'https://consumercomplaints.fcc.gov'
          && location.pathname === '/hc/en-us/requests/new'
          && new URLSearchParams(location.search).get('ticket_form_id') === '39744';
        if (!allowedPage()) return false;

        const pause = () => new Promise(resolve => setTimeout(resolve, 120));
        for (let i = 0; i < 16 && !document.querySelector('#new_request'); i++) await pause();
        const form = document.querySelector('#new_request');
        if (!allowedPage() || !form || new URL(form.action).origin !== location.origin) return false;

        const visible = element => !!element?.getClientRects().length;
        const normalize = text => (text || '').replace(/\s+/g, ' ').trim().toLowerCase();
        function setValue(element, value) {
          if (!element || !value || (element.value && element.value !== '-')) return false;
          element.value = value;
          for (const name of ['input', 'change']) element.dispatchEvent(new Event(name, {bubbles: true}));
          return element.value === value;
        }

        async function selectChoice(id, label) {
          const input = form.querySelector('#request_custom_fields_' + id);
          if (!input || !label || !allowedPage()) return false;
          if (input.tagName === 'SELECT') {
            const option = [...input.options].find(item => normalize(item.textContent) === normalize(label));
            if (!option || !visible(input)) return false;
            if (!input.value || input.value === '-') setValue(input, option.value);
            return input.value === option.value;
          }
          const wrapper = input.closest('.form-field');
          const trigger = wrapper?.querySelector('a.nesty-input, [role="combobox"]');
          if (!visible(trigger)) return false;
          if (input.value && input.value !== '-') return normalize(trigger.textContent) === normalize(label);
          trigger.click();
          await pause();
          const options = [...document.querySelectorAll('.nesty-panel li, [role="listbox"] [role="option"]')];
          const option = options.find(item => visible(item) && normalize(item.textContent) === normalize(label));
          if (!option || !allowedPage()) {
            document.body.click();
            return false;
          }
          option.click();
          await pause();
          return !!input.value && normalize(trigger.textContent) === normalize(label);
        }

        let selected = true;
        for (const id of ['22619354', '360000167206', '22540114', '22636844']) {
          const choice = await selectChoice(id, choices[id]);
          selected = selected && choice;
        }
        if (!allowedPage()) return false;
        for (const [name, value] of Object.entries(fields)) {
          const field = form.elements.namedItem(name);
          if (name === 'request[description]') {
            const editor = form.querySelector('[contenteditable="true"]');
            if (visible(editor) && !editor.textContent.trim()) {
              editor.textContent = value;
              editor.dispatchEvent(new Event('input', {bubbles: true}));
            }
          }
          setValue(field, value);
        }
        return selected
          && form.elements.namedItem('request[description]')?.value === fields['request[description]']
          && Object.entries(fields).every(([name, value]) => !value || form.elements.namedItem(name)?.value === value);
        """#
    }
}
