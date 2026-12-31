package net.sitekings.blockthejunk.core

/** What the text checker knows about senders. */
data class MessageFilterLists(
    val allowed: Set<Long> = emptySet(),
    val blocked: Set<Long> = emptySet(),
    val suspected: Set<Long> = emptySet(),
    val prefixes: Set<Long> = emptySet(),
    /** Senders of texts the user reported, normalized. */
    val reportedSenders: Set<String> = emptySet(),
)

/**
 * Classifies a text the way the iOS Message Filter does. On Android this only powers the "check this text" tool:
 * Android lets only the default SMS app filter texts, so the app never filters texts on its own.
 */
object MessageFilter {
    sealed interface Verdict {
        val reason: Reason
        data class Allow(override val reason: Reason) : Verdict
        data class Junk(override val reason: Reason) : Verdict
    }

    val Verdict.isJunk get() = this is Verdict.Junk

    enum class Reason(val explanation: String) {
        ALWAYS_ALLOW("The sender is on your Always Allow list."),
        NO_MATCH("Nothing in this text matched your filters."),
        VERIFICATION_CODE("It looks like a verification code, so it is never flagged by scam patterns."),
        OFFICIAL_LINK("Its links go to an official site."),
        REPORTED_SENDER("You reported a text from this sender."),
        BLOCKED_NUMBER("The sender is in your block list."),
        BLOCKED_PREFIX("The sender is in a number range you block."),
        KEYWORD("It contains one of your blocked phrases."),
        SCAM_PATTERN("It matches a known scam pattern."),
        POLITICAL("It looks like political fundraising."),
        EMAIL_SENDER("It was sent from an email address."),
    }

    fun normalize(sender: String): String {
        Numbers.phoneNumber(sender)?.let { return "+$it" }
        return sender.trim().lowercase()
    }

    fun classify(sender: String?, body: String?, settings: MessageFilterSettings, lists: MessageFilterLists): Verdict {
        val rawSender = sender ?: ""
        val text = (body ?: "").lowercase()
        val number = Numbers.phoneNumber(rawSender)

        if (number != null && number in lists.allowed) return Verdict.Allow(Reason.ALWAYS_ALLOW)
        val normalized = normalize(rawSender)
        if (normalized.isNotEmpty() && normalized != "unknown" && normalized in lists.reportedSenders) return Verdict.Junk(Reason.REPORTED_SENDER)
        if (number != null) {
            if (number in lists.blocked) return Verdict.Junk(Reason.BLOCKED_NUMBER)
            if (BlockedPrefixes.prefixOf(number) in BlockedPrefixes.active(lists.prefixes)) return Verdict.Junk(Reason.BLOCKED_PREFIX)
        }
        if (settings.keywords.any { text.contains(it) }) return Verdict.Junk(Reason.KEYWORD)
        if (settings.emailSenders && rawSender.contains("@")) return Verdict.Junk(Reason.EMAIL_SENDER)

        val hosts = LinkDetector.hosts(body ?: "")
        // Losing a sign-in code is worse than seeing a spam text.
        if (hosts.isEmpty() && isVerificationCode(text)) return Verdict.Allow(Reason.VERIFICATION_CODE)
        if (settings.political && isPolitical(text, hosts)) return Verdict.Junk(Reason.POLITICAL)
        if (!settings.scamPatterns || (hosts.isEmpty() && !asksToReplyForLink(text))) return Verdict.Allow(Reason.NO_MATCH)
        if (hosts.isNotEmpty() && hosts.all(::isOfficial)) return Verdict.Allow(Reason.OFFICIAL_LINK)

        val lure = lures.any { text.contains(it) }
        val pressure = pressures.any { text.contains(it) }
        val badLink = hosts.any(::isSuspicious)
        val suspectedSender = number?.let { it in lists.suspected } ?: false
        if ((lure && badLink) || (lure && pressure && (suspectedSender || asksToReplyForLink(text))) || (suspectedSender && badLink)) {
            return Verdict.Junk(Reason.SCAM_PATTERN)
        }
        return Verdict.Allow(Reason.NO_MATCH)
    }

