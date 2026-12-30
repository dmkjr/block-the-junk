package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.BackupException
import net.sitekings.blockthejunk.core.CommunityNotSharedReason
import net.sitekings.blockthejunk.core.CommunityStatus
import net.sitekings.blockthejunk.core.EvidenceCsv
import net.sitekings.blockthejunk.core.JunkReport
import net.sitekings.blockthejunk.core.ListBackup
import net.sitekings.blockthejunk.core.Vault
import net.sitekings.blockthejunk.core.Profile
import net.sitekings.blockthejunk.data.Repository
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

class BackupTest {
    @Test fun backupRoundTripLeavesTheProfileOutAndDropsSharedState() {
        val repo = Repository.forTesting()
        repo.saveProfile(Profile(first = "Jamie", street = "1 Main"))
        val saved = repo.addReport("8435550100", "call", "n", "app")
        repo.modifyReport(saved.id) { it.copy(community = CommunityStatus.SHARED, remoteId = 9) }
        repo.updateSettings { it.copy(personallyBlockedCallNumbers = setOf(18435550101L), blockedPrefixes = setOf(1843555L)) }
        repo.saveFilterSettings(repo.filterSettings().addKeyword("solar")!!)

        val text = repo.backup().toJson()
        assertFalse(text.contains("profile"))
        assertFalse(text.contains("Jamie"))
        val backup = ListBackup.decode(text)
        assertEquals(CommunityStatus.NOT_SHARED, backup.reports.first().community)
        assertNull(backup.reports.first().remoteId)
        assertEquals(CommunityNotSharedReason.PREVIOUSLY_SHARED, backup.reports.first().communityNotSharedReason)
        assertFalse(backup.reports.first().canReviewForSharing)

        val fresh = Repository.forTesting()
        assertEquals(1, fresh.restore(backup))
        assertEquals(0, fresh.restore(backup))
        assertEquals(setOf(18435550101L), fresh.settings().personallyBlockedCallNumbers)
        assertEquals(setOf(1843555L), fresh.settings().blockedPrefixes)
        assertEquals(listOf("solar"), fresh.filterSettings().keywords)
        assertThrows(BackupException::class.java) { ListBackup.decode("[]") }
        assertThrows(BackupException::class.java) { ListBackup.decode("not json") }
    }

    @Test fun backupDoesNotRestoreConsentToSubmitPendingReports() {
        val source = Repository.forTesting()
        source.setCommunitySharing(true)
        val original = source.addReport("8435550100", "call", "", "app")
        assertEquals(CommunityStatus.WAITING, original.community)

        val restored = Repository.forTesting()
        restored.setCommunitySharing(true)
        restored.restore(ListBackup.decode(source.backup().toJson()))
        assertTrue(restored.queue().isEmpty())
        assertEquals(CommunityNotSharedReason.RESTORED, restored.report(original.id)?.communityNotSharedReason)
        assertTrue(restored.shareEarlierReport(original.id))
    }

    @Test fun jsonUsesTheSameShapeAsTheIPhoneBackup() {
        val created = Instant.parse("2026-11-30T15:00:00Z")
        val r = JunkReport(id = "6F9619FF-8B86-4011-B42D-00C04FC964FF", createdAt = created, kind = "call", address = "+18435550100", destinationsReportedFiled = listOf("fcc"))
        val o = JSONObject(ListBackup(reports = listOf(r), blockedNumbers = listOf(18435550101L), allowedNumbers = emptyList(), blockedPrefixes = listOf(1843555L), keywords = listOf("x")).toJson())
        assertEquals(1, o.getInt("format"))
        val first = o.getJSONArray("reports").getJSONObject(0)
        assertEquals("2026-11-30T15:00:00Z", first.getString("createdAt"))
        assertEquals("notShared", first.getString("community"))
        assertEquals("fcc", first.getJSONArray("destinationsReportedFiled").getString(0))
        assertFalse(first.has("remoteID"))
        assertEquals(setOf("blockedNumbers", "allowedNumbers", "blockedPrefixes", "keywords", "reports", "format"), o.keys().asSequence().toSet())
        // An iPhone-written backup reads back, including fields Android doesn't use.
        val iphone = """{"format":1,"blockedNumbers":[1],"allowedNumbers":[],"blockedPrefixes":[],"keywords":[],
            "reports":[{"id":"A","createdAt":"2026-11-30T15:00:00Z","kind":"text","address":"77260","body":"b","note":"","status":"new",
            "confirmation":"","source":"share","community":"shared","remoteID":5,"destinationsSent":["fcc"],"hiddenFromLog":true}]}"""
        val restored = ListBackup.decode(iphone).reports.single()
        assertEquals(CommunityStatus.NOT_SHARED, restored.community)
        assertTrue(restored.hiddenFromLog)
        assertEquals(listOf("fcc"), restored.destinationsSent)
    }

    @Test fun hiddenFiledEvidenceSurvivesVaultRoundTrip() {
        val draft = report("call")
        assertFalse(draft.retainsSubmission)
        val filed = report("call").copy(destinationsSent = listOf("fcc"), hiddenFromLog = true)
        val restored = Vault.fromJson(JSONObject(Vault(reports = listOf(draft, filed)).toJson().toString()))
        assertEquals(listOf(draft.id), restored.visibleReports.map { it.id })
        assertTrue(restored.reports.last().retainsSubmission)
    }

    @Test fun removalDeletesUnsubmittedAndHidesSubmittedEvidence() {
        val repo = Repository.forTesting()
        val plain = repo.addReport("8435550100", "call", "", "app")
        val filed = repo.addReport("8435550101", "call", "", "app")
        repo.modifyReport(filed.id) { it.copy(destinationsReportedFiled = listOf("fcc")) }
        assertTrue(repo.removeFromLog(plain.id))
        assertFalse(repo.removeFromLog(filed.id))
        assertNull(repo.report(plain.id))
        assertTrue(repo.report(filed.id)!!.hiddenFromLog)
        assertEquals(0, repo.vault().visibleReports.size)
        assertNotNull(repo.vault().reports.single())
    }

    @Test fun csvNeutralizesFormulasAndQuotes() {
        assertEquals("\"'=HYPERLINK(\"\"x\"\")\"", EvidenceCsv.field("=HYPERLINK(\"x\")"))
        assertEquals("\"a,b\nc\"", EvidenceCsv.field("a,b\nc"))
        assertEquals("\"'+18435550100\"", EvidenceCsv.field("+18435550100"))
        assertEquals("\"'@cmd\"", EvidenceCsv.field("@cmd"))
        assertEquals("\"'-1\"", EvidenceCsv.field("-1"))
        val csv = EvidenceCsv.make(listOf(report("call", "=1+1", "x")))
        assertTrue(csv.startsWith("received,type,sender,message,notes,filed_with\r\n"))
        assertTrue(csv.contains("\"'=1+1\""))
        assertTrue(csv.endsWith("\r\n"))
    }
}
