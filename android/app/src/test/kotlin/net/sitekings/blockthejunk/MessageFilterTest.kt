package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.MessageFilter
import net.sitekings.blockthejunk.core.MessageFilter.Reason
import net.sitekings.blockthejunk.core.MessageFilter.Verdict
import net.sitekings.blockthejunk.core.MessageFilter.isJunk
import net.sitekings.blockthejunk.core.MessageFilterLists
import net.sitekings.blockthejunk.core.MessageFilterSettings
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MessageFilterTest {
    private fun verdict(
        body: String, sender: String? = "+18435550100", settings: MessageFilterSettings = MessageFilterSettings(), lists: MessageFilterLists = MessageFilterLists(),
    ) = MessageFilter.classify(sender, body, settings, lists)

    @Test fun catchesCommonScams() {
        for (text in listOf(
            "USPS: Your package is on hold due to an incomplete address. Update: https://usps-redelivery.help/track",
            "E-ZPass: You have an unpaid toll. Pay to avoid a late fee: https://ezpass-pay.top/i",
            "Your Wells Fargo account is locked. Verify at http://wellsfargo-secure.com",
            "Your Netflix payment failed, update now: https://bit.ly/3xYz",
            "Unpaid toll: pay immediately. Please reply Y, then reopen the message to activate the link, or copy it to Safari.",
        )) assertEquals(text, Verdict.Junk(Reason.SCAM_PATTERN), verdict(text))
    }

    @Test fun leavesRealTextsAlone() {
        for (text in listOf(
            "Hey, are we still on for dinner at 7?",
            "Your verification code is 482913. Do not share it.",
            "USPS: your package 9400 was delivered. https://tools.usps.com/go/track",
            "Reminder: your dental appointment is tomorrow at 9. Reply C to confirm.",
            "Amazon: your delivery is 3 stops away. https://amazon.com/track",
            "Photos from the weekend: https://photos.example.com/album",
            "Duke Energy: your payment is due. https://www.duke-energy.com/pay",
            "Your pharmacy order is ready. Reply YES to confirm pickup.",
        )) assertFalse(text, verdict(text).isJunk)
    }

    @Test fun anOfficialLinkDoesNotExcuseABadOne() {
        assertTrue(verdict("USPS package on hold https://usps.com or https://usps-fix.top/a").isJunk)
        assertFalse(MessageFilter.isOfficial("usps.com.evil.top"))
        assertFalse(MessageFilter.isOfficial("notusps.com"))
    }

    @Test fun senderListsAndAlwaysAllow() {
        var lists = MessageFilterLists(blocked = setOf(18435550100L))
        assertEquals(Verdict.Junk(Reason.BLOCKED_NUMBER), verdict("hi", lists = lists))
        lists = lists.copy(allowed = setOf(18435550100L))
        val settings = MessageFilterSettings().addKeyword("Hi")!!
        assertEquals(Verdict.Allow(Reason.ALWAYS_ALLOW), verdict("hi", settings = settings, lists = lists))
        assertEquals(Verdict.Junk(Reason.REPORTED_SENDER), verdict("x", sender = "77260", lists = MessageFilterLists(reportedSenders = setOf("77260"))))
        assertEquals(Verdict.Junk(Reason.BLOCKED_PREFIX), verdict("x", lists = MessageFilterLists(prefixes = setOf(1843555L))))
        assertFalse(verdict("x", sender = null, lists = MessageFilterLists(reportedSenders = setOf("", "unknown"))).isJunk)
        // A label alone never flags a text.
        assertFalse(verdict("hello", lists = MessageFilterLists(suspected = setOf(18435550100L))).isJunk)
    }

    @Test fun optionalRules() {
        val ask = "Chip in \$5 before the election deadline"
        assertFalse(verdict(ask).isJunk)
        var settings = MessageFilterSettings(political = true)
        assertEquals(Verdict.Junk(Reason.POLITICAL), verdict(ask, settings = settings))
        settings = settings.copy(emailSenders = true)
        assertEquals(Verdict.Junk(Reason.EMAIL_SENDER), verdict("x", sender = "a@b.example", settings = settings))
        settings = settings.copy(scamPatterns = false)
        assertFalse(verdict("USPS package on hold https://usps-fix.top/a", settings = settings).isJunk)
    }

    @Test fun keywordLimitsAndStorage() {
        var settings = MessageFilterSettings()
        assertNull(settings.addKeyword(" a "))
        settings = settings.addKeyword(" Solar ")!!
        assertNull(settings.addKeyword("solar"))
        val restored = MessageFilterSettings.fromJson(JSONObject(settings.toJson().toString()))
        assertEquals(listOf("solar"), restored.keywords)
        assertEquals(MessageFilterSettings(), MessageFilterSettings.fromJson(JSONObject("{}")))
        assertNotNull(settings)
    }
}
