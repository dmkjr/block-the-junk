package net.sitekings.blockthejunk.core

import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.UUID

/** ISO-8601 whole seconds in UTC, the format the iOS backup uses. */
internal fun isoOut(instant: Instant): String = DateTimeFormatter.ISO_INSTANT.format(instant.truncatedTo(ChronoUnit.SECONDS))

internal fun isoIn(text: String): Instant =
    try {
        Instant.parse(text)
    } catch (_: Exception) {
        OffsetDateTime.parse(text).toInstant()
    }

private fun JSONObject.strings(key: String): List<String> {
    val array = optJSONArray(key) ?: return emptyList()
    return (0 until array.length()).mapNotNull { array.optString(it, "").takeIf { s -> s.isNotEmpty() } }
}

private fun JSONObject.longs(key: String): Set<Long> {
    val array = optJSONArray(key) ?: return emptySet()
    return (0 until array.length()).map { array.getLong(it) }.toSet()
}

private fun Collection<Long>.toJson() = JSONArray().also { array -> sorted().forEach { array.put(it) } }

private fun Collection<String>.toStringJson() = JSONArray().also { array -> forEach { array.put(it) } }

/** Lives only on this device (encrypted). Used to fill complaint text the user sends themselves. */
data class Profile(
    val first: String = "", val last: String = "", val street: String = "", val city: String = "",
    val state: String = "", val zip: String = "", val phone: String = "", val email: String = "",
) {
    val name: String get() = "$first $last".trim()
    val readyForFcc: Boolean
        get() = listOf(first, last, street, city, state, zip, phone, email).all { it.isNotBlank() }

    fun toJson() = JSONObject().put("first", first).put("last", last).put("street", street).put("city", city)
        .put("state", state).put("zip", zip).put("phone", phone).put("email", email)

    companion object {
        fun fromJson(o: JSONObject?) = if (o == null) Profile() else Profile(
            o.optString("first"), o.optString("last"), o.optString("street"), o.optString("city"),
            o.optString("state"), o.optString("zip"), o.optString("phone"), o.optString("email"),
        )
    }
}

/** Whether a report reached the shared Block The Junk database. */
enum class CommunityStatus(val raw: String, val label: String) {
    SHARED("shared", "Shared"), WAITING("waiting", "Waiting to share"), NOT_SHARED("notShared", "Not shared");

    companion object {
        fun from(raw: String?) = entries.firstOrNull { it.raw == raw } ?: NOT_SHARED
    }
}

enum class CommunityNotSharedReason(val raw: String, val detail: String) {
    SHARING_OFF("sharingOff", "Community sharing was off when you saved this report."),
    NO_SENDER("noSender", "This report has no sender to share."),
    UNSUPPORTED_SENDER("unsupportedSender", "The community service cannot accept this type of sender."),
    REJECTED("rejected", "The community service declined this report."),
    RETRY_EXPIRED("retryExpired", "The service did not confirm receipt before retries ended."),
    SHARING_TURNED_OFF("sharingTurnedOff", "Community sharing was turned off while this report was waiting."),
    RESTORED("restored", "This report was restored from a backup."),
    PREVIOUSLY_SHARED("previouslyShared", "This report was previously shared from another installation."),
    RESET("reset", "Shared data for this installation was reset.");

    companion object {
        fun from(raw: String?) = entries.firstOrNull { it.raw == raw }
    }
}

private val communityPhoneChars = Regex("^\\+?[0-9 ().-]+$")
private val communityEmail = Regex("^[^@\\s]+@[^@\\s.]+(?:\\.[^@\\s.]+)+$")

private fun supportsCommunityPhone(address: String): Boolean {
    if (!communityPhoneChars.matches(address)) return false
    val digits = address.filter(Char::isDigit)
    return when {
        digits.length == 11 -> digits.startsWith("1")
        address.startsWith("+") -> false
        else -> digits.length in 5..6 || digits.length == 10
    }
}

