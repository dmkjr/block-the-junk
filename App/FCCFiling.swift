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
        ].mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    var callerID: String {
        let address = report.address
        guard !address.hasPrefix("+") || (address.hasPrefix("+1") && address.count == 12) else { return "" }
        return Self.formattedPhone(address)
    }

    var additionalInformation: String {
        var lines = [report.note.trimmingCharacters(in: .whitespacesAndNewlines)]
        if callerID.isEmpty, report.address.hasPrefix("+"),
           (8...15).contains(report.address.dropFirst().count),
           report.address.dropFirst().allSatisfy({ $0.isASCII && $0.isNumber }) {
            lines.append("Caller ID: \(report.address)")
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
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
        if self == .fcc {
            return [
                "fields": draft.fields, "choices": draft.choices, "callerID": draft.callerID,
                "additional": draft.additionalInformation, "isText": draft.report.kind.lowercased() == "text",
            ]
        }
        let p = draft.profile
        let report = draft.report
        let state = p.state.trimmingCharacters(in: .whitespacesAndNewlines)
        let stateCode = FCCDraft.states.first(where: { $0.value.caseInsensitiveCompare(state) == .orderedSame })?.key ?? state.uppercased()
        let phone = draft.fields["request[custom_fields][22625614]"] ?? ""
        let caller = draft.callerID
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
    let rejected: () -> Void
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
                    if kind == .fcc && [.review, .manual, .needsAnswers, .awaitingReceipt, .unconfirmed].contains(state) {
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
                    }, rejected: rejected) { value in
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
    case loading, review, manual, unavailable, needsAnswers, awaitingReceipt, unconfirmed, submitted

    func message(for kind: AgencyFilingKind) -> String {
        let agency = kind.destination.shortTitle
        return switch self {
        case .loading: "Preparing the official \(agency) form…"
        case .review:
            switch kind {
            case .fcc: "We fill in details from You and this report as questions appear. Tap Next required field to work through the remaining questions."
            case .ftcUnwantedCall: "Review the prefilled number. Enter when the call happened and answer the remaining questions before submitting."
            case .ftcFraud: "Review the prefilled details and answer any remaining questions before submitting."
            }
        case .manual: "Some fields may need your input. You can copy your complaint and paste it into the form below."
        case .unavailable: "The \(agency) form couldn’t load. Retry here when you’re connected."
        case .needsAnswers: "The FCC form needs corrections. Use Next required field to review them before submitting again."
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
    let rejected: () -> Void
    let update: (FCCFormState) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(kind: kind, draft: draft, attempted: attempted, rejected: rejected, update: update) }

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
        let rejected: () -> Void
        let update: (FCCFormState) -> Void
        private var attemptedPrefill = false
        private var submitAttempted = false
        private var confirmed = false
        private var needsAnswers = false
        private var documentNumber = 0
        private var lastRequiredFieldRequest = 0

        init(kind: AgencyFilingKind, draft: FCCDraft, attempted: @escaping () -> Void,
             rejected: @escaping () -> Void, update: @escaping (FCCFormState) -> Void) {
            self.kind = kind
            self.draft = draft
            self.attempted = attempted
            self.rejected = rejected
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
            guard kind.trusts(webView.url), !confirmed, kind == .fcc || !submitAttempted else { return }
            attemptedPrefill = true
            documentNumber += 1
            let currentDocument = documentNumber
            Task {
                let prepared = try? await webView.callAsyncJavaScript(
                    kind == .fcc ? Self.prefillScript : Self.ftcPrefillScript, arguments: kind.prefillArguments(draft),
                    contentWorld: .page
                ) as? Bool
                guard documentNumber == currentDocument, !confirmed, !submitAttempted else { return }
                if needsAnswers {
                    _ = try? await webView.evaluateJavaScript(Self.revealRequiredFieldScript)
                } else {
                    update(prepared == true ? .review : .manual)
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if response.isForMainFrame, let http = response.response as? HTTPURLResponse,
               http.statusCode >= 400 {
                if kind == .fcc, submitAttempted, kind.trusts(http.url),
                   [400, 422].contains(http.statusCode),
                   ["/hc/en-us/requests", "/hc/en-us/requests/new"].contains(http.url?.path ?? "") {
                    decisionHandler(.allow)
                    return
                }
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
            } else if event == "validation", kind == .fcc, submitAttempted {
                submitAttempted = false
                needsAnswers = true
                rejected()
                update(.needsAnswers)
                message.webView?.evaluateJavaScript(Self.revealRequiredFieldScript, completionHandler: nil)
            } else if event == "receipt", submitAttempted || attemptedPrefill {
                confirmed = true
                update(.submitted)
            }
        }

        private func recordAttempt() {
            guard !submitAttempted, !confirmed else { return }
            needsAnswers = false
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
          const highlight = target => {
            target.animate([{outline: '3px solid #126e5b', outlineOffset: '3px'}],
              {duration: 5000, fill: 'none'});
            target.scrollIntoView({block: 'center'});
          };
          let firstEmpty;
          const role = form.querySelector('#request_custom_fields_22636844');
          const attest = form.querySelector('input[type="checkbox"][name="request[custom_fields][22625624]"]');
          for (const field of form.elements) {
            if (field.disabled || !field.matches('input,select,textarea')) continue;
            const wrapper = field.closest('.form-field, .form-group');
            const required = field === role || field === attest || field.required ||
              field.getAttribute('aria-required') === 'true' || wrapper?.matches('.required') ||
              wrapper?.querySelector('[aria-required="true"], .required-indicator, label abbr[title="required"]') ||
              wrapper?.querySelector('label')?.textContent.trim().endsWith('*');
            const invalid = field.matches('[aria-invalid="true"], :user-invalid') ||
              [...(wrapper?.querySelectorAll('.notification-error, .error_message, .field-error, [aria-invalid="true"]') ?? [])].some(visible);
            if (!required && !invalid) continue;
            const widget = wrapper?.querySelector('a.nesty-input, [role="combobox"]');
            const editor = field.name === 'request[description]' ? wrapper?.querySelector('[contenteditable="true"]') : null;
            const target = [widget, editor, field].find(visible);
            if (!target) continue;
            if (field.type === 'hidden' && target === field) continue;
            const empty = field.type === 'checkbox' ? !field.checked :
              field.type === 'radio' ? !Array.from(form.elements).some(e => e.name === field.name && e.checked) :
              !((target === editor ? editor.textContent : field.value) || '').trim() || field.value === '-';
            if (invalid && (empty || !field.validity.valid)) { highlight(target); return; }
            if (empty && !firstEmpty) firstEmpty = target;
          }
          const submit = [...form.querySelectorAll('[type="submit"]')].find(visible);
          if (firstEmpty || submit) highlight(firstEmpty || submit);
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
          const watchValidation = \(kind == .fcc);
          const formSelector = 'form#new_request, form#new-request-form, #new-request-form form';
          const validation = () => [...(document.querySelector(formSelector)
            ?.querySelectorAll('.notification-error, .error_message, .field-error, [aria-invalid="true"]') ?? [])]
            .filter(visible).map(e => e.id + ':' + e.textContent.trim()).join('|');
          let lastValidation = '';
          document.addEventListener('click', event => {
            if (!event.isTrusted) return;
            const button = event.target.closest('\(kind.submitSelector)');
            if (visible(button) && !button.disabled &&
                /^submit(?: report| complaint)?$/i.test((button.value || button.textContent).trim())) {
              if (watchValidation) lastValidation = validation();
              post('attempt');
            }
          }, true);
          document.addEventListener('submit', event => {
            if (event.isTrusted && event.target.matches(formSelector)) post('attempt');
          }, true);
          document.addEventListener('invalid', event => {
            if (watchValidation && event.isTrusted && event.target.closest(formSelector)) post('validation');
          }, true);
          const hasReceipt = () => { \(kind.receiptScript) };
          const observer = new MutationObserver(checkReceipt);
          function checkReceipt() {
            if (hasReceipt()) {
              observer.disconnect();
              post('receipt');
            } else if (watchValidation) {
              const currentValidation = validation();
              if (currentValidation && currentValidation !== lastValidation) post('validation');
              lastValidation = currentValidation;
            }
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
        const allowedPage = () => location.origin === 'https://consumercomplaints.fcc.gov' &&
          ['/hc/en-us/requests/new', '/hc/en-us/requests'].includes(location.pathname);
        if (!allowedPage()) return false;
        const formSelector = 'form#new_request, form#new-request-form, #new-request-form form';
        const choiceIDs = ['22619354', '360000167206', '22540114', '22636844'];
        function requestForm() {
          const ticketID = new URLSearchParams(location.search).get('ticket_form_id');
          if (!allowedPage() || (ticketID && ticketID !== '39744')) return null;
          const form = document.querySelector(formSelector);
          if (!form || new URL(form.action).origin !== location.origin) return null;
          if (ticketID === '39744') return form;
          return form.querySelector('#request_custom_fields_360000167206') ? form : null;
        }
        const pause = () => new Promise(resolve => setTimeout(resolve, 120));
        for (let i = 0; i < 16 && !requestForm(); i++) await pause();
        if (!requestForm()) return false;
        if (window.__rtjFCCForm) return true;
        window.__rtjFCCForm = true;

        const touched = new Set();
        const triedWidgets = new WeakSet();
        const visible = element => !!element?.getClientRects().length &&
          getComputedStyle(element).visibility === 'visible';
        const normalize = text => (text || '').replace(/\s+/g, ' ').trim().toLowerCase();
        const blank = field => !field.value?.trim() || field.value === '-';
        function setValue(field, value, surface = field) {
          if (!field || !value || !visible(surface) || field.disabled || field.readOnly ||
              !blank(field) || touched.has(field.name)) return;
          field.value = field.maxLength > 0 ? value.slice(0, field.maxLength) : value;
          for (const name of ['input', 'change']) field.dispatchEvent(new Event(name, {bubbles: true}));
        }
        function findField(form, labelStart) {
          const label = [...form.querySelectorAll('label')].find(label =>
            visible(label) && normalize(label.textContent).startsWith(labelStart));
          return label?.control || (label?.htmlFor ? document.getElementById(label.htmlFor) : null);
        }
        async function selectChoice(form, field, label) {
          if (!label || !field || !blank(field) || field.disabled || touched.has(field.name)) return;
          if (field.tagName === 'SELECT') {
            const option = [...field.options].find(item => !item.disabled && normalize(item.textContent) === normalize(label));
            if (option) setValue(field, option.value);
            return;
          }
          const trigger = field.closest('.form-field, .form-group')?.querySelector('a.nesty-input, [role="combobox"]');
          if (!visible(trigger) || triedWidgets.has(trigger) ||
              [...document.querySelectorAll('.nesty-panel, [role="listbox"]')].some(visible)) return;
          triedWidgets.add(trigger);
          trigger.click();
          await pause();
          if (requestForm() !== form || !trigger.isConnected || !blank(field) || touched.has(field.name)) return;
          const options = [...document.querySelectorAll('.nesty-panel li, [role="listbox"] [role="option"]')];
          const option = options.find(item => visible(item) && normalize(item.textContent) === normalize(label));
          if (option) option.click();
          else if (visible(trigger)) trigger.click();
        }

        for (const name of ['input', 'change']) {
          document.addEventListener(name, event => {
            if (!event.isTrusted || !event.target.closest(formSelector)) return;
            const field = event.target.closest('[contenteditable]') ? 'request[description]' : event.target.name;
            if (field) touched.add(field);
            scheduleFill();
          }, true);
        }
        // Zendesk’s dropdowns update hidden inputs via synthetic events. Track the user's widget clicks.
        document.addEventListener('click', event => {
          if (!event.isTrusted) return;
          const trigger = event.target.closest('a.nesty-input, [role="combobox"]');
          if (!trigger?.closest(formSelector)) return;
          const field = trigger.closest('.form-field, .form-group')?.querySelector('input[type="hidden"]');
          if (field?.name) touched.add(field.name);
        }, true);

        let timer;
        let filling = false;
        let fillAgain = false;
        function scheduleFill() {
          if (filling) { fillAgain = true; return; }
          clearTimeout(timer);
          timer = setTimeout(fill, 80);
        }
        async function fill() {
          const form = requestForm();
          if (!form) return;
          filling = true;
          try {
            for (const id of choiceIDs) {
              if (requestForm() !== form) return;
              await selectChoice(form, form.querySelector('#request_custom_fields_' + id), choices[id]);
            }
            if (requestForm() !== form) return;
            if (isText) {
              await selectChoice(form, findField(form, 'type of call or message'), 'Text Message');
            }
            if (requestForm() !== form) return;
            const hasCallerID = findField(form, 'did you receive caller id information');
            if (callerID) await selectChoice(form, hasCallerID, 'Yes');
            if (requestForm() !== form) return;
            setValue(findField(form, 'caller id number'), callerID);
            setValue(findField(form, 'additional information'), additional);
            for (const [name, value] of Object.entries(fields)) {
              const field = form.elements.namedItem(name);
              if (name !== 'request[description]') {
                setValue(field, value);
                continue;
              }
              const editor = form.querySelector('[contenteditable="true"]');
              if (value && visible(editor) && !editor.textContent.trim() && !touched.has(name)) {
                editor.textContent = value;
                editor.dispatchEvent(new Event('input', {bubbles: true}));
              }
              setValue(field, value, visible(editor) ? editor : field);
            }
          } finally {
            filling = false;
            if (fillAgain) {
              fillAgain = false;
              scheduleFill();
            }
          }
        }
        new MutationObserver(scheduleFill).observe(document.body, {
          childList: true, subtree: true, attributes: true, characterData: true
        });
        await fill();
        return true;
        """#
    }
}
