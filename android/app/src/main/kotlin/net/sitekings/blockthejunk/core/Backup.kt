package net.sitekings.blockthejunk.core

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * Lists and evidence only, in the same JSON format as the iOS app's backup. The complaint profile is deliberately left out.
 */
data class ListBackup(
    val format: Int = 1,
    val reports: List<JunkReport>,
    val blockedNumbers: List<Long>,
    val allowedNumbers: List<Long>,
    val blockedPrefixes: List<Long>,
    val keywords: List<String>,
) {
    fun toJson(): String {
        val o = JSONObject()
        o.put("format", format)
        o.put("reports", JSONArray().also { a -> reports.forEach { a.put(it.toJson()) } })
        o.put("blockedNumbers", JSONArray(blockedNumbers))
        o.put("allowedNumbers", JSONArray(allowedNumbers))
        o.put("blockedPrefixes", JSONArray(blockedPrefixes))
        o.put("keywords", JSONArray(keywords))
        return o.toString(2)
    }

    companion object {
        const val MAX_BYTES = 20_000_000

        /** Restored entries must not claim the new installation shared them. Throws [BackupException] for anything else. */
        fun decode(text: String): ListBackup {
            try {
                val o = JSONObject(text)
                val reports = o.getJSONArray("reports")
                return ListBackup(
                    format = o.optInt("format", 1),
                    reports = (0 until reports.length()).map {
                        val report = JunkReport.fromJson(reports.getJSONObject(it))
                        report.copy(
                            community = CommunityStatus.NOT_SHARED,
                            remoteId = null,
                            communityNotSharedReason = if (
                                report.community == CommunityStatus.SHARED || report.remoteId != null ||
                                report.communityNotSharedReason == CommunityNotSharedReason.PREVIOUSLY_SHARED
                            ) CommunityNotSharedReason.PREVIOUSLY_SHARED else CommunityNotSharedReason.RESTORED,
                            communityQueueOrder = null,
                            communityAttempts = 0,
                        )
                    },
                    blockedNumbers = o.getJSONArray("blockedNumbers").longList(),
                    allowedNumbers = o.getJSONArray("allowedNumbers").longList(),
                    blockedPrefixes = o.getJSONArray("blockedPrefixes").longList(),
                    keywords = o.getJSONArray("keywords").let { a -> (0 until a.length()).map { a.getString(it) } },
                )
            } catch (e: JSONException) {
                throw BackupException("That file isn't a Block The Junk backup.", e)
            } catch (e: java.time.DateTimeException) {
                throw BackupException("That file isn't a Block The Junk backup.", e)
            }
        }

        private fun JSONArray.longList() = (0 until length()).map { getLong(it) }
    }
}

class BackupException(message: String, cause: Throwable? = null) : Exception(message, cause)

object EvidenceCsv {
    fun make(reports: List<JunkReport>): String {
        val rows = reports.map { r ->
            listOf(isoOut(r.createdAt), r.kind, r.address, r.body, r.note, (r.destinationsSent + r.destinationsReportedFiled).joinToString(" "))
                .joinToString(",") { field(it) }
        }
        return (listOf("received,type,sender,message,notes,filed_with") + rows).joinToString("\r\n") + "\r\n"
    }

    /** Spam text is attacker-controlled: quote it, and stop spreadsheets from running it as a formula. */
    fun field(raw: String): String {
        var value = raw
        if (value.isNotEmpty() && value[0] in "=+-@\t\r") value = "'$value"
        return "\"" + value.replace("\"", "\"\"") + "\""
    }
}
