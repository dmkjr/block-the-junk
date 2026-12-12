package net.sitekings.blockthejunk.core

/** Every place a report can go. Add a case to support a new destination. All guided ones start on. */
enum class Destination(val raw: String) {
    COMMUNITY("community"), FCC("fcc"), FTC("ftc"), CARRIER_7726("carrier7726"), APWG("apwg"), STATE_AG("stateAG");

    sealed interface Action {
        data object Automatic : Action
        data object FccForm : Action
        data object FtcForm : Action
        data object StateComplaint : Action
        data class Open(val url: String) : Action
        data class TextMessage(val recipient: String) : Action
        data class Email(val recipient: String) : Action
    }

    val automatic get() = this == COMMUNITY

    val stepLabel
        get() = when (this) {
            COMMUNITY -> "Automatic"
            FCC, FTC -> "Official form"
            CARRIER_7726 -> "Ready to send"
            APWG -> "Email or web form"
            STATE_AG -> "State portal"
        }

    val title
        get() = when (this) {
            COMMUNITY -> "Block The Junk community database"
            FCC -> "FCC complaint"
            FTC -> "FTC (Do Not Call / ReportFraud)"
            CARRIER_7726 -> "Carrier spam report (7726)"
            APWG -> "APWG phishing report"
            STATE_AG -> "State attorney general"
        }

    val shortTitle
        get() = when (this) {
            COMMUNITY -> "Community database"
            FCC -> "FCC"
            FTC -> "FTC"
            CARRIER_7726 -> "Your carrier (7726)"
            APWG -> "APWG"
            STATE_AG -> "Attorney general"
        }

    val detail
        get() = when (this) {
            COMMUNITY -> "Share the sender and message of new reports automatically. Earlier private reports require your review."
            FCC -> "Copies your complaint text and opens the official FCC form. You paste, review, attest and submit."
            FTC -> "Copies your complaint text and opens the official FTC form. You paste, review and submit."
            CARRIER_7726 -> "Opens your messaging app with a text to 7726 (SPAM). Tap Send, then reply with the sender number if your carrier asks."
            APWG -> "Prepares a phishing email or opens the APWG form for suspicious texts."
            STATE_AG -> "Copies your complaint and opens the consumer protection office for the state in You."
        }

    val acceptedKinds: Set<String>
        get() = when (this) {
            COMMUNITY -> setOf("call", "text", "email")
            FCC -> setOf("call", "text")
            FTC -> setOf("call", "text", "email")
            CARRIER_7726 -> setOf("text")
            APWG -> setOf("text", "email")
            STATE_AG -> setOf("call", "text")
        }

    val kindsLabel: String
        get() = listOf("call" to "Calls", "text" to "Texts", "email" to "Emails")
            .filter { it.first in acceptedKinds }.joinToString(" · ") { it.second } + if (this == APWG) " with links" else ""

    /** Whether this destination is meaningful for the report at all. */
    fun appliesTo(report: JunkReport): Boolean {
        val kind = report.kind.lowercase()
        if (kind !in acceptedKinds) return false
        if (this == APWG && kind == "text") return LinkDetector.containsLink(report.body)
        return true
    }

    fun action(report: JunkReport): Action = when (this) {
        COMMUNITY -> Action.Automatic
        FCC -> Action.FccForm
        FTC -> Action.FtcForm
        CARRIER_7726 -> Action.TextMessage("7726")
        APWG -> if (report.kind.lowercase() == "email") Action.Email("reportphishing@apwg.org") else Action.Open("https://apwg.org/sms")
        STATE_AG -> Action.StateComplaint
    }

    companion object {
        const val FCC_URL = "https://consumercomplaints.fcc.gov/hc/en-us/requests/new?ticket_form_id=39744"
        const val FTC_UNWANTED_CALL_URL = "https://www.donotcall.gov/report.html"
        const val FTC_FRAUD_URL = "https://reportfraud.ftc.gov/assistant"

        fun from(raw: String) = entries.firstOrNull { it.raw == raw }

        /** Destinations shown in settings. 7726 is hidden on devices that cannot send texts. */
        fun visible(canSendText: Boolean) = entries.filter { it != CARRIER_7726 || canSendText }

        /** Enabled one-tap destinations that apply to this report, in display order. */
        fun guided(report: JunkReport, settings: CommunitySettings, canSendText: Boolean) =
            visible(canSendText).filter { !it.automatic && settings.isEnabled(it) && it.appliesTo(report) }

        /** The 5-6 digit short code or the E.164 number a carrier report should name. */
        fun carrierSender(report: JunkReport): String? {
            if (report.kind.lowercase() != "text") return null
            val sender = report.address.trim()
            if (Regex("^[0-9]{5,6}$").matches(sender)) return sender
            val number = Numbers.phoneNumber(sender) ?: return null
            return if (number >= Numbers.MINIMUM_BLOCKABLE) "+$number" else null
        }
    }
}

