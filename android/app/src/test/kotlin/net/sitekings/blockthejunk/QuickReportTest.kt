package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.QuickReport
import net.sitekings.blockthejunk.core.QuickRoute
import net.sitekings.blockthejunk.core.VCard
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class QuickReportTest {
    private fun card(vararg lines: String) = (listOf("BEGIN:VCARD", "VERSION:3.0", "FN:Junk Caller") + lines + "END:VCARD").joinToString("\r\n")

    @Test fun shortcutsRouteLikeTheIphoneIntents() {
        assertEquals(QuickRoute.Report(source = "shortcut"), QuickReport.shortcut(QuickReport.ACTION_LOG_JUNK))
        assertEquals(QuickRoute.Report(kind = "call", source = "shortcut"), QuickReport.shortcut(QuickReport.ACTION_LOG_CALL))
        assertEquals(QuickRoute.CheckText(), QuickReport.shortcut(QuickReport.ACTION_CHECK_TEXT))
        assertNull(QuickReport.shortcut("android.intent.action.MAIN"))
        assertNull(QuickReport.shortcut(null))
    }

    @Test fun mimeTypeChecks() {
        assertTrue(QuickReport.isVCard("text/x-vcard"))
        assertTrue(QuickReport.isVCard("text/vcard"))
        assertFalse(QuickReport.isVCard("text/plain"))
        assertTrue(QuickReport.isImage("image/png"))
        assertFalse(QuickReport.isImage(null))
    }

    @Test fun sharedTextIsCheckedUnlessBlank() {
        assertEquals(QuickRoute.CheckText("Your toll is due"), QuickReport.sharedText("Your toll is due"))
        assertNull(QuickReport.sharedText("   "))
        assertNull(QuickReport.sharedText(null))
        assertEquals(QuickReport.MAX_SHARED_TEXT, (QuickReport.sharedText("x".repeat(9000)) as QuickRoute.CheckText).text.length)
    }

    @Test fun vcardNumbersAreNormalizedAndDeduplicated() {
        val text = card(
            "TEL;TYPE=CELL:(843) 555-0142",
            "item1.TEL;type=pref:+1 843-555-0142",
            "TEL;VALUE=uri;TYPE=work:tel:+1-470-555-0199",
        )
        assertEquals(listOf("+18435550142", "+14705550199"), VCard.phoneNumbers(text))
    }

    @Test fun vcardFoldedLinesAndShortNumbers() {
        assertEquals(listOf("+18435550142"), VCard.phoneNumbers("BEGIN:VCARD\nTEL;TYPE=CELL:+1843\n 5550142\nTEL:911\nTEL:12345\nEND:VCARD"))
        assertTrue(VCard.phoneNumbers("NOTE:call me at 8435550142\nEMAIL:tel@example.com").isEmpty())
        assertTrue(VCard.phoneNumbers("garbage \u0000 :::").isEmpty())
        assertTrue(VCard.phoneNumbers("").isEmpty())
    }

    @Test fun sharedContactRoutesByNumberCount() {
        assertEquals(
            QuickRoute.Report(prefill = "+18435550142", kind = "call", source = "share"),
            QuickReport.sharedContact(listOf(card("TEL:8435550142")), "none"),
        )
        assertEquals(
            QuickRoute.PickNumber(listOf("+18435550142", "+14705550199")),
            QuickReport.sharedContact(listOf(card("TEL:8435550142", "TEL:4705550199"), card("TEL:843-555-0142")), "none"),
        )
        assertEquals(
            QuickRoute.Report(kind = "call", source = "share", hint = "none"),
            QuickReport.sharedContact(listOf(card("EMAIL:a@b.co")), "none"),
        )
    }

    @Test fun sharedImageOpensTheCallFormWithAnExplanation() {
        assertEquals(QuickRoute.Report(kind = "call", source = "share", hint = "type it"), QuickReport.sharedImage("type it"))
    }
}
