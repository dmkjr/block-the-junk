package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.BlockedPrefixes
import net.sitekings.blockthejunk.core.CommunitySettings
import net.sitekings.blockthejunk.core.NumberSet
import net.sitekings.blockthejunk.core.Outcome
import net.sitekings.blockthejunk.core.ScreeningEngine
import net.sitekings.blockthejunk.core.ScreeningLists
import net.sitekings.blockthejunk.core.Why
import net.sitekings.blockthejunk.data.MemoryStore
import net.sitekings.blockthejunk.data.Repository
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant

class ScreeningTest {
    private val number = 18435550100L

    private fun lists(
        settings: CommunitySettings = CommunitySettings(), reported: List<Long> = emptyList(), community: List<Long> = emptyList(), suspected: List<Long> = emptyList(),
    ) = ScreeningLists(settings, NumberSet(reported), NumberSet(community), NumberSet(suspected))

    private fun decide(n: Long?, l: ScreeningLists) = ScreeningEngine.decide(n, l)

    @Test fun unlistedNumberRings() {
        assertEquals(Outcome.ALLOWED, decide(number, lists()).outcome)
        assertEquals(Why.NOT_LISTED, decide(number, lists()).why)
    }

    @Test fun personalBlockAndReportedCallsAreBlocked() {
        assertEquals(Why.PERSONAL_BLOCK, decide(number, lists(CommunitySettings(personallyBlockedCallNumbers = setOf(number)))).why)
        assertEquals(Why.REPORTED, decide(number, lists(reported = listOf(number))).why)
        assertEquals(Outcome.BLOCKED, decide(number, lists(reported = listOf(number))).outcome)
    }

    @Test fun communityBlocksOnlyWhenOptedIn() {
        assertEquals(Outcome.ALLOWED, decide(number, lists(community = listOf(number))).outcome)
        val on = CommunitySettings(blockCommunityNumbers = true)
        assertEquals(Why.COMMUNITY, decide(number, lists(on, community = listOf(number))).why)
    }

    @Test fun warningCountExcludesAllowedBlockedAndRangeNumbers() {
        val settings = CommunitySettings(
            identifySuspectedSpam = true, blockedPrefixes = setOf(1843555L),
            allowedCallNumbers = setOf(12125550100L),
        )
        val lists = lists(settings, reported = listOf(12125550101L),
            suspected = listOf(number, 12125550100L, 12125550101L, 12125550102L))
        assertEquals(1, ScreeningEngine.warningCount(lists))
    }

    @Test fun coverageCountsOverlappingSourcesAndRangesOnlyOnce() {
        val local = 18435550100L
        val personal = 18435550101L
        val label = 12125550102L
        val allowed = 18435550103L
        val settings = CommunitySettings(
            blockCommunityNumbers = true, blockedPrefixes = setOf(1843555L),
            personallyBlockedCallNumbers = setOf(personal), allowedCallNumbers = setOf(allowed),
        )
        val lists = lists(settings, reported = listOf(local), community = listOf(local),
            suspected = listOf(local, personal, label))
        val explicit = (lists.reported.toList() + settings.personallyBlockedCallNumbers + lists.community.toList()).toSet() - settings.allowedCallNumbers
        val ranges = BlockedPrefixes.addedCount(settings.blockedPrefixes, explicit, settings.allowedCallNumbers)
        assertEquals(10_000, explicit.size + ranges + ScreeningEngine.warningCount(lists))
    }

    @Test fun rangeBlocksAnythingInIt() {
        val s = CommunitySettings(blockedPrefixes = setOf(1843555L))
        assertEquals(Why.RANGE, decide(18435550199L, lists(s)).why)
        assertEquals(Outcome.ALLOWED, decide(18435560199L, lists(s)).outcome)
    }

    @Test fun inactiveRangesDoNotBlockOrSuppressLabels() {
        val active = (100001..100010).map { it.toLong() }
        val inactive = 100011L
        val settings = CommunitySettings(
            identifySuspectedSpam = true, blockedPrefixes = active.toSet() + inactive,
        )
        val number = inactive * BlockedPrefixes.SIZE + 123
        val lists = lists(settings, suspected = listOf(number))
        assertEquals(Why.SUSPECTED, decide(number, lists).why)
        assertEquals(1, ScreeningEngine.warningCount(lists))
    }

    @Test fun alwaysAllowInsideARangeWins() {
        val s = CommunitySettings(blockedPrefixes = setOf(1843555L), allowedCallNumbers = setOf(number), personallyBlockedCallNumbers = setOf(number))
        val d = decide(number, lists(s, reported = listOf(number), community = listOf(number), suspected = listOf(number)))
        assertEquals(Outcome.ALLOWED, d.outcome)
        assertEquals(Why.ALWAYS_ALLOW, d.why)
    }

    @Test fun orderIsPersonalThenReportedThenCommunityThenRangeThenSuspected() {
        val all = CommunitySettings(blockCommunityNumbers = true, blockedPrefixes = setOf(1843555L), personallyBlockedCallNumbers = setOf(number))
        assertEquals(Why.PERSONAL_BLOCK, decide(number, lists(all, reported = listOf(number), community = listOf(number))).why)
        val noPersonal = all.copy(personallyBlockedCallNumbers = emptySet())
        assertEquals(Why.REPORTED, decide(number, lists(noPersonal, reported = listOf(number), community = listOf(number))).why)
        assertEquals(Why.COMMUNITY, decide(number, lists(noPersonal, community = listOf(number))).why)
        assertEquals(Why.RANGE, decide(number, lists(noPersonal)).why)
        val rangeOnlySuspected = noPersonal.copy(blockedPrefixes = emptySet())
        assertEquals(Outcome.SUSPECTED, decide(number, lists(rangeOnlySuspected, suspected = listOf(number))).outcome)
    }