    private val lures = listOf(
        "package", "parcel", "delivery", "usps", "fedex", "ups ", "dhl", "toll", "e-zpass", "ezpass", "sunpass", "fastrak",
        "unpaid", "account", "bank", "payment", "refund", "irs", "stimulus", "prize", "winner", "gift card", "crypto", "bitcoin",
        "invest", "loan", "warranty", "medicare", "social security", "netflix", "paypal", "apple id", "icloud", "amazon",
        "job offer", "remote job", "part-time", "recruit", "dmv", "traffic ticket", "fine ",
    )
    private val pressures = listOf(
        "immediately", "urgent", "within 12 hours", "within 24 hours", "within 48 hours", "suspended", "locked", "final notice",
        "last notice", "avoid", "late fee", "expire", "act now", "verify your", "confirm your", "update your", "on hold", "overdue",
        "penalt", "legal action", "unable to deliver", "reschedule",
    )
    private val shorteners = setOf(
        "bit.ly", "tinyurl.com", "t.ly", "is.gd", "cutt.ly", "rb.gy", "ow.ly", "shorturl.at", "rebrand.ly", "goo.su", "s.id", "tiny.cc",
    )
    private val riskyEndings = setOf(
        "top", "xyz", "vip", "icu", "cc", "click", "cyou", "sbs", "cfd", "win", "bond", "lol", "live", "shop", "buzz", "rest", "monster",
        "quest", "loan", "work", "fit", "pw", "tk", "ml", "ga", "cf", "gq", "ru", "cn",
    )

    /** Brands scammers imitate, with the sites that really belong to them. */
    private val brands = mapOf(
        "usps" to listOf("usps.com"), "fedex" to listOf("fedex.com"), "dhl" to listOf("dhl.com"), "amazon" to listOf("amazon.com", "amzn.to"),
        "paypal" to listOf("paypal.com"), "netflix" to listOf("netflix.com"), "icloud" to listOf("icloud.com", "apple.com"),
        "appleid" to listOf("apple.com"),
        "ezpass" to listOf("e-zpassny.com", "ezpassnj.com", "ezpassva.com", "ezpassoh.com", "ezpassmd.com"), "sunpass" to listOf("sunpass.com"),
        "wellsfargo" to listOf("wellsfargo.com"), "bankofamerica" to listOf("bankofamerica.com"), "coinbase" to listOf("coinbase.com"),
        "venmo" to listOf("venmo.com"), "zelle" to listOf("zellepay.com"), "walmart" to listOf("walmart.com"),
    )
    private val officialSites: Set<String> = brands.values.flatten().toSet() + setOf(
        "ups.com", "chase.com", "citi.com", "capitalone.com", "apple.com", "google.com", "microsoft.com", "costco.com", "target.com",
        "cvs.com", "walgreens.com", "verizon.com", "att.com", "t-mobile.com",
    )

    private fun belongs(host: String, site: String) = host == site || host.endsWith(".$site")

    fun isOfficial(host: String) =
        host.endsWith(".gov") || host.endsWith(".mil") || host.endsWith(".edu") || officialSites.any { belongs(host, it) }

    fun isSuspicious(host: String): Boolean {
        if (isOfficial(host)) return false
        if (host in shorteners || host.contains("xn--")) return true
        if (Regex("^\\d{1,3}(\\.\\d{1,3}){3}$").matches(host)) return true
        host.split('.').lastOrNull()?.let { if (it in riskyEndings) return true }
        val squeezed = host.replace("-", "")
        return brands.keys.any { squeezed.contains(it) }
    }

    private val code = Regex("\\b(\\d{4,8}|\\d{3}[- ]\\d{3})\\b")

    fun isVerificationCode(text: String) =
        code.containsMatchIn(text) && listOf("code", "otp", "passcode", "one-time", "verification", "2fa", "pin").any { text.contains(it) }

    private val replyY = Regex("reply\\s+[\"'“‘]?(y|1|yes)[\"'”’]?\\b")

    /** "Reply Y, then reopen the message to activate the link": the trick that gets past link blocking. */
    fun asksToReplyForLink(text: String) =
        replyY.containsMatchIn(text) && (text.contains("link") || text.contains("safari") || text.contains("reopen"))

    private fun isPolitical(text: String, hosts: List<String>): Boolean {
        if (hosts.any { belongs(it, "actblue.com") || belongs(it, "winred.com") }) return true
        val asks = listOf("chip in", "donate", "donation", "contribute", "pitch in", "match your gift").any { text.contains(it) }
        val campaign = listOf("campaign", "election", "ballot", "senate", "congress", "governor", "democrat", "republican", "maga", "voter")
            .any { text.contains(it) }
        return asks && campaign
    }
}
