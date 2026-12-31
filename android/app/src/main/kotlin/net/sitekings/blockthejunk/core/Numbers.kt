package net.sitekings.blockthejunk.core

import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Phone number handling shared by the screening service, the lists and the text filter. Mirrors the iOS BlocklistKit. */
object Numbers {
    /** Smallest value with 10 digits. Shorter numbers (N11, short codes, emergency) are never blocked. */
    const val MINIMUM_BLOCKABLE = 1_000_000_000L

    const val NATIVE_SOURCE = "native-report"

    private val allowedChars = Regex("^[0-9+\\-(). ]+$")

    /** Digits only, US 10-digit numbers get +1. Null for anything that cannot be a caller ID. */
    fun phoneNumber(raw: String): Long? {
        val trimmed = raw.trim()
        if (trimmed.isEmpty() || !allowedChars.matches(trimmed)) return null
        val digits = trimmed.filter { it in '0'..'9' }
        val normalized = when {
            digits.length == 10 -> "1$digits"
            digits.length == 11 || (trimmed.startsWith("+") && digits.length in 10..15) -> digits
            else -> return null
        }
        return normalized.toLongOrNull()
    }

    fun isBlockable(number: Long): Boolean = number >= MINIMUM_BLOCKABLE

    /** Ascending and unique, short numbers dropped. */
    fun merge(vararg lists: Collection<Long>): List<Long> =
        lists.asSequence().flatMap { it.asSequence() }.filter { it >= MINIMUM_BLOCKABLE }.toSortedSet().toList()

    /** Native-communication evidence never blocks implicitly. */
    fun reportedCallNumber(report: JunkReport): Long? =
        if (report.kind.equals("call", ignoreCase = true) && report.source != NATIVE_SOURCE) {
            phoneNumber(report.address)?.takeIf(::isBlockable)
        } else null

    fun localNumbers(reports: List<JunkReport>): List<Long> = reports.mapNotNull(::reportedCallNumber)

    data class Screening(val blocked: List<Long>, val identified: List<Long>)

    fun screening(
        local: Collection<Long>, community: Collection<Long>, suspected: Collection<Long>, allowed: Set<Long>,
        prefixes: Set<Long> = emptySet(),
    ): Screening {
        val blocked = merge(local, community).filter { it !in allowed }
        val excluded = allowed + blocked
        val active = BlockedPrefixes.active(prefixes)
        val identified = merge(suspected).filter { it !in excluded && it / BlockedPrefixes.SIZE !in active }
        return Screening(blocked, identified)
    }

    fun pretty(number: Long): String {
        val s = number.toString()
        return if (s.length == 11 && s.startsWith("1")) "+1 (${s.substring(1, 4)}) ${s.substring(4, 7)}-${s.substring(7)}" else "+$s"
    }
}

/** Number ranges ("neighbor spoofing"): +1 area code + exchange, 10,000 numbers each. */
object BlockedPrefixes {
    const val SIZE = 10_000L
    const val MAX_COUNT = 10

    private val shape = Regex("^[2-9](?!11)[0-9]{2}[2-9](?!11)[0-9]{2}$")
    private val tollFree = setOf("800", "833", "844", "855", "866", "877", "888")
    private val allowedChars = Regex("^[0-9+\\-(). ]*$")

    /** 18435550123 -> 1843555 */
    fun prefixOf(number: Long) = number / SIZE

    /** Accepts "843 555", "(843) 555", "+1 843-555" or a full number in the range. */
    fun parse(raw: String): Long? {
        if (!allowedChars.matches(raw)) return null
        var digits = raw.filter { it in '0'..'9' }
        if ((digits.length == 7 || digits.length == 11) && digits.startsWith("1")) digits = digits.substring(1)
        if (digits.length == 10) digits = digits.substring(0, 6)
        if (!shape.matches(digits)) return null
        // Toll-free ranges carry banks, pharmacies and doctors. Blocking 10,000 of them at once is never the right tool.
        if (digits.substring(0, 3) in tollFree) return null
        return ("1$digits").toLong()
    }

    fun display(prefix: Long): String {
        val digits = prefix.toString().drop(1)
        return "(${digits.take(3)}) ${digits.takeLast(3)}-xxxx"
    }

    /** The ranges the screening service can actually load. Inactive saved entries have no effect. */
    fun active(prefixes: Set<Long>): Set<Long> = prefixes.sorted().take(MAX_COUNT).toSet()

    /** Numbers these ranges add beyond the ones already blocked or always allowed. */
    fun addedCount(prefixes: Set<Long>, blocked: Collection<Long>, allowed: Set<Long>): Int {
        val active = active(prefixes)
        val taken = blocked.filter { it / SIZE in active }.toSet() + allowed.filter { it / SIZE in active }
        return (active.size * SIZE).toInt() - taken.size
    }
}

/**
 * Number lists on disk: 8-byte little-endian timestamp (seconds since 1970, Double bits) then Int64 numbers.
 * The same layout the iOS app uses.
 */
object NumberListCodec {
    const val MAX_NUMBERS = 200_000

    class Decoded(val numbers: LongArray, val epochSeconds: Long)

    fun encode(numbers: Collection<Long>, epochSeconds: Long): ByteArray {
        val list = numbers.take(MAX_NUMBERS)
        val buffer = ByteBuffer.allocate(8 * (list.size + 1)).order(ByteOrder.LITTLE_ENDIAN)
        buffer.putLong(java.lang.Double.doubleToRawLongBits(epochSeconds.toDouble()))
        list.forEach { buffer.putLong(it) }
        return buffer.array()
    }

    fun decode(data: ByteArray): Decoded? {
        if (data.size < 8 || data.size % 8 != 0) return null
        val buffer = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
        val stamp = java.lang.Double.longBitsToDouble(buffer.long)
        if (stamp.isNaN() || stamp.isInfinite()) return null
        val numbers = LongArray(data.size / 8 - 1) { buffer.long }
        return Decoded(numbers, stamp.toLong())
    }
}

/** A sorted list with fast membership tests. */
class NumberSet(numbers: Collection<Long>) {
    private val sorted: LongArray = numbers.toSortedSet().toLongArray()
    val size get() = sorted.size
    operator fun contains(number: Long) = java.util.Arrays.binarySearch(sorted, number) >= 0
    fun toList(): List<Long> = sorted.toList()

    companion object {
        val EMPTY = NumberSet(emptyList())
    }
}

/** True when the community database confirmed this sender into the shared blocklist. */
fun communityConfirmed(address: String, confirmed: NumberSet): Boolean {
    val number = Numbers.phoneNumber(address) ?: return false
    return number in confirmed
}

/** The community blocklist last fetched from /v1/blocklist. */
data class CommunityBlocklistCache(val numbers: List<Long>, val fetchedAt: Long) {
    fun isStale(now: Long) = now - fetchedAt >= MAX_AGE_SECONDS

    companion object {
        const val MAX_AGE_SECONDS = 6L * 60 * 60
        val EMPTY = CommunityBlocklistCache(emptyList(), 0)
    }
}
