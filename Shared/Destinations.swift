import Foundation

/// Every place a report can go. Data-driven: add a case (and, for an automatic partner,
/// a sender in `CommunitySubmitter`) to support a new destination. All start on.
enum Destination: String, CaseIterable, Identifiable, Codable {
    case community
    case fcc
    case ftc
    case carrier7726
    case apwg
    case stateAG

    enum Mode { case automatic, guided }

    enum Action: Equatable {
        /// Sent in the background, no tap needed.
        case automatic
        /// Copy the complaint packet, then open a web form.
        case copyAndOpen(URL)
        /// Open a web page.
        case open(URL)
        /// Compose a text to this short code with the message as the body.
        case textMessage(recipient: String)
        /// Compose an email to this address with the message as the body.
        case email(recipient: String)
    }

    var id: String { rawValue }

    var mode: Mode { self == .community ? .automatic : .guided }

    var title: String {
        switch self {
        case .community: "Report the Junk community database"
        case .fcc: "FCC complaint"
        case .ftc: "FTC (Do Not Call / ReportFraud)"
        case .carrier7726: "Carrier spam report (7726)"
        case .apwg: "APWG phishing report"
        case .stateAG: "State attorney general"
        }
    }

    var shortTitle: String {
        switch self {
        case .community: "Community database"
        case .fcc: "FCC"
        case .ftc: "FTC"
        case .carrier7726: "Your carrier (7726)"
        case .apwg: "APWG"
        case .stateAG: "Attorney general"
        }
    }

    var detail: String {
        switch self {
        case .community:
            "Adds the sender and message to the shared list that powers community call blocking. Sent automatically."
        case .fcc:
            "Copies your complaint and opens the FCC form. The FCC asks for your name and mailing address."
        case .ftc:
            "Copies your complaint and opens ReportFraud.ftc.gov."
        case .carrier7726:
            "Opens a text to 7726 (SPAM) with the message. Your carrier then replies asking for the sender’s number."
        case .apwg:
            "Sends phishing emails and texts with links to the Anti-Phishing Working Group."
        case .stateAG:
            "Opens the directory to find your state attorney general’s complaint form."
        }
    }

    var icon: String {
        switch self {
        case .community: "person.3.fill"
        case .fcc: "building.columns.fill"
        case .ftc: "shield.lefthalf.filled"
        case .carrier7726: "antenna.radiowaves.left.and.right"
        case .apwg: "link.badge.plus"
        case .stateAG: "scalemass.fill"
        }
    }

    var acceptedKinds: Set<String> {
        switch self {
        case .community: ["call", "text", "email"]
        case .fcc: ["call", "text"]
        case .ftc: ["call", "text", "email"]
        case .carrier7726: ["text"]
        case .apwg: ["text", "email"]
        case .stateAG: ["call", "text"]
        }
    }

    var kindsLabel: String {
        ["call": "Calls", "text": "Texts", "email": "Emails"]
            .filter { acceptedKinds.contains($0.key) }
            .sorted { ["call", "text", "email"].firstIndex(of: $0.key)! < ["call", "text", "email"].firstIndex(of: $1.key)! }
            .map(\.value)
            .joined(separator: " · ")
            + (self == .apwg ? " with links" : "")
    }

    var needsProfile: Bool { self == .fcc }

    /// Whether this destination is meaningful for the report at all.
    func applies(to report: JunkReport) -> Bool {
        let kind = report.kind.lowercased()
        guard acceptedKinds.contains(kind) else { return false }
        if self == .apwg, kind == "text" {
            return LinkDetector.containsLink(report.body)
        }
        return true
    }

    func action(for report: JunkReport) -> Action {
        switch self {
        case .community: .automatic
        case .fcc: .copyAndOpen(URL(string: "https://consumercomplaints.fcc.gov/hc/en-us/requests/new")!)
        case .ftc: .copyAndOpen(URL(string: "https://reportfraud.ftc.gov")!)
        case .carrier7726: .textMessage(recipient: "7726")
        case .apwg:
            report.kind.lowercased() == "email"
                ? .email(recipient: "reportphishing@apwg.org")
                : .open(URL(string: "https://apwg.org/sms")!)
        case .stateAG: .copyAndOpen(URL(string: "https://www.naag.org/find-my-ag/")!)
        }
    }

    /// Destinations shown in settings. 7726 is hidden on devices that cannot send texts.
    static func visible(canSendText: Bool) -> [Destination] {
        allCases.filter { $0 != .carrier7726 || canSendText }
    }

    /// Enabled one-tap destinations that apply to this report, in display order.
    static func guided(for report: JunkReport, settings: CommunitySettings, canSendText: Bool) -> [Destination] {
        visible(canSendText: canSendText).filter {
            $0.mode == .guided && settings.isEnabled($0) && $0.applies(to: report)
        }
    }
}

enum LinkDetector {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func containsLink(_ text: String) -> Bool {
        guard !text.isEmpty, let detector else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, options: [], range: range).contains { match in
            guard let url = match.url else { return false }
            return url.scheme?.lowercased() != "mailto" && url.scheme?.lowercased() != "tel"
        }
    }
}
