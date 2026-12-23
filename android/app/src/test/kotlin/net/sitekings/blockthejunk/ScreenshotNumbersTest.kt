package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.ScreenshotNumbers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ScreenshotNumbersTest {
    @Test
    fun findsPlainTenDigitNumbers() {
        val found = ScreenshotNumbers.candidates("Missed call 8435550142 today")
        assertEquals(listOf("+18435550142"), found)
    }

    @Test
    fun findsFormattedNumbersFromARealCallLogLayout() {
        val text = """
            Today
            +1 (843) 555-0142   2:14 PM
            (470) 555-0199      Yesterday
            Unknown caller      Monday
        """.trimIndent()
        val found = ScreenshotNumbers.candidates(text)
        assertTrue("+18435550142" in found)
        assertTrue("+14705550199" in found)
        assertEquals(2, found.size)
    }

    @Test
    fun findsInternationalNumbers() {
        val found = ScreenshotNumbers.candidates("+44 20 7946 0958 missed")
        assertEquals(listOf("+442079460958"), found)
    }

    @Test
    fun ignoresShortRunsLikeCodesAndExtensions() {
        val found = ScreenshotNumbers.candidates("Code 123456 ext 4321")
        assertEquals(emptyList<String>(), found)
    }

    @Test
    fun deDuplicatesAndSortsLongestFirst() {
        // Numbers on separate lines are the real call-history layout; two numbers glued
        // onto one line with a single space cannot be told apart from one formatted number.
        val found = ScreenshotNumbers.candidates("+18435550142\n843-555-0142\n+442079460958")
        assertEquals(listOf("+442079460958", "+18435550142"), found)
    }

    @Test
    fun emptyTextGivesNothing() {
        assertEquals(emptyList<String>(), ScreenshotNumbers.candidates(""))
        assertEquals(emptyList<String>(), ScreenshotNumbers.candidates("no numbers here at all"))
    }
}