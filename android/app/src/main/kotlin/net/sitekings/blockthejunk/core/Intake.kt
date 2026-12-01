package net.sitekings.blockthejunk.core

import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale

object ServiceEndpoint {
    /** Public community service. HTTPS only; no accounts. */
    const val BASE_URL = "https://junk.sitekings.net"
    const val SOURCE = "https://github.com/dmkjr/block-the-junk"
    const val OPEN_DATA = "https://github.com/dmkjr/stop-the-junk-feed"
    const val SUPPORT = "https://sitekings.net/support/"
    const val PRIVACY_POLICY = "https://sitekings.net/privacy-policy/#report-the-junk"
}

object Intake {
    data class Parsed(val kind: String, val address: String, val text: String)

    private val email = Regex("[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}", RegexOption.IGNORE_CASE)
    private val shortCode = Regex("^\\d{5,6}$")
    private val phone = Regex("\\+?\\d[\\d\\s().-]{6,}\\d")
    private val url = Regex("https?://[^\\s/]+", RegexOption.IGNORE_CASE)

    fun parse(raw: String, hint: String = "auto"): Parsed {
        val text = raw.trim()
        var kind = hint.lowercase()
        var address = ""
        email.find(text)?.let {
            address = it.value
            if (kind == "auto" || kind == "text" || kind == "call") kind = "email"
        }
        if (address.isEmpty() && shortCode.containsMatchIn(text)) {
            address = text
            if (kind == "auto") kind = "text"
        }
        if (address.isEmpty()) {
            phone.find(text)?.let {
                address = cleanNumber(it.value)
                if (kind == "auto") {
                    val leftover = text.replace(it.value, "")
                    kind = if (leftover.count { c -> c.isLetterOrDigit() } <= 6) "call" else "text"
                }
            }
        }
        if (address.isEmpty()) {
            url.find(text)?.let {
                address = it.value.replace("https://", "", ignoreCase = true).replace("http://", "", ignoreCase = true)
                if (kind == "auto") kind = "text"
            }
        }
        if (address.isEmpty()) address = "unknown"
        if (kind == "auto") kind = if (address.contains("@")) "email" else "text"
        return Parsed(kind, address, text)
    }

    fun cleanNumber(raw: String): String {
        val digits = raw.filter { it.isDigit() || it == '+' }
        if (digits.startsWith("+1") && digits.length == 12) return digits
        if (digits.length == 11 && digits.startsWith("1")) return "+$digits"
        if (digits.length == 10) return "+1$digits"
        return digits
    }

    /** A number worth blocking found in a name like "Voicemail from +1 (470) 555-0145". Dates are never numbers. */
    fun callerFromTitle(title: String): String? {
        val numberText = title.trim()
            .replace(Regex("(?i)^(?:voicemail from\\s+|caller:\\s*|tel:\\s*)"), "")
            .replace(Regex("[\\u2010-\\u2015\\u2212]"), "-")
            .replace(Regex("[\\u00a0\\u202f]"), " ")
        if (Regex("^\\d{4}-\\d{2}-\\d{2}(?:\\D|$)").containsMatchIn(numberText)) return null
        val number = Numbers.phoneNumber(numberText) ?: return null
        return if (number >= Numbers.MINIMUM_BLOCKABLE) "+$number" else null
    }
}

object ComplaintText {
    val fccFooter = listOf(
        "File at ${Destination.FCC_URL}",
        "Issue: Unwanted calls/texts. Sub-issue: All other unwanted calls/texts.",
    )

    fun packet(
        report: JunkReport, profile: Profile, sameSender: Int, communitySummary: String? = null,
        footer: List<String> = fccFooter, zone: ZoneId = ZoneId.systemDefault(), locale: Locale = Locale.getDefault(),
    ): String {
        val kindWord = mapOf("call" to "phone call", "text" to "text message", "email" to "email")[report.kind] ?: report.kind
        val whenText = DateTimeFormatter.ofLocalizedDateTime(FormatStyle.LONG, FormatStyle.SHORT).withLocale(locale).withZone(zone)
            .format(report.createdAt)
        val body = if (report.body.length > 600) report.body.take(600) + " ..." else report.body
        val lines = mutableListOf(
            "UNWANTED COMMUNICATION COMPLAINT",
            "=".repeat(40),
            "Complainant: ${profile.name.ifEmpty { "[your name]" }}",
            "Address: ${profile.street.ifEmpty { "[street]" }}, ${profile.city.ifEmpty { "[city]" }}, ${profile.state} ${profile.zip}",
            "Phone: ${profile.phone.ifEmpty { "[phone]" }}   Email: ${profile.email.ifEmpty { "[email]" }}",
            "",
            "Date/time received: $whenText",
            "Type: unwanted $kindWord",
            "Sender / originating number or address: ${report.address}",
            "Reports from this sender in my log: $sameSender",
            "",
            "Description:",
            "On $whenText I logged an unwanted $kindWord from ${report.address}.",
        )
        if (communitySummary != null) lines += listOf("", communitySummary)
        if (body.isNotEmpty()) lines += listOf("", "Content as received:", "\"${body.replace("\"", "'")}\"")
        if (report.note.isNotEmpty()) lines += listOf("", "Additional information: ${report.note}")
        lines += listOf(
            "",
            "Requested action: add this sender to the record for enforcement under the Telephone Consumer Protection Act and the Truth in Caller ID Act.",
        )
        if (footer.isNotEmpty()) lines += listOf("") + footer
        return lines.joinToString("\n")
    }
}