data class JunkReport(
    val id: String = UUID.randomUUID().toString().uppercase(),
    val remoteId: Int? = null,
    val createdAt: Instant = Instant.now().truncatedTo(ChronoUnit.SECONDS),
    val kind: String = "text",
    val address: String = "",
    val body: String = "",
    val note: String = "",
    val status: String = "new",
    val confirmation: String = "",
    val source: String = "app",
    val community: CommunityStatus = CommunityStatus.NOT_SHARED,
    /** Reserved for verified confirmations. Android cannot verify a web form, so the app never sets it itself. */
    val destinationsSent: List<String> = emptyList(),
    val carrierReportSentAt: Instant? = null,
    /** Destinations the user opened. Opening a form never counts as filed. */
    val destinationsAwaitingReceipt: List<String> = emptyList(),
    /** Destinations the user said they filed. */
    val destinationsReportedFiled: List<String> = emptyList(),
    val hiddenFromLog: Boolean = false,
    val communityNotSharedReason: CommunityNotSharedReason? = null,
    val communityQueueOrder: Long? = null,
    val communityAttempts: Int = 0,
    val communityReviewDismissed: Boolean = false,
) {
    val communitySenderProblem: CommunityNotSharedReason?
        get() = when {
            address.isBlank() || address.equals("unknown", ignoreCase = true) -> CommunityNotSharedReason.NO_SENDER
            kind == "email" && address.length <= 254 && communityEmail.matches(address) -> null
            (kind == "call" || kind == "text") && supportsCommunityPhone(address.trim()) -> null
            else -> CommunityNotSharedReason.UNSUPPORTED_SENDER
        }

    val canReviewForSharing: Boolean
        get() = !hiddenFromLog && community == CommunityStatus.NOT_SHARED && remoteId == null &&
            communitySenderProblem == null && communityNotSharedReason !in setOf(
                CommunityNotSharedReason.REJECTED, CommunityNotSharedReason.PREVIOUSLY_SHARED,
            )

    val retainsSubmission: Boolean
        get() = community != CommunityStatus.NOT_SHARED || remoteId != null || destinationsSent.isNotEmpty() ||
            destinationsAwaitingReceipt.isNotEmpty() || destinationsReportedFiled.isNotEmpty()

    val logRemovalTitle get() = if (retainsSubmission) "Hide from log" else "Delete from log"
    val logRemovalConfirmation get() = if (retainsSubmission) "Hide entry" else "Delete entry"
    val logRemovalMessage
        get() = if (retainsSubmission) "This hides the entry on this phone. Your submission and filing history are retained."
        else "This permanently deletes the unsubmitted entry from this phone."

    val headline get() = address.ifEmpty { "unknown" }

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        remoteId?.let { put("remoteID", it) }
        put("createdAt", isoOut(createdAt))
        put("kind", kind)
        put("address", address)
        put("body", body)
        put("note", note)
        put("status", status)
        put("confirmation", confirmation)
        put("source", source)
        put("community", community.raw)
        put("destinationsSent", destinationsSent.toStringJson())
        carrierReportSentAt?.let { put("carrierReportSentAt", isoOut(it)) }
        put("destinationsAwaitingReceipt", destinationsAwaitingReceipt.toStringJson())
        put("destinationsReportedFiled", destinationsReportedFiled.toStringJson())
        put("hiddenFromLog", hiddenFromLog)
        communityNotSharedReason?.let { put("communityNotSharedReason", it.raw) }
        communityQueueOrder?.let { put("communityQueueOrder", it) }
        if (communityAttempts > 0) put("communityAttempts", communityAttempts)
        if (communityReviewDismissed) put("communityReviewDismissed", true)
    }

    companion object {
        fun fromJson(o: JSONObject) = JunkReport(
            id = o.getString("id"),
            remoteId = if (o.has("remoteID") && !o.isNull("remoteID")) o.getInt("remoteID") else null,
            createdAt = isoIn(o.getString("createdAt")),
            kind = o.optString("kind", "text"),
            address = o.optString("address", ""),
            body = o.optString("body", ""),
            note = o.optString("note", ""),
            status = o.optString("status", "new"),
            confirmation = o.optString("confirmation", ""),
            source = o.optString("source", "app"),
            community = CommunityStatus.from(o.optString("community", "notShared")),
            destinationsSent = o.strings("destinationsSent"),
            carrierReportSentAt = o.optString("carrierReportSentAt").takeIf { it.isNotEmpty() }?.let(::isoIn),
            destinationsAwaitingReceipt = o.strings("destinationsAwaitingReceipt"),
            destinationsReportedFiled = o.strings("destinationsReportedFiled"),
            hiddenFromLog = o.optBoolean("hiddenFromLog", false),
            communityNotSharedReason = CommunityNotSharedReason.from(o.optString("communityNotSharedReason")),
            communityQueueOrder = if (o.has("communityQueueOrder") && !o.isNull("communityQueueOrder")) o.getLong("communityQueueOrder") else null,
            communityAttempts = o.optInt("communityAttempts"),
            communityReviewDismissed = o.optBoolean("communityReviewDismissed"),
        )
    }
}

data class Vault(val profile: Profile = Profile(), val reports: List<JunkReport> = emptyList()) {
    val visibleReports get() = reports.filter { !it.hiddenFromLog }

    fun toJson() = JSONObject().put("profile", profile.toJson())
        .put("reports", JSONArray().also { a -> reports.forEach { a.put(it.toJson()) } })

    companion object {
        fun fromJson(o: JSONObject): Vault {
            val array = o.optJSONArray("reports") ?: JSONArray()
            return Vault(Profile.fromJson(o.optJSONObject("profile")), (0 until array.length()).map { JunkReport.fromJson(array.getJSONObject(it)) })
        }
    }
}

/**
 * Per-install preferences. Guided destinations are available by default. Sharing requires opt-in.
 * Community blocking, silencing suspected spam, blocking hidden numbers and usage statistics are all off until the user turns them on.
 */
