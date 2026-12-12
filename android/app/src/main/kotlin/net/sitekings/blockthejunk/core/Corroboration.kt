package net.sitekings.blockthejunk.core

import org.json.JSONObject

/**
 * How many reports and distinct installations the community database holds for one sender. Remembered from the answer
 * the server already gave when this phone shared the report, so showing it never needs another request. Mirrors the iOS rule.
 */
data class Corroboration(val reports: Int, val distinctReporters: Int) {
    /** Shown only when more than one installation reported the sender. */
    val isCorroborated: Boolean get() = distinctReporters > 1 && reports >= distinctReporters

    /** The sentence added to complaint text, same wording as the iPhone app. */
    val summary: String
        get() = "The SiteKings Spam Database recorded $reports reports about this sender across $distinctReporters distinct app installations."

    fun toJson(): JSONObject = JSONObject().put("reports", reports).put("distinctReporters", distinctReporters)

    companion object {
        fun fromJson(o: JSONObject) = Corroboration(o.getInt("reports"), o.getInt("distinctReporters"))

        fun mapToJson(map: Map<String, Corroboration>): String =
            JSONObject().also { root -> map.forEach { (address, c) -> root.put(address, c.toJson()) } }.toString()

        fun mapFromJson(text: String?): Map<String, Corroboration> {
            if (text.isNullOrBlank()) return emptyMap()
            return runCatching {
                val root = JSONObject(text)
                root.keys().asSequence().associateWith { fromJson(root.getJSONObject(it)) }
            }.getOrDefault(emptyMap())
        }
    }
}
