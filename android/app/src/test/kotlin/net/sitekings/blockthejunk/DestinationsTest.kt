package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.CommunitySettings
import net.sitekings.blockthejunk.core.ComplaintText
import net.sitekings.blockthejunk.core.Destination
import net.sitekings.blockthejunk.core.Destination.Action
import net.sitekings.blockthejunk.core.Intake
import net.sitekings.blockthejunk.core.LinkDetector
import net.sitekings.blockthejunk.core.Profile
import net.sitekings.blockthejunk.core.StateComplaintRoute
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.ZoneId
import java.util.Locale

class DestinationsTest {
    private fun applicable(report: net.sitekings.blockthejunk.core.JunkReport) = Destination.entries.filter { it.appliesTo(report) }

    @Test fun applicabilityPerKind() {
        val call = report("call", body = "Car warranty")
        val plainText = report("text", body = "Your prize is waiting, reply YES")
        val linkText = report("text", body = "USPS: update your address at https://bad.example/track")
        val email = report("email", body = "Verify your account")
        assertEquals(listOf(Destination.COMMUNITY, Destination.FCC, Destination.FTC, Destination.STATE_AG), applicable(call))
        assertEquals(listOf(Destination.COMMUNITY, Destination.FCC, Destination.FTC, Destination.CARRIER_7726, Destination.STATE_AG), applicable(plainText))
        assertEquals(
            listOf(Destination.COMMUNITY, Destination.FCC, Destination.FTC, Destination.CARRIER_7726, Destination.APWG, Destination.STATE_AG),
            applicable(linkText),
        )
        assertEquals(listOf(Destination.COMMUNITY, Destination.FTC, Destination.APWG), applicable(email))
    }

    @Test fun guidedListHonorsTogglesTextCapabilityAndSkipsAutomatic() {
        val settings = CommunitySettings().with(Destination.FCC, false)
        val text = report("text", body = "Click https://bad.example now")
        assertEquals(
            listOf(Destination.FTC, Destination.CARRIER_7726, Destination.APWG, Destination.STATE_AG),
            Destination.guided(text, settings, canSendText = true),
        )
        assertFalse(Destination.guided(text, settings, canSendText = false).contains(Destination.CARRIER_7726))
        assertFalse(Destination.visible(false).contains(Destination.CARRIER_7726))
    }

    @Test fun actionsPointAtTheRightPlaces() {
        assertEquals(Action.Email("reportphishing@apwg.org"), Destination.APWG.action(report("email")))
        assertEquals(Action.Open("https://apwg.org/sms"), Destination.APWG.action(report("text", body = "https://x.example")))
        assertEquals(Action.TextMessage("7726"), Destination.CARRIER_7726.action(report("text")))
        assertEquals(Action.Automatic, Destination.COMMUNITY.action(report("call")))
        assertEquals(Action.FccForm, Destination.FCC.action(report("call")))
        assertTrue(Destination.FCC_URL.startsWith("https://consumercomplaints.fcc.gov/"))
        assertTrue(Destination.FTC_UNWANTED_CALL_URL.startsWith("https://www.donotcall.gov/"))
        assertTrue(Destination.FTC_FRAUD_URL.startsWith("https://reportfraud.ftc.gov/"))
    }

    @Test fun carrierFollowUpCopiesOnlyTheSender() {
        assertEquals("+18435550182", Destination.carrierSender(report("text", "(843) 555-0182", "Call 800-555-0100 for details.")))
        assertEquals("12345", Destination.carrierSender(report("text", "12345")))
        assertNull(Destination.carrierSender(report("text", "unknown")))
        assertNull(Destination.carrierSender(report("call", "+18435550182")))
    }

    @Test fun stateComplaintRoutesUseSavedJurisdictionAndFallBackToDirectory() {
        assertEquals("South Carolina", StateComplaintRoute("sc").name)
        assertTrue(StateComplaintRoute("South Carolina").requiresSouthCarolinaAccount)
        assertEquals("https://ncdoj.gov/report-robocalls/", StateComplaintRoute("NC").url)
        assertEquals(StateComplaintRoute.DIRECTORY_URL, StateComplaintRoute("Atlantis").url)
        assertNull(StateComplaintRoute("").name)
        assertTrue(StateComplaintRoute("TX").url.startsWith("https://"))
    }

    @Test fun linkDetectorSeesLinksButNotNumbersOrEmail() {
        assertTrue(LinkDetector.containsLink("go to https://bad.example/x now"))
        assertTrue(LinkDetector.containsLink("pay at usps-fix.top today"))
        assertFalse(LinkDetector.containsLink("call 843-555-0100"))
        assertFalse(LinkDetector.containsLink("mail me at a@b.com"))
        assertEquals(listOf("usps.com", "usps-fix.top"), LinkDetector.hosts("see https://www.usps.com, or https://usps-fix.top/a."))
    }

    @Test fun complaintIncludesProfileAndEvidenceWithoutAttesting() {
        val profile = Profile("Jamie", "Reporter", "1 Main", "Charleston", "SC", "29401", "8435550142", "j@example.com")
        val text = ComplaintText.packet(
            report("call", "+14705550145", "Car warranty \"now\""), profile, 3, zone = ZoneId.of("UTC"), locale = Locale.US,
        )
        assertTrue(text.contains("Complainant: Jamie Reporter"))
        assertTrue(text.contains("Sender / originating number or address: +14705550145"))
        assertTrue(text.contains("Reports from this sender in my log: 3"))
        assertTrue(text.contains("\"Car warranty 'now'\""))
        assertTrue(text.contains("consumercomplaints.fcc.gov"))
        assertFalse(text.contains("I attest"))
        val blank = ComplaintText.packet(report("text", "x"), Profile(), 1, footer = emptyList())
        assertTrue(blank.contains("[your name]"))
        assertFalse(blank.contains("consumercomplaints"))
    }
}

class IntakeTest {
    @Test fun parsesPhoneNumberAndPreservesEvidence() {
        val raw = "Call from (843) 555-0199 about a fake warranty"
        val result = Intake.parse(raw, "call")
        assertEquals("call", result.kind)
        assertEquals("+18435550199", result.address)
        assertEquals(raw, result.text)
    }

    @Test fun parsesEmailWhenPastedIntoCallReport() {
        val result = Intake.parse("Prize notice from spammer@example.com", "call")
        assertEquals("email", result.kind)
        assertEquals("spammer@example.com", result.address)
    }

    @Test fun detectsKindAndShortCodes() {
        assertEquals("call", Intake.parse("+1 843 555 0199").kind)
        assertEquals("text", Intake.parse("Your parcel is held, call 843 555 0199 to reschedule delivery now").kind)
        val code = Intake.parse("77260")
        assertEquals("text", code.kind)
        assertEquals("77260", code.address)
        assertEquals("unknown", Intake.parse("nothing useful here").address)
        assertEquals("evil.example", Intake.parse("visit https://evil.example/pay").address)
    }

    @Test fun callerFromTitleOnlyTrustsAnUnambiguousNumber() {
        assertEquals("+14705550145", Intake.callerFromTitle("+1 (470) 555-0145.m4a".removeSuffix(".m4a")))
        assertEquals("+14705550145", Intake.callerFromTitle("Voicemail from +1 (470) 555-0145"))
        assertNull(Intake.callerFromTitle("2026-11-25"))
        assertNull(Intake.callerFromTitle("Please call me at 470-555-0145"))
    }
}