data class CommunitySettings(
    val disabledDestinations: Set<String> = emptySet(),
    val shareCommunityReports: Boolean = false,
    val shareUsage: Boolean = false,
    val blockCommunityNumbers: Boolean = false,
    val identifySuspectedSpam: Boolean = true,
    val silenceSuspectedSpam: Boolean = false,
    val blockHiddenNumbers: Boolean = false,
    val notifyScreenedCalls: Boolean = true,
    val keepCallHistory: Boolean = true,
    val allowedCallNumbers: Set<Long> = emptySet(),
    val personallyBlockedCallNumbers: Set<Long> = emptySet(),
    val blockedPrefixes: Set<Long> = emptySet(),
) {
    val communityEnabled get() = shareCommunityReports

    fun isEnabled(destination: Destination) =
        if (destination == Destination.COMMUNITY) shareCommunityReports else destination.raw !in disabledDestinations

    fun with(destination: Destination, enabled: Boolean): CommunitySettings = when {
        destination == Destination.COMMUNITY -> copy(shareCommunityReports = enabled)
        enabled -> copy(disabledDestinations = disabledDestinations - destination.raw)
        else -> copy(disabledDestinations = disabledDestinations + destination.raw)
    }

    fun toJson() = JSONObject().apply {
        put("disabledDestinations", disabledDestinations.sorted().toStringJson())
        put("shareCommunityReports", shareCommunityReports)
        put("shareUsageOptIn", shareUsage)
        put("blockCommunityNumbers", blockCommunityNumbers)
        put("identifySuspectedSpam", identifySuspectedSpam)
        put("silenceSuspectedSpam", silenceSuspectedSpam)
        put("blockHiddenNumbers", blockHiddenNumbers)
        put("notifyScreenedCalls", notifyScreenedCalls)
        put("keepCallHistory", keepCallHistory)
        put("allowedCallNumbers", allowedCallNumbers.toJson())
        put("personallyBlockedCallNumbers", personallyBlockedCallNumbers.toJson())
        put("blockedPrefixes", blockedPrefixes.toJson())
    }

    companion object {
        /** Settings saved without a key keep the defaults they were created with, like the iOS app. */
        fun fromJson(o: JSONObject) = CommunitySettings(
            disabledDestinations = o.strings("disabledDestinations").toSet(),
            shareCommunityReports = o.optBoolean("shareCommunityReports", false),
            shareUsage = o.optBoolean("shareUsageOptIn", false),
            blockCommunityNumbers = o.optBoolean("blockCommunityNumbers", true),
            identifySuspectedSpam = o.optBoolean("identifySuspectedSpam", false),
            silenceSuspectedSpam = o.optBoolean("silenceSuspectedSpam", false),
            blockHiddenNumbers = o.optBoolean("blockHiddenNumbers", false),
            notifyScreenedCalls = o.optBoolean("notifyScreenedCalls", true),
            keepCallHistory = o.optBoolean("keepCallHistory", true),
            allowedCallNumbers = o.longs("allowedCallNumbers"),
            personallyBlockedCallNumbers = o.longs("personallyBlockedCallNumbers"),
            blockedPrefixes = o.longs("blockedPrefixes"),
        )
    }
}

/** Text filtering choices for the "check this text" tool. Android only lets the default SMS app filter texts, so nothing is filtered automatically. */
data class MessageFilterSettings(
    val scamPatterns: Boolean = true,
    val political: Boolean = false,
    val emailSenders: Boolean = false,
    val keywords: List<String> = emptyList(),
) {
    /** Two characters is the shortest phrase worth matching. */
    fun addKeyword(raw: String): MessageFilterSettings? {
        val value = cleanKeyword(raw) ?: return null
        if (value in keywords || keywords.size >= MAX_KEYWORDS) return null
        return copy(keywords = keywords + value)
    }

    fun toJson() = JSONObject().put("scamPatterns", scamPatterns).put("political", political)
        .put("emailSenders", emailSenders).put("keywords", keywords.toStringJson())

    companion object {
        const val MAX_KEYWORDS = 50

        fun cleanKeyword(raw: String): String? = raw.trim().lowercase().takeIf { it.length in 2..60 }

        fun fromJson(o: JSONObject) = MessageFilterSettings(
            o.optBoolean("scamPatterns", true), o.optBoolean("political", false),
            o.optBoolean("emailSenders", false), o.strings("keywords"),
        )
    }
}

/** One call this app screened. Kept on the device only, capped, and clearable. */
data class ScreenedCall(
    val at: Instant,
    /** E.164-style digits, or empty for a hidden number. */
    val number: String,
    val outcome: String,
    val reason: String,
) {
    fun toJson() = JSONObject().put("at", isoOut(at)).put("number", number).put("outcome", outcome).put("reason", reason)

    companion object {
        const val MAX = 200
        fun fromJson(o: JSONObject) = ScreenedCall(isoIn(o.getString("at")), o.optString("number"), o.optString("outcome"), o.optString("reason"))
    }
}

/** Random UUID v4 created on the device the first time it is needed. */
object InstallIds {
    private val canonical = Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")

    fun newId(): String = UUID.randomUUID().toString().lowercase()

    fun isValid(value: String): Boolean {
        if (!canonical.matches(value)) return false
        val uuid = try {
            UUID.fromString(value)
        } catch (_: IllegalArgumentException) {
            return false
        }
        return uuid.version() == 4
    }
}