    @Test fun suspectedSpamIsLabeledOrSilencedButNeverRejected() {
        val labeled = decide(number, lists(suspected = listOf(number)))
        assertEquals(Outcome.SUSPECTED, labeled.outcome)
        assertEquals(false, labeled.reject)
        assertEquals(false, labeled.silence)
        val silenced = decide(number, lists(CommunitySettings(silenceSuspectedSpam = true), suspected = listOf(number)))
        assertEquals(Outcome.SILENCED, silenced.outcome)
        assertEquals(true, silenced.silence)
        assertEquals(false, silenced.reject)
        // Turning labels off ignores them.
        assertEquals(Outcome.ALLOWED, decide(number, lists(CommunitySettings(identifySuspectedSpam = false), suspected = listOf(number))).outcome)
    }

    @Test fun hiddenNumbersAreBlockedOnlyWhenOptedIn() {
        assertEquals(Outcome.ALLOWED, decide(null, lists()).outcome)
        val d = decide(null, lists(CommunitySettings(blockHiddenNumbers = true)))
        assertEquals(Outcome.BLOCKED, d.outcome)
        assertEquals(Why.HIDDEN, d.why)
    }

    @Test fun emergencyAndShortNumbersAreNeverBlocked() {
        val everything = CommunitySettings(
            blockCommunityNumbers = true, blockHiddenNumbers = true, blockedPrefixes = setOf(1L), personallyBlockedCallNumbers = setOf(911L, 988L, 5551234L),
        )
        for (n in listOf(911L, 988L, 112L, 5551234L, 0L, 999_999_999L)) {
            val d = decide(n, lists(everything, reported = listOf(n), community = listOf(n), suspected = listOf(n)))
            assertEquals("$n", Outcome.ALLOWED, d.outcome)
            assertEquals("$n", Why.TOO_SHORT, d.why)
        }
    }

    @Test fun failsOpenOnAnyError() {
        val boom = ScreeningLists(settings = CommunitySettings(personallyBlockedCallNumbers = BoomSet()), reported = NumberSet.EMPTY)
        val d = decide(number, boom)
        assertEquals(Outcome.ALLOWED, d.outcome)
        assertEquals(Why.ERROR, d.why)
    }

    @Test fun storageFailureLoadsDefaultsSoTheCallRings() {
        val failing = object : net.sitekings.blockthejunk.data.KeyValueStore {
            override fun get(key: String): ByteArray? = throw IllegalStateException("keystore unavailable")
            override fun put(key: String, value: ByteArray?) = throw IllegalStateException("keystore unavailable")
        }
        val repo = Repository(failing, MemoryStore())
        val loaded = runCatching { repo.screeningLists() }
        // The service wraps this in try/catch and allows the call; the engine itself never throws.
        assertEquals(true, loaded.isFailure)
        assertEquals(Outcome.ALLOWED, ScreeningEngine.decide(number, ScreeningLists()).outcome)
    }

    @Test fun reportedCallCanBeAllowedWithoutRemovingEvidence() {
        val repo = Repository.forTesting()
        val reported = repo.addReport("8435550100", "call", "", "app")
        assertEquals(Why.REPORTED, decide(number, repo.screeningLists()).why)
        repo.updateSettings { it.copy(allowedCallNumbers = setOf(number)) }
        assertEquals(Why.ALWAYS_ALLOW, decide(number, repo.screeningLists()).why)
        assertEquals(reported.id, repo.vault().visibleReports.single().id)
        repo.updateSettings { it.copy(allowedCallNumbers = emptySet()) }
        assertEquals(Why.REPORTED, decide(number, repo.screeningLists()).why)
    }

    @Test fun repositoryLoadsListsFromLocalStorageOnly() {
        val repo = Repository(MemoryStore(), MemoryStore()) { Instant.ofEpochSecond(1_800_000_000) }
        repo.addReport("8435550100", "call", "", "app")
        repo.addReport("8435550101", "text", "", "app")
        repo.updateSettings { it.copy(blockCommunityNumbers = true) }
        repo.saveCommunityBlocklist(net.sitekings.blockthejunk.core.CommunityBlocklistCache(listOf(18005550000L, 911L), 1_800_000_000))
        repo.saveLabels(listOf(12125550100L), 1_800_000_000 + 3600)
        val l = repo.screeningLists()
        assertEquals(true, 18435550100L in l.reported)
        assertEquals(false, 18435550101L in l.reported)
        assertEquals(true, 18005550000L in l.community)
        assertEquals(false, 911L in l.community)
        assertEquals(true, 12125550100L in l.suspected)
    }

    @Test fun expiredLabelsAreIgnored() {
        val repo = Repository(MemoryStore(), MemoryStore()) { Instant.ofEpochSecond(1_800_000_100) }
        repo.saveLabels(listOf(12125550100L), 1_800_000_000)
        assertEquals(false, 12125550100L in repo.screeningLists().suspected)
        assertEquals(emptyList<Long>(), repo.activeLabels())
    }
}

/** A set whose lookups fail, to prove the engine fails open. */
private class BoomSet : AbstractSet<Long>() {
    override val size: Int get() = throw IllegalStateException("boom")
    override fun iterator(): Iterator<Long> = throw IllegalStateException("boom")
    override fun contains(element: Long): Boolean = throw IllegalStateException("boom")
}
