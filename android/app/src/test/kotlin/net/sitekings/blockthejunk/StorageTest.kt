package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.Destination
import net.sitekings.blockthejunk.data.AesGcmBox
import net.sitekings.blockthejunk.data.FileStore
import net.sitekings.blockthejunk.data.Repository
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import javax.crypto.KeyGenerator

class StorageTest {
    @get:Rule val folder = TemporaryFolder()

    private val key = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()

    @Test fun filingConfirmationRecordsOnlyNewTransitions() {
        val repo = Repository(FileStore(folder.newFolder()), FileStore(folder.newFolder()))
        val id = repo.addReport("+18435550100", "call", "", "test").id
        val fcc = Destination.FCC
        repo.modifyReport(id) { it.copy(destinationsAwaitingReceipt = listOf(fcc.raw)) }

        assertFalse(repo.setFilingConfirmation("missing", fcc, filed = true))
        assertTrue(repo.setFilingConfirmation(id, fcc, filed = true))
        assertFalse(repo.setFilingConfirmation(id, fcc, filed = true))
        assertEquals(listOf(fcc.raw), repo.report(id)!!.destinationsReportedFiled)
        assertTrue(repo.report(id)!!.destinationsAwaitingReceipt.isEmpty())

        assertFalse(repo.setFilingConfirmation(id, fcc, filed = false))
        assertTrue(repo.report(id)!!.destinationsReportedFiled.isEmpty())
        assertEquals(listOf(fcc.raw), repo.report(id)!!.destinationsAwaitingReceipt)
        assertTrue(repo.setFilingConfirmation(id, fcc, filed = true))

        repo.modifyReport(id) { it.copy(destinationsSent = listOf(Destination.FTC.raw)) }
        assertFalse(repo.setFilingConfirmation(id, Destination.FTC, filed = true))
        assertEquals(listOf(fcc.raw), repo.report(id)!!.destinationsReportedFiled)
    }

    @Test fun sealedDataRoundTripsAndIsNotReadableOnDisk() {
        val box = AesGcmBox { key }
        val plain = "Jamie Reporter, 1 Main St".toByteArray()
        val sealed = box.seal(plain)
        assertFalse(String(sealed).contains("Jamie"))
        assertArrayEquals(plain, box.open(sealed))
        assertNotEquals("A new IV every time", sealed.toList(), box.seal(plain).toList())
    }

    @Test fun tamperedOrForeignDataIsRejected() {
        val box = AesGcmBox { key }
        val sealed = box.seal("secret".toByteArray())
        sealed[sealed.size - 1] = (sealed[sealed.size - 1] + 1).toByte()
        assertNull(box.open(sealed))
        assertNull(box.open(ByteArray(3)))
        val other = AesGcmBox { KeyGenerator.getInstance("AES").apply { init(256) }.generateKey() }
        assertNull(other.open(box.seal("secret".toByteArray())))
    }

    @Test fun repositoryPersistsEncryptedAcrossInstances() {
        val dir = folder.newFolder()
        fun open() = Repository(FileStore(java.io.File(dir, "secure"), AesGcmBox { key }), FileStore(java.io.File(dir, "public")))
        val saved = open().addReport("(843) 555-0199", "call", "n", "app")
        open().saveProfile(net.sitekings.blockthejunk.core.Profile(first = "Jamie", last = "Reporter"))
        val again = open()
        assertEquals(saved.id, again.vault().reports.single().id)
        assertEquals("Jamie Reporter", again.vault().profile.name)
        val raw = java.io.File(dir, "secure").listFiles()!!.joinToString("") { String(it.readBytes(), Charsets.ISO_8859_1) }
        assertFalse(raw.contains("Jamie"))
        assertFalse(raw.contains("555-0199"))
        assertTrue(java.io.File(dir, "secure").listFiles()!!.isNotEmpty())
    }

    @Test fun lostKeyMeansEmptyDataNotACrash() {
        val dir = folder.newFolder()
        Repository(FileStore(dir, AesGcmBox { key }), FileStore(folder.newFolder())).addReport("8435550100", "call", "", "app")
        val wrong = Repository(FileStore(dir, AesGcmBox { KeyGenerator.getInstance("AES").apply { init(256) }.generateKey() }), FileStore(folder.newFolder()))
        assertTrue(wrong.vault().reports.isEmpty())
        assertFalse(wrong.settings().shareUsage)
    }

    @Test fun callHistoryIsCappedAndClearable() {
        val repo = Repository.forTesting()
        repeat(250) { i -> repo.appendCall(net.sitekings.blockthejunk.core.ScreenedCall(java.time.Instant.ofEpochSecond(1_800_000_000L + i), "+18435550100", "Blocked", "x")) }
        assertEquals(200, repo.callHistory().size)
        assertEquals(1_800_000_249L, repo.callHistory().first().at.epochSecond)
        repo.clearCallHistory()
        assertTrue(repo.callHistory().isEmpty())
        repo.updateSettings { it.copy(keepCallHistory = false) }
        repo.appendCall(net.sitekings.blockthejunk.core.ScreenedCall(java.time.Instant.now(), "", "Blocked", "x"))
        assertTrue(repo.callHistory().isEmpty())
    }

    @Test
    fun savingOverUnreadableDataKeepsTheOriginal() {
        val dir = java.nio.file.Files.createTempDirectory("btj").toFile()
        val box = object : net.sitekings.blockthejunk.data.Box {
            override fun seal(plain: ByteArray) = byteArrayOf(1) + plain
            override fun open(sealed: ByteArray) = if (sealed.firstOrNull() == 1.toByte()) sealed.drop(1).toByteArray() else null
        }
        val store = net.sitekings.blockthejunk.data.FileStore(dir, box)
        val damaged = byteArrayOf(9, 9)
        java.io.File(dir, "settings").writeBytes(damaged)
        store.put("settings", "new".toByteArray())
        org.junit.Assert.assertArrayEquals("new".toByteArray(), store.get("settings"))
        org.junit.Assert.assertArrayEquals(damaged, java.io.File(dir, "settings.unreadable").readBytes())
        store.put("settings", "newer".toByteArray())
        org.junit.Assert.assertArrayEquals(damaged, java.io.File(dir, "settings.unreadable").readBytes())
        store.put("settings", null)
        org.junit.Assert.assertEquals(0, dir.listFiles()!!.size)
    }

    @Test
    fun restoreIgnoresRangesThatCouldNotBeEntered() {
        val repo = net.sitekings.blockthejunk.data.Repository.forTesting()
        repo.restore(net.sitekings.blockthejunk.core.ListBackup(reports = emptyList(), blockedNumbers = emptyList(), allowedNumbers = emptyList(), blockedPrefixes = listOf(1843555L, 1800555L, 7L), keywords = emptyList()))
        org.junit.Assert.assertEquals(setOf(1843555L), repo.settings().blockedPrefixes)
    }
}
