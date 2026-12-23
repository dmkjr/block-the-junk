package net.sitekings.blockthejunk.core

/**
 * Finds candidate caller numbers in text recognized from a screenshot of a call history.
 * Pure string work with no Android or network dependency so it is unit-testable.
 *
 * The rules mirror [Numbers.phoneNumber]: a real caller ID has 10 digits (US, gets a +1)
 * or 11-15 digits with a leading +. Shorter digit runs (6-digit verification codes,
 * extension numbers) are ignored so a screenshot full of one-time codes cannot be
 * mistaken for a call list.
 */
object ScreenshotNumbers {
    /**
     * A run of phone-shaped characters: digits with the separators a phone list uses.
     * The `{2,14}` bound keeps the run short enough that a stray word glued to a number
     * cannot stretch it past the 15-digit limit.
     */
    private val phoneRun = Regex("[+]?[0-9][0-9 ().\\-]{2,14}[0-9]")

    /** Every phone-shaped run in [text], normalized, de-duplicated, longest first. */
    fun candidates(text: String): List<String> {
        val seen = LinkedHashSet<String>()
        for (match in phoneRun.findAll(text)) {
            Numbers.phoneNumber(match.value)?.let { seen += "+$it" }
        }
        return seen.sortedByDescending { it.length }
    }
}