package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.Corroboration
import net.sitekings.blockthejunk.data.Repository
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CorroborationTest {
    @Test fun showsOnlyWhenMoreThanOneInstallationReported() {
        assertFalse(Corroboration(1, 1).isCorroborated)
        assertFalse(Corroboration(5, 1).isCorroborated)
        assertTrue(Corroboration(6, 3).isCorroborated)
        assertFalse("Fewer reports than reporters can't be right", Corroboration(2, 3).isCorroborated)
    }

    @Test fun summaryMatchesTheIphoneWording() {
        assertEquals(
            "The SiteKings Spam Database recorded 6 reports about this sender across 3 distinct app installations.",
            Corroboration(6, 3).summary,
        )
    }

    @Test fun repositoryKeepsAnswersAndEraseAllClearsThem() {
        val repo = Repository.forTesting()
        repo.saveCorroboration("+18435550100", Corroboration(6, 3))
        repo.saveCorroboration("+18435550100", Corroboration(7, 4))
        assertEquals(mapOf("+18435550100" to Corroboration(7, 4)), repo.corroboration())
        repo.eraseAll()
        assertTrue(repo.corroboration().isEmpty())
    }

    @Test fun garbledStorageReadsAsEmpty() {
        assertTrue(Corroboration.mapFromJson("not json").isEmpty())
        assertTrue(Corroboration.mapFromJson(null).isEmpty())
    }
}
