package net.sitekings.blockthejunk.core

/** What a launcher shortcut or a share asks the app to open. Pure, so the routing is unit-tested without Android. */
sealed interface QuickRoute {
    /** The report form, optionally filled in. [hint] explains something to the user above the form. */
    data class Report(val prefill: String = "", val kind: String = "auto", val source: String = "app", val hint: String? = null) : QuickRoute

    /** A shared contact card held several numbers; the user picks the one that called. */
    data class PickNumber(val numbers: List<String>) : QuickRoute

    data class CheckText(val text: String = "") : QuickRoute
}

object QuickReport {
    private const val PREFIX = "net.sitekings.blockthejunk.action."

    /** Launcher shortcuts, mirroring the iPhone App Intents (Log junk, Log a junk call). */
    const val ACTION_LOG_JUNK = PREFIX + "LOG_JUNK"
    const val ACTION_LOG_CALL = PREFIX + "LOG_CALL"
    const val ACTION_CHECK_TEXT = PREFIX + "CHECK_TEXT"

    const val MAX_SHARED_TEXT = 8000

    fun shortcut(action: String?): QuickRoute? = when (action) {
        ACTION_LOG_JUNK -> QuickRoute.Report(source = "shortcut")
        ACTION_LOG_CALL -> QuickRoute.Report(kind = "call", source = "shortcut")
        ACTION_CHECK_TEXT -> QuickRoute.CheckText()
        else -> null
    }

    fun isVCard(mimeType: String?): Boolean = mimeType?.lowercase()?.let { it == "text/x-vcard" || it == "text/vcard" } == true

    fun isImage(mimeType: String?): Boolean = mimeType?.lowercase()?.startsWith("image/") == true

    /** Plain shared text is checked as a message, as before. Blank shares open nothing. */
    fun sharedText(text: String?): QuickRoute? =
        text.orEmpty().take(MAX_SHARED_TEXT).takeIf { it.isNotBlank() }?.let { QuickRoute.CheckText(it) }

    /** One number starts a report; several ask which one called; none explains and leaves the form for typing. */
    fun sharedContact(vcards: List<String>, noNumberHint: String): QuickRoute {
        val numbers = vcards.flatMap { VCard.phoneNumbers(it) }.distinct()
        return when (numbers.size) {
            0 -> QuickRoute.Report(kind = "call", source = "share", hint = noNumberHint)
            1 -> QuickRoute.Report(prefill = numbers.single(), kind = "call", source = "share")
            else -> QuickRoute.PickNumber(numbers)
        }
    }

    /**
     * A shared screenshot. The iPhone app reads the caller from it with Apple's on-device text recognition. Android has no
     * equivalent that works without Google services or a proprietary library, so the image is not read or kept: the report form
     * opens for a call and says so.
     */
    fun sharedImage(hint: String) = QuickRoute.Report(kind = "call", source = "share", hint = hint)
}

/** Phone numbers out of a vCard (RFC 6350 and 2426 style). Never throws; garbage in gives an empty list. */
object VCard {
    const val MAX_CHARS = 2_000_000
    private const val MAX_NUMBERS = 25

    fun phoneNumbers(text: String): List<String> {
        val unfolded = text.take(MAX_CHARS).replace("\r\n", "\n").replace('\r', '\n').replace(Regex("\n[ \t]"), "")
        val seen = LinkedHashSet<String>()
        for (line in unfolded.lineSequence()) {
            val colon = line.indexOf(':')
            if (colon <= 0) continue
            // "item1.TEL;TYPE=CELL;VALUE=uri:tel:+1-843-555-0100": the property name is before the first ; or :, minus a group prefix.
            val name = line.substring(0, colon).substringBefore(';').substringAfterLast('.').trim()
            if (!name.equals("TEL", ignoreCase = true)) continue
            var value = line.substring(colon + 1).trim()
            if (value.startsWith("tel:", ignoreCase = true)) value = value.substring(4)
            value = value.substringBefore(';').trim()
            val number = Numbers.phoneNumber(value) ?: continue
            if (number < Numbers.MINIMUM_BLOCKABLE) continue
            seen += "+$number"
            if (seen.size >= MAX_NUMBERS) break
        }
        return seen.toList()
    }
}