/** Finds web links in text without any platform dependency. */
object LinkDetector {
    private val scheme = Regex("(?i)\\bhttps?://[^\\s<>\"]+")
    private val bare = Regex("(?i)(?<![@\\w.-])(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\\.)+([a-z]{2,24})\\b(?::\\d+)?(?:/[^\\s<>\"]*)?")
    private val knownEndings = setOf(
        "com", "net", "org", "gov", "edu", "mil", "io", "co", "us", "info", "biz", "me", "ly", "app", "dev", "link", "site",
        "online", "store", "club", "tech", "help", "page", "ai", "to", "tv", "ws", "gl", "is", "tk", "ml", "ga", "cf", "gq", "ru", "cn",
        "top", "xyz", "vip", "icu", "cc", "click", "cyou", "sbs", "cfd", "win", "bond", "lol", "live", "shop", "buzz", "rest",
        "monster", "quest", "loan", "work", "fit", "pw", "id", "sh", "gd", "su", "in", "uk", "ca", "de", "fr", "jp",
    )
    private const val TRAILING = ".,;:!?)]}'\"”’"

    /** Lowercase hosts of every http(s) link, or a scheme-less address with a known ending, with "www." removed. */
    fun hosts(text: String): List<String> {
        val found = mutableListOf<String>()
        val covered = mutableListOf<IntRange>()
        for (m in scheme.findAll(text)) {
            covered += m.range
            hostOf(m.value.trimEnd { it in TRAILING })?.let { found += it }
        }
        for (m in bare.findAll(text)) {
            if (covered.any { m.range.first in it }) continue
            if (m.groupValues[1].lowercase() !in knownEndings) continue
            hostOf(m.value.trimEnd { it in TRAILING })?.let { found += it }
        }
        return found
    }

    private fun hostOf(link: String): String? {
        var rest = link.substringAfter("://", link)
        rest = rest.substringBefore('/').substringBefore('?').substringBefore('#').substringAfter('@').substringBefore(':')
        rest = rest.lowercase().trim('.')
        if (rest.isEmpty() || !rest.contains('.')) return null
        return if (rest.startsWith("www.")) rest.drop(4) else rest
    }

    fun containsLink(text: String): Boolean = text.isNotEmpty() && hosts(text).isNotEmpty()
}

class StateComplaintRoute(state: String) {
    val name: String?
    val url: String
    val requiresSouthCarolinaAccount: Boolean

    init {
        val code = code(state)
        name = code?.let { states[it] }
        url = code?.let { routes[it] } ?: DIRECTORY_URL
        requiresSouthCarolinaAccount = code == "SC"
    }

