package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.BlockedPrefixes
import net.sitekings.blockthejunk.core.CommunityBlocklistCache
import net.sitekings.blockthejunk.core.NumberListCodec
import net.sitekings.blockthejunk.core.NumberSet
import net.sitekings.blockthejunk.core.Numbers
import net.sitekings.blockthejunk.core.communityConfirmed
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NumbersTest {
    @Test fun rejectsValuesThatCannotBeCallerIds() {
        assertNull(Numbers.phoneNumber("unknown"))
        assertNull(Numbers.phoneNumber("555-12"))
        assertNull(Numbers.phoneNumber("junk@example.com"))
        assertNull(Numbers.phoneNumber(""))
    }

    @Test fun normalizesUsNumbers() {
        assertEquals(18435550199L, Numbers.phoneNumber("(843) 555-0199"))
        assertEquals(18435550199L, Numbers.phoneNumber("+1 843 555 0199"))
        assertEquals(18435550199L, Numbers.phoneNumber("18435550199"))
        assertEquals(18435550199L, Numbers.phoneNumber("  843.555.0199 "))
    }

    @Test fun shortPlusNumbersAreNotBlockable() {
        assertNull(Numbers.phoneNumber("+44123456"))
        assertEquals(442071234567L, Numbers.phoneNumber("+442071234567"))
        assertNull(Numbers.phoneNumber("+1 988"))
    }

    @Test fun mergeSortsDedupesAndDropsShortNumbers() {
        val merged = Numbers.merge(
            listOf(18435550199L, 12125550100L, 911L, 18435550199L),
            listOf(18005550000L, 12125550100L, 988L, 7726L, 999_999_999L),
        )
        assertEquals(listOf(12125550100L, 18005550000L, 18435550199L), merged)
    }

    @Test fun buildsSortedUniqueNumbersFromCallReports() {
        val reports = listOf(
            report("call", "+1 (843) 555-0199"), report("text", "+18435550199"), report("call", "843-555-0100"),
            report("call", "+1 843 555 0199"), report("email", "junk@example.com"),
        )
        val result = Numbers.merge(Numbers.localNumbers(reports), listOf("+1 212 555 0100", "8435550100", "unknown").mapNotNull(Numbers::phoneNumber))
        assertEquals(listOf(12125550100L, 18435550100L, 18435550199L), result)
    }

    @Test fun nativeEvidenceNeverBlocksImplicitly() {
        assertTrue(Numbers.localNumbers(listOf(report("call", "+18435550181", source = Numbers.NATIVE_SOURCE))).isEmpty())
    }

    @Test fun communityListMergesWithOwnCallReports() {
        val reports = listOf(report("call", "(843) 555-0199"), report("text", "+12125550111"))
        val remote = listOf("+18005550000", "+18435550199", "911", "+1 988").mapNotNull(Numbers::phoneNumber)
        assertEquals(listOf(18005550000L, 18435550199L), Numbers.merge(Numbers.localNumbers(reports), remote))
    }

    @Test fun screeningSeparatesLabelsFromBlocksAndAlwaysAllowsTrustedNumbers() {
        val trusted = 18435550180L
        val blocked = 18435550181L
        val suspected = 18435550182L
        val lists = Numbers.screening(listOf(trusted), listOf(blocked, trusted), listOf(suspected, blocked, trusted, 911), setOf(trusted))
        assertEquals(listOf(blocked), lists.blocked)
        assertEquals(listOf(suspected), lists.identified)
    }

    @Test fun communityCacheIsStaleAfterSixHours() {
        val now = 1_800_000_000L
        assertTrue(CommunityBlocklistCache.EMPTY.isStale(now))
        assertFalse(CommunityBlocklistCache(emptyList(), now - 5 * 3600).isStale(now))
        assertTrue(CommunityBlocklistCache(emptyList(), now - 6 * 3600).isStale(now))
    }

    @Test fun numberListRoundTripsAndCorruptDataLoadsEmpty() {
        val data = NumberListCodec.encode(listOf(12125550100L, 18435550199L), 1_800_000_000L)
        val decoded = NumberListCodec.decode(data)!!
        assertEquals(listOf(12125550100L, 18435550199L), decoded.numbers.toList())
        assertEquals(1_800_000_000L, decoded.epochSeconds)
        assertNull(NumberListCodec.decode(byteArrayOf(1, 2, 3)))
        assertNull(NumberListCodec.decode(ByteArray(12)))
        assertNotNull(NumberListCodec.decode(ByteArray(8)))
    }

    @Test fun communityConfirmedMatchesNormalizedNumbers() {
        val confirmed = NumberSet(listOf(18435551234L))
        assertTrue(communityConfirmed("(843) 555-1234", confirmed))
        assertTrue(communityConfirmed("+1 843-555-1234", confirmed))
        assertFalse(communityConfirmed("(843) 555-9999", confirmed))
        assertFalse(communityConfirmed("not-a-number", confirmed))
        assertFalse(communityConfirmed("(843) 555-1234", NumberSet.EMPTY))
    }

    @Test fun numberSetFindsMembers() {
        val set = NumberSet(listOf(18435550199L, 12125550100L))
        assertTrue(12125550100L in set)
        assertFalse(12125550101L in set)
        assertFalse(5L in NumberSet.EMPTY)
    }
}

class BlockedPrefixTest {
    @Test fun parsing() {
        for (raw in listOf("843555", "(843) 555", "+1 843-555", "8435550199", "+18435550199", "1843555")) {
            assertEquals(raw, 1843555L, BlockedPrefixes.parse(raw))
        }
        for (raw in listOf("843", "800555", "8005551212", "911555", "843 155", "043555", "abc", "", "+44 20 7946 0958")) {
            assertNull(raw, BlockedPrefixes.parse(raw))
        }
        assertEquals("(843) 555-xxxx", BlockedPrefixes.display(1843555))
    }

    @Test fun addedCountSubtractsAlreadyHandledNumbers() {
        val numbers = listOf(12125550100L, 18435550005L, 18435560000L, 19995550100L)
        val allowed = setOf(18435550007L)
        assertEquals(19_998, BlockedPrefixes.addedCount(setOf(1843555L, 1303555L), numbers, allowed))
    }

    @Test fun onlyActiveRangesContributeToCountsAndLabels() {
        val active = (100001..100010).map { it.toLong() }
        val inactive = 100011L
        val prefixes = active.toSet() + inactive
        val explicit = inactive * BlockedPrefixes.SIZE + 123
        val suspected = inactive * BlockedPrefixes.SIZE + 456
        val lists = Numbers.screening(emptyList(), emptyList(), listOf(suspected), emptySet(), prefixes)
        assertEquals(listOf(suspected), lists.identified)
        assertEquals(100_000, BlockedPrefixes.addedCount(prefixes, listOf(explicit), emptySet()))
    }

    @Test fun rangesAreCapped() {
        assertEquals(10, BlockedPrefixes.MAX_COUNT)
        assertEquals(1843555L, BlockedPrefixes.prefixOf(18435550123L))
    }
}
