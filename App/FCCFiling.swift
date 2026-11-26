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
        ]
    }

    private static let states = [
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

struct FCCFilingView: View {
    @Environment(\.dismiss) private var dismiss
    let draft: FCCDraft
    let fallbackPacket: String
    let submitted: () -> Void
    @State private var state = FCCFormState.loading
    @State private var formInstance = UUID()
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(state.message)
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.thinMaterial)
                    .accessibilityIdentifier("fcc.filingStatus")
                if AppEnvironment.isOffline {
                    Spacer()
                } else {
                    FCCWebForm(draft: draft) { value in
                        state = value
                        if value == .submitted { submitted() }
                    }
                    .id(formInstance)
                }
            }
            .navigationTitle("FCC complaint")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                if state == .unavailable {
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Retry FCC form") {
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
        }
        .onAppear {
            if AppEnvironment.isOffline { state = .unavailable }
        }
    }
}

private enum FCCFormState: Equatable {
    case loading, review, manual, unavailable, unconfirmed, submitted

    var message: String {
        switch self {
        case .loading: "Preparing the FCC’s official form…"
        case .review: "Review the prefilled details, complete any remaining fields, and submit on this form. The FCC asks you to make the declaration yourself."
        case .manual: "Some fields may need your input. You can copy your complaint and paste it into the form below."
        case .unavailable: "The FCC form couldn’t load. Retry here when you’re connected."
        case .unconfirmed: "No confirmation came back. Check for an FCC confirmation email before trying again."
        case .submitted: "The FCC confirmed that your complaint was submitted."
        }
    }
}

private struct FCCWebForm: UIViewRepresentable {
    let draft: FCCDraft
    let update: (FCCFormState) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(draft: draft, update: update) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, contentWorld: .defaultClient, name: "fccReceipt")
        config.userContentController.addUserScript(WKUserScript(
            source: Coordinator.receiptObserver,
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient
        ))
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: FCCDraft.url, timeoutInterval: 25))
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.navigationDelegate = nil
        uiView.stopLoading()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "fccReceipt", contentWorld: .defaultClient)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let draft: FCCDraft
        let update: (FCCFormState) -> Void
        private var attemptedPrefill = false
        private var confirmed = false

        init(draft: FCCDraft, update: @escaping (FCCFormState) -> Void) {
            self.draft = draft
            self.update = update
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.targetFrame?.isMainFrame == true && !FCCDraft.trusts(action.request.url) {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard FCCDraft.trusts(webView.url), !attemptedPrefill, !confirmed else { return }
            attemptedPrefill = true
            Task {
                let prepared = try? await webView.callAsyncJavaScript(
                    Self.prefillScript, arguments: ["fields": draft.fields, "choices": draft.choices],
                    contentWorld: .page
                ) as? Bool
                if !confirmed { update(prepared == true ? .review : .manual) }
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
            guard message.name == "fccReceipt", message.frameInfo.isMainFrame,
                  FCCDraft.trusts(message.frameInfo.request.url),
                  message.body as? Bool == true, attemptedPrefill, !confirmed else { return }
            confirmed = true
            update(.submitted)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            showLoadFailure()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            showLoadFailure()
        }

        private func showLoadFailure() {
            if !confirmed { update(attemptedPrefill ? .unconfirmed : .unavailable) }
        }

        private static let receiptScript = """
        if (location.origin !== 'https://consumercomplaints.fcc.gov') return false;
        const receipt = document.querySelector('[data-test-id="notification"] strong');
        return !!receipt?.getClientRects().length
          && receipt.textContent.trim() === 'Your request was successfully submitted.';
        """

        static let receiptObserver = """
        (() => {
          const hasReceipt = () => { \(receiptScript) };
          const observer = new MutationObserver(checkReceipt);
          function checkReceipt() {
            if (!hasReceipt()) return;
            observer.disconnect();
            window.webkit.messageHandlers.fccReceipt.postMessage(true);
          }
          observer.observe(document.body, {childList: true, subtree: true, characterData: true, attributes: true});
          checkReceipt();
        })();
        """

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
          if (!element || !value || element.value) return false;
          element.value = value;
          for (const name of ['input', 'change']) element.dispatchEvent(new Event(name, {bubbles: true}));
          return element.value === value;
        }

        async function selectChoice(id, label) {
          const input = form.querySelector('#request_custom_fields_' + id);
          if (!input || !label || !allowedPage()) return false;
          const wrapper = input.closest('.form-field');
          const trigger = wrapper?.querySelector('a.nesty-input, [role="combobox"]');
          if (!visible(trigger)) return false;
          if (input.value) return normalize(trigger.textContent) === normalize(label);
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
        for (const id of ['22619354', '360000167206', '22540114']) {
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
