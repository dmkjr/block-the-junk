package net.sitekings.blockthejunk.core

/** What the screening service should do with one incoming call. */
enum class Outcome(val label: String) {
    ALLOWED("Allowed"), BLOCKED("Blocked"), SILENCED("Silenced"), SUSPECTED("Suspected spam");
}

enum class Why(val text: String) {
    ALWAYS_ALLOW("On your Always Allow list"),
    PERSONAL_BLOCK("A number you blocked"),
    REPORTED("A number you reported"),
    COMMUNITY("Confirmed by the community"),
    RANGE("In a number range you block"),
    HIDDEN("Hidden number"),
    SUSPECTED("Recently complained about"),
    TOO_SHORT("Too short to block"),
    NOT_LISTED("Not on any list"),
    ERROR("Could not check, so the call was allowed"),
}

data class Decision(val outcome: Outcome, val why: Why) {
    val reject get() = outcome == Outcome.BLOCKED
    val silence get() = outcome == Outcome.SILENCED
}

/** Everything the decision needs, loaded from local storage before the call is judged. No network. */
class ScreeningLists(
    val settings: CommunitySettings = CommunitySettings(),
    /** Numbers from the user's own call reports. */
    val reported: NumberSet = NumberSet.EMPTY,
    val community: NumberSet = NumberSet.EMPTY,
    val suspected: NumberSet = NumberSet.EMPTY,
)

object ScreeningEngine {
    /**
     * Order: Always Allow, then the user's blocks, reported calls, community-confirmed numbers (only if opted in),
     * blocked ranges, hidden numbers (only if opted in), and finally suspected spam. Anything shorter than 10 digits
     * (emergency numbers, short codes) is always allowed.
     *
     * [number] is null when the caller ID is hidden. Never throws: any problem means the call is allowed.
     */
    fun decide(number: Long?, lists: ScreeningLists): Decision = try {
        decideUnsafe(number, lists)
    } catch (_: Throwable) {
        Decision(Outcome.ALLOWED, Why.ERROR)
    }

    private fun decideUnsafe(number: Long?, lists: ScreeningLists): Decision {
        val s = lists.settings
        if (number == null) {
            return if (s.blockHiddenNumbers) Decision(Outcome.BLOCKED, Why.HIDDEN) else Decision(Outcome.ALLOWED, Why.NOT_LISTED)
        }
        if (number < Numbers.MINIMUM_BLOCKABLE) return Decision(Outcome.ALLOWED, Why.TOO_SHORT)
        if (number in s.allowedCallNumbers) return Decision(Outcome.ALLOWED, Why.ALWAYS_ALLOW)
        if (number in s.personallyBlockedCallNumbers) return Decision(Outcome.BLOCKED, Why.PERSONAL_BLOCK)
        if (number in lists.reported) return Decision(Outcome.BLOCKED, Why.REPORTED)
        if (s.blockCommunityNumbers && number in lists.community) return Decision(Outcome.BLOCKED, Why.COMMUNITY)
        if (BlockedPrefixes.prefixOf(number) in s.blockedPrefixes) return Decision(Outcome.BLOCKED, Why.RANGE)
        if (s.identifySuspectedSpam && number in lists.suspected) {
            return Decision(if (s.silenceSuspectedSpam) Outcome.SILENCED else Outcome.SUSPECTED, Why.SUSPECTED)
        }
        return Decision(Outcome.ALLOWED, Why.NOT_LISTED)
    }

    /** Which list a number is in, for the number check. Same order as [decide], without hidden-number handling. */
    fun standing(number: Long, lists: ScreeningLists): Standing = when {
        number in lists.settings.allowedCallNumbers -> Standing.ALWAYS_ALLOWED
        number in lists.settings.personallyBlockedCallNumbers -> Standing.PERSONALLY_BLOCKED
        number in lists.reported -> Standing.REPORTED
        number in lists.community -> if (lists.settings.blockCommunityNumbers) Standing.COMMUNITY_BLOCKED else Standing.COMMUNITY_OFF
        BlockedPrefixes.prefixOf(number) in lists.settings.blockedPrefixes -> Standing.IN_RANGE
        number in lists.suspected -> Standing.SUSPECTED
        else -> Standing.NOT_LISTED
    }

    enum class Standing { ALWAYS_ALLOWED, PERSONALLY_BLOCKED, REPORTED, COMMUNITY_BLOCKED, COMMUNITY_OFF, IN_RANGE, SUSPECTED, NOT_LISTED }
}
