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
        case fccForm
        case ftcForm
        case stateComplaint
        /// Open a web page.
        case open(URL)
        /// Compose a text to this short code with the message as the body.
        case textMessage(recipient: String)
        /// Compose an email to this address with the message as the body.
        case email(recipient: String)
    }

    var id: String { rawValue }

    var mode: Mode { self == .community ? .automatic : .guided }

    var stepLabel: String {
        switch self {
        case .community: "Automatic"
        case .fcc, .ftc: "Prefilled"
        case .carrier7726: "Ready to send"
        case .apwg: "Email or web form"
        case .stateAG: "State portal"
        }
    }

    static func carrierSender(for report: JunkReport) -> String? {
        guard report.kind.lowercased() == "text" else { return nil }
        let sender = report.address.trimmingCharacters(in: .whitespacesAndNewlines)
        if sender.range(of: #"^[0-9]{5,6}$"#, options: .regularExpression) != nil { return sender }
        guard let number = BlocklistBuilder.phoneNumber(from: sender),
              number >= BlocklistBuilder.minimumBlockable else { return nil }
        return "+\(number)"
    }

    var title: String {
        switch self {
        case .community: "Block The Junk community database"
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
            "Share the sender and message of new reports automatically. Earlier private reports require your review."
        case .fcc:
            "Fills the official form from You and this report. You review, attest, and submit."
        case .ftc:
            "Opens the FTC form here and fills known details. Review and submit when ready."
        case .carrier7726:
            "Fills a text to 7726 (SPAM). Tap Send, then reply with the sender number if your carrier asks."
        case .apwg:
            "Prepares a phishing email or opens the APWG form for suspicious texts."
        case .stateAG:
            "Prepares your complaint and opens the consumer protection office for the state in You."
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
        case .fcc: .fccForm
        case .ftc: .ftcForm
        case .carrier7726: .textMessage(recipient: "7726")
        case .apwg:
            report.kind.lowercased() == "email"
                ? .email(recipient: "reportphishing@apwg.org")
                : .open(URL(string: "https://apwg.org/sms")!)
        case .stateAG: .stateComplaint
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


struct StateComplaintRoute {
    static let directoryURL = URL(string: "https://www.usa.gov/state-consumer")!

    let name: String?
    let url: URL
    let requiresSouthCarolinaAccount: Bool

    init(state: String) {
        let code = Self.code(for: state)
        name = code.flatMap { Self.states[$0] }
        url = code.flatMap { Self.routes[$0] }.flatMap(URL.init(string:)) ?? Self.directoryURL
        requiresSouthCarolinaAccount = code == "SC"
    }

    static func code(for state: String) -> String? {
        let value = state.trimmingCharacters(in: .whitespacesAndNewlines)
        let abbreviation = value.uppercased()
        if states[abbreviation] != nil { return abbreviation }
        return states.first { $0.value.caseInsensitiveCompare(value) == .orderedSame }?.key
    }

    static func name(for state: String) -> String? {
        code(for: state).flatMap { states[$0] }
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

    // https://www.usa.gov/state-consumer lists these offices. SC and NC link directly to filing.
    private static let routes = [
        "AK": "https://www.law.alaska.gov/department/civil/consumer/cpindex.html",
        "AL": "https://www.alabamaag.gov/consumer-complaint/",
        "AR": "https://arkansasag.gov/divisions/public-protection/consumer-protection/",
        "AS": "https://legalaffairs.as.gov/consumers",
        "AZ": "https://www.azag.gov/consumer",
        "CA": "https://www.dca.ca.gov/",
        "CO": "https://coag.gov/office-sections/consumer-protection/",
        "CT": "https://portal.ct.gov/dcp",
        "DC": "https://oag.dc.gov/consumer-protection",
        "DE": "https://attorneygeneral.delaware.gov/fraud/cpu/",
        "FL": "https://www.fdacs.gov/Divisions-Offices/Consumer-Services",
        "GA": "https://consumer.georgia.gov/",
        "GU": "https://guamattorneygeneral.org/consumer-protection/",
        "HI": "https://cca.hawaii.gov/ocp/",
        "IA": "https://www.iowaattorneygeneral.gov/about-us/divisions/consumer-protection",
        "ID": "https://www.ag.idaho.gov/consumer-protection/",
        "IL": "https://illinoisattorneygeneral.gov/consumer-protection/",
        "IN": "https://www.in.gov/attorneygeneral/consumer-protection-division/",
        "KS": "https://www.ag.ks.gov/divisions/public-protection/consumer-protection",
        "KY": "https://www.ag.ky.gov/about/Office-Divisions/OCP/Pages/default.aspx",
        "LA": "https://www.ag.state.la.us/Division/PublicProtection#consumer-protection",
        "MA": "https://www.mass.gov/orgs/office-of-consumer-affairs-and-business-regulation",
        "MD": "https://www.marylandattorneygeneral.gov/Pages/CPD/default.aspx",
        "ME": "https://www.maine.gov/ag/consumer/index.shtml",
        "MI": "https://www.michigan.gov/consumerprotection",
        "MN": "https://www.ag.state.mn.us/default.asp",
        "MO": "https://ago.mo.gov/civil-division/consumer",
        "MP": "https://www.cnmioag.org/divisions/consumer-protection/",
        "MS": "https://attorneygenerallynnfitch.com/divisions/consumer-protection/",
        "MT": "https://dojmt.gov/office-of-consumer-protection/",
        "NC": "https://ncdoj.gov/report-robocalls/",
        "ND": "https://attorneygeneral.nd.gov/consumer-resources/",
        "NE": "https://protectthegoodlife.nebraska.gov/",
        "NH": "https://www.doj.nh.gov/citizens/consumer-protection-antitrust-bureau",
        "NJ": "https://www.njconsumeraffairs.gov/",
        "NM": "https://nmdoj.gov/about-the-office/consumer-affairs/#consumer-protection",
        "NV": "https://ag.nv.gov/About/Consumer_Protection/Bureau_of_Consumer_Protection/",
        "NY": "https://dos.ny.gov/consumer-protection",
        "OH": "https://www.ohioattorneygeneral.gov/about-ag/service-divisions/consumer-protection",
        "OK": "https://oklahoma.gov/oag/about/divisions/cpu.html",
        "OR": "https://www.doj.state.or.us/consumer-protection/",
        "PA": "https://www.attorneygeneral.gov/submit-a-complaint/",
        "PR": "https://www.daco.pr.gov/",
        "RI": "https://riag.ri.gov/consumerprotection",
        "SC": "https://applications.sc.gov/DCAComplaintSystem/Login/ConsumerLogin.aspx",
        "SD": "https://consumer.sd.gov/",
        "TN": "https://www.tn.gov/attorneygeneral/working-for-tennessee/consumer-affairs.html",
        "TX": "https://www.texasattorneygeneral.gov/consumer-protection",
        "UT": "https://dcp.utah.gov/",
        "VA": "https://www.oag.state.va.us/consumer-protection/",
        "VI": "https://www.dlca.vi.gov/consumeraffairs/",
        "VT": "https://ago.vermont.gov/cap",
        "WA": "https://www.atg.wa.gov/consumer-protection",
        "WI": "https://datcp.wi.gov/Pages/Programs_Services/ConsumerProtection.aspx",
        "WV": "https://ago.wv.gov/consumer-protection/preventing-robocalls",
        "WY": "https://ag.wyo.gov/law-office-division/consumer-protection-and-antitrust-unit",
    ]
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