    companion object {
        const val DIRECTORY_URL = "https://www.usa.gov/state-consumer"

        fun code(state: String): String? {
            val value = state.trim()
            val abbreviation = value.uppercase()
            if (abbreviation in states) return abbreviation
            return states.entries.firstOrNull { it.value.equals(value, ignoreCase = true) }?.key
        }

        fun name(state: String): String? = code(state)?.let { states[it] }

        private val states = mapOf(
        "AL" to "Alabama",
        "AK" to "Alaska",
        "AZ" to "Arizona",
        "AR" to "Arkansas",
        "CA" to "California",
        "CO" to "Colorado",
        "CT" to "Connecticut",
        "DE" to "Delaware",
        "DC" to "District of Columbia",
        "FL" to "Florida",
        "GA" to "Georgia",
        "HI" to "Hawaii",
        "ID" to "Idaho",
        "IL" to "Illinois",
        "IN" to "Indiana",
        "IA" to "Iowa",
        "KS" to "Kansas",
        "KY" to "Kentucky",
        "LA" to "Louisiana",
        "ME" to "Maine",
        "MD" to "Maryland",
        "MA" to "Massachusetts",
        "MI" to "Michigan",
        "MN" to "Minnesota",
        "MS" to "Mississippi",
        "MO" to "Missouri",
        "MT" to "Montana",
        "NE" to "Nebraska",
        "NV" to "Nevada",
        "NH" to "New Hampshire",
        "NJ" to "New Jersey",
        "NM" to "New Mexico",
        "NY" to "New York",
        "NC" to "North Carolina",
        "ND" to "North Dakota",
        "OH" to "Ohio",
        "OK" to "Oklahoma",
        "OR" to "Oregon",
        "PA" to "Pennsylvania",
        "RI" to "Rhode Island",
        "SC" to "South Carolina",
        "SD" to "South Dakota",
        "TN" to "Tennessee",
        "TX" to "Texas",
        "UT" to "Utah",
        "VT" to "Vermont",
        "VA" to "Virginia",
        "WA" to "Washington",
        "WV" to "West Virginia",
        "WI" to "Wisconsin",
        "WY" to "Wyoming",
        "AS" to "American Samoa",
        "GU" to "Guam",
        "MP" to "Northern Mariana Islands",
        "PR" to "Puerto Rico",
        "VI" to "Virgin Islands",
        )

        // https://www.usa.gov/state-consumer lists these offices. SC and NC link directly to filing.
        private val routes = mapOf(
        "AK" to "https://www.law.alaska.gov/department/civil/consumer/cpindex.html",
        "AL" to "https://www.alabamaag.gov/consumer-complaint/",
        "AR" to "https://arkansasag.gov/divisions/public-protection/consumer-protection/",
        "AS" to "https://legalaffairs.as.gov/consumers",
        "AZ" to "https://www.azag.gov/consumer",
        "CA" to "https://www.dca.ca.gov/",
        "CO" to "https://coag.gov/office-sections/consumer-protection/",
        "CT" to "https://portal.ct.gov/dcp",
        "DC" to "https://oag.dc.gov/consumer-protection",
        "DE" to "https://attorneygeneral.delaware.gov/fraud/cpu/",
        "FL" to "https://www.fdacs.gov/Divisions-Offices/Consumer-Services",
        "GA" to "https://consumer.georgia.gov/",
        "GU" to "https://guamattorneygeneral.org/consumer-protection/",
        "HI" to "https://cca.hawaii.gov/ocp/",
        "IA" to "https://www.iowaattorneygeneral.gov/about-us/divisions/consumer-protection",
        "ID" to "https://www.ag.idaho.gov/consumer-protection/",
        "IL" to "https://illinoisattorneygeneral.gov/consumer-protection/",
        "IN" to "https://www.in.gov/attorneygeneral/consumer-protection-division/",
        "KS" to "https://www.ag.ks.gov/divisions/public-protection/consumer-protection",
        "KY" to "https://www.ag.ky.gov/about/Office-Divisions/OCP/Pages/default.aspx",
        "LA" to "https://www.ag.state.la.us/Division/PublicProtection#consumer-protection",
        "MA" to "https://www.mass.gov/orgs/office-of-consumer-affairs-and-business-regulation",
        "MD" to "https://www.marylandattorneygeneral.gov/Pages/CPD/default.aspx",
        "ME" to "https://www.maine.gov/ag/consumer/index.shtml",
        "MI" to "https://www.michigan.gov/consumerprotection",
        "MN" to "https://www.ag.state.mn.us/default.asp",
        "MO" to "https://ago.mo.gov/civil-division/consumer",
        "MP" to "https://www.cnmioag.org/divisions/consumer-protection/",
        "MS" to "https://attorneygenerallynnfitch.com/divisions/consumer-protection/",
        "MT" to "https://dojmt.gov/office-of-consumer-protection/",
        "NC" to "https://ncdoj.gov/report-robocalls/",
        "ND" to "https://attorneygeneral.nd.gov/consumer-resources/",
        "NE" to "https://protectthegoodlife.nebraska.gov/",
        "NH" to "https://www.doj.nh.gov/citizens/consumer-protection-antitrust-bureau",
        "NJ" to "https://www.njconsumeraffairs.gov/",
        "NM" to "https://nmdoj.gov/about-the-office/consumer-affairs/#consumer-protection",
        "NV" to "https://ag.nv.gov/About/Consumer_Protection/Bureau_of_Consumer_Protection/",
        "NY" to "https://dos.ny.gov/consumer-protection",
        "OH" to "https://www.ohioattorneygeneral.gov/about-ag/service-divisions/consumer-protection",
        "OK" to "https://oklahoma.gov/oag/about/divisions/cpu.html",
        "OR" to "https://www.doj.state.or.us/consumer-protection/",
        "PA" to "https://www.attorneygeneral.gov/submit-a-complaint/",
        "PR" to "https://www.daco.pr.gov/",
        "RI" to "https://riag.ri.gov/consumerprotection",
        "SC" to "https://applications.sc.gov/DCAComplaintSystem/Login/ConsumerLogin.aspx",
        "SD" to "https://consumer.sd.gov/",
        "TN" to "https://www.tn.gov/attorneygeneral/working-for-tennessee/consumer-affairs.html",
        "TX" to "https://www.texasattorneygeneral.gov/consumer-protection",
        "UT" to "https://dcp.utah.gov/",
        "VA" to "https://www.oag.state.va.us/consumer-protection/",
        "VI" to "https://www.dlca.vi.gov/consumeraffairs/",
        "VT" to "https://ago.vermont.gov/cap",
        "WA" to "https://www.atg.wa.gov/consumer-protection",
        "WI" to "https://datcp.wi.gov/Pages/Programs_Services/ConsumerProtection.aspx",
        "WV" to "https://ago.wv.gov/consumer-protection/preventing-robocalls",
        "WY" to "https://ag.wyo.gov/law-office-division/consumer-protection-and-antitrust-unit",
        )
    }
}
