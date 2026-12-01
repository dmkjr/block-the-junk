package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.CommunitySettings
import net.sitekings.blockthejunk.core.Destination
import net.sitekings.blockthejunk.core.InstallIds
import net.sitekings.blockthejunk.core.Numbers
import net.sitekings.blockthejunk.data.Repository
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SettingsTest {
    @Test fun guidedDestinationsStartOnAndSharingRequiresOptIn() {
        var settings = CommunitySettings()
        assertTrue(Destination.entries.filter { it != Destination.COMMUNITY }.all { settings.isEnabled(it) })
        assertFalse(settings.communityEnabled)
        assertFalse(settings.shareUsage)
        assertFalse(settings.blockCommunityNumbers)
        assertTrue(settings.identifySuspectedSpam)
        // The new Android options are off until the user turns them on.
        assertFalse(settings.silenceSuspectedSpam)
        assertFalse(settings.blockHiddenNumbers)

        settings = settings.with(Destination.FTC, false).with(Destination.COMMUNITY, true).copy(shareUsage = true)
        val loaded = CommunitySettings.fromJson(JSONObject(settings.toJson().toString()))
        assertFalse(loaded.isEnabled(Destination.FTC))
        assertTrue(loaded.isEnabled(Destination.FCC))
        assertTrue(loaded.communityEnabled)
        assertTrue(loaded.shareUsage)
        val legacy = CommunitySettings.fromJson(JSONObject("""{"shareUsage":true}"""))
        assertFalse(legacy.shareUsage)
        assertFalse(legacy.communityEnabled)
    }

    @Test fun legacyProtectionPreferencesKeepTheirPreviousDefaults() {
        val legacy = CommunitySettings.fromJson(JSONObject("{}"))
        assertTrue(legacy.blockCommunityNumbers)
        assertFalse(legacy.identifySuspectedSpam)
        assertTrue(legacy.personallyBlockedCallNumbers.isEmpty())
        assertTrue(legacy.blockedPrefixes.isEmpty())
    }

    @Test fun personalBlocksPersistAndAlwaysAllowOverridesThem() {
        val number = 18435550181L
        val repo = Repository.forTesting()
        repo.updateSettings { it.copy(personallyBlockedCallNumbers = setOf(number), allowedCallNumbers = setOf(number)) }
        val loaded = repo.settings()
        assertEquals(setOf(number), loaded.personallyBlockedCallNumbers)
        val lists = Numbers.screening(loaded.personallyBlockedCallNumbers, emptyList(), listOf(number), loaded.allowedCallNumbers)
        assertTrue(lists.blocked.isEmpty())
        assertTrue(lists.identified.isEmpty())
    }

    @Test fun installIdIsCreatedOnlyWhenNeededAndIsAV4Uuid() {
        val repo = Repository.forTesting()
        assertNull(repo.existingInstallId())
        repo.settings(); repo.vault(); repo.addReport("8435550100", "call", "", "app")
        assertNull("Saving a report locally never makes an ID", repo.existingInstallId())

        val first = repo.installId()
        assertTrue(InstallIds.isValid(first))
        assertEquals(first, first.lowercase())
        assertEquals('4', first[14])
        assertEquals(first, repo.installId())
        val reset = repo.regenerateInstallId()
        assertNotEquals(first, reset)
        repo.clearInstallId()
        assertNull(repo.existingInstallId())
    }

    @Test fun reportingIdAndPresenceTokenAreSeparate() {
        val repo = Repository.forTesting()
        val reporting = repo.installId()
        val presence = repo.installId(Repository.PRESENCE_ID)
        assertNotEquals(reporting, presence)
        repo.clearInstallId(Repository.PRESENCE_ID)
        assertNull(repo.existingInstallId(Repository.PRESENCE_ID))
        assertEquals(reporting, repo.installId())
    }

    @Test fun corruptOrVersion1UuidsAreRejected() {
        assertFalse(InstallIds.isValid("not-a-uuid"))
        assertFalse(InstallIds.isValid("6F9619FF-8B86-D011-B42D-00C04FC964FF"))
        assertFalse(InstallIds.isValid("1-1-1-1-1"))
    }

    @Test fun eraseEverythingForgetsAllData() {
        val repo = Repository.forTesting()
        repo.addReport("8435550100", "call", "", "app")
        repo.installId()
        repo.setupDone = true
        repo.updateSettings { it.copy(shareUsage = true) }
        repo.eraseAll()
        assertTrue(repo.vault().reports.isEmpty())
        assertNull(repo.existingInstallId())
        assertFalse(repo.setupDone)
        assertFalse(repo.settings().shareUsage)
    }
}
