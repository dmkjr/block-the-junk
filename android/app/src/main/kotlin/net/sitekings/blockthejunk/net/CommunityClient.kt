package net.sitekings.blockthejunk.net

import net.sitekings.blockthejunk.core.InstallIds
import net.sitekings.blockthejunk.core.ServiceEndpoint
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.IOException
import java.net.URI
import java.net.URLEncoder
import java.time.Instant
import java.time.temporal.ChronoUnit

class HttpRequest(val method: String, val url: String, val headers: Map<String, String>, val body: String?, val timeoutMillis: Int)

class HttpResponse(val status: Int, val body: String)

/** The only code that touches the network. Replaced by a fake in tests. */
fun interface HttpTransport {
    @Throws(IOException::class)
    fun execute(request: HttpRequest): HttpResponse
}

/** Why a request did not work. */
sealed class CommunityFailure(message: String) : Exception(message) {
    /** No connection or a timeout. Worth retrying later. */
    data object Offline : CommunityFailure("Couldn't reach Block The Junk. It will try again later.")

    /** Too many reports from this install this hour. Retry later. */
    data object RateLimited : CommunityFailure("Too many reports this hour. It will try again later.")

    /** The server refused this request (4xx). Retrying will not help. */
    class Rejected(message: String) : CommunityFailure(message)

    /** 5xx or an unexpected answer. Retry later. */
    class Server(val code: Int) : CommunityFailure("Block The Junk is busy. It will try again later.")

    val isRetryable get() = this !is Rejected
}

data class QueuedSubmission(
    val reportId: String, val kind: String, val address: String, val body: String, val occurredAt: Instant, val attempts: Int = 0,
) {
    fun toJson() = JSONObject().put("reportID", reportId).put("kind", kind).put("address", address).put("body", body)
        .put("occurredAt", occurredAt.truncatedTo(ChronoUnit.SECONDS).toString()).put("attempts", attempts)

    companion object {
        fun fromJson(o: JSONObject) = QueuedSubmission(
            o.getString("reportID"), o.getString("kind"), o.getString("address"), o.optString("body"),
            Instant.parse(o.getString("occurredAt")), o.optInt("attempts"),
        )
    }
}

/**
 * Client for the public Block The Junk API (docs/API.md). No accounts, no personal data. HTTPS only, no redirects.
 * Reading the blocklist and labels are GETs. Everything that writes (reports, usage, deletion) happens only after the user opts in.
 */
class CommunityClient(
    private val transport: HttpTransport = UrlConnectionTransport(),
    val baseUrl: String = ServiceEndpoint.BASE_URL,
    private val appVersion: String = "1.0.0",
    private val osVersion: String = "",
) {
    data class ReportResult(val id: Int, val address: String, val kind: String, val reports: Int, val distinctReporters: Int)

    data class Blocklist(val generatedAt: Long, val threshold: Int, val count: Int, val numbers: List<String>, val policy: String?) {
        /** Only lists tagged "confirmed" may supply community blocks. Older lists are refused. */
        val confirmedNumbers: List<String>? get() = if (policy == "confirmed") numbers else null
    }

    data class ScreeningLabels(val numbers: List<String>, val expiresAt: Long)

    data class DirectoryEntry(val address: String, val reports: Int, val distinctReporters: Int)

    data class Directory(
        val validated: Int, val required: Int, val results: List<DirectoryEntry>, val truncated: Boolean,
        val firstReportedOn: String?, val lastReportedOn: String?, val sources: List<Pair<String, Int>>,
    ) {
        val unlocked get() = validated >= required
    }

    enum class DirectoryMode(val raw: String) { ACCESS("access"), SEARCH("search"), REVERSE("reverse") }

    // region Endpoints

    fun submit(item: QueuedSubmission, installId: String): ReportResult {
        val body = JSONObject().put("install_id", installId).put("kind", item.kind).put("address", item.address)
            .put("occurred_at", item.occurredAt.truncatedTo(ChronoUnit.SECONDS).toString()).put("app_version", appVersion)
        if (InstallIds.isValid(item.reportId)) body.put("client_report_id", item.reportId.lowercase())
        if (item.body.isNotEmpty()) body.put("body", item.body.take(4000))
        val o = send("POST", "/v1/reports", json = body)
        return try {
            ReportResult(o.getInt("id"), o.getString("address"), o.getString("kind"), o.getInt("reports"), o.getInt("distinct_reporters"))
        } catch (_: JSONException) {
            throw CommunityFailure.Server(200)
        }
    }

    fun blocklist(): Blocklist {
        val o = send("GET", "/v1/blocklist")
        return Blocklist(o.getLong("generated_at"), o.getInt("threshold"), o.getInt("count"), o.getJSONArray("numbers").strings(), o.optString("policy").ifEmpty { null })
    }

    fun screeningLabels(): ScreeningLabels {
        val o = send("GET", "/v1/screening/labels")
        return ScreeningLabels(o.getJSONArray("numbers").strings(), o.getLong("expires_at"))
    }

    fun phoneDirectory(mode: DirectoryMode, query: String, installId: String): Directory {
        val o = send("POST", "/v1/mobile/phone-directory", json = JSONObject().put("install_id", installId).put("mode", mode.raw).put("q", query))
        val results = o.optJSONArray("results") ?: JSONArray()
        val profile = o.optJSONObject("profile")
        val sources = profile?.optJSONArray("sources")
        return Directory(
            o.getInt("validated"), o.getInt("required"),
            (0 until results.length()).map { results.getJSONObject(it).let { r -> DirectoryEntry(r.getString("address"), r.getInt("reports"), r.getInt("distinct_reporters")) } },
            o.optBoolean("truncated"),
            profile?.optString("first_reported_on"), profile?.optString("last_reported_on"),
            if (sources == null) emptyList() else (0 until sources.length()).map { sources.getJSONObject(it).let { s -> s.getString("kind") to s.getInt("count") } },
        )
    }

    fun sendTelemetry(events: List<TelemetryEvent>, installId: String) {
        if (events.isEmpty()) return
        val array = JSONArray()
        events.forEach { array.put(JSONObject().put("name", it.name).put("at", it.at).put("props", JSONObject(it.props as Map<*, *>))) }
        send("POST", "/v1/telemetry", json = JSONObject().put("install_id", installId).put("app_version", appVersion).put("os_version", osVersion).put("events", array))
    }

    fun deleteInstall(installId: String) {
        send("DELETE", "/v1/installs/" + URLEncoder.encode(installId, "UTF-8").replace("+", "%20"))
    }

    fun recordDevicePresence(token: String) {
        send("POST", "/v1/device-presence", json = JSONObject().put("token", token))
    }

    fun deleteDevicePresence(token: String) {
        try {
            send("DELETE", "/v1/device-presence", json = JSONObject().put("token", token))
        } catch (e: CommunityFailure.Rejected) {
            // A server without presence records answers "Not found.".
            if (e.message != "Not found.") throw e
        }
    }

    // endregion

    // region Transport

    fun makeRequest(method: String, path: String, query: Map<String, String> = emptyMap(), json: JSONObject? = null): HttpRequest {
        val base = URI(baseUrl)
        if (base.scheme != "https") throw CommunityFailure.Rejected("Invalid address")
        val queryText = query.entries.joinToString("&") { URLEncoder.encode(it.key, "UTF-8") + "=" + URLEncoder.encode(it.value, "UTF-8") }
        val url = baseUrl.trimEnd('/') + path + if (queryText.isEmpty()) "" else "?$queryText"
        val headers = mutableMapOf("Accept" to "application/json")
        if (json != null) headers["Content-Type"] = "application/json"
        return HttpRequest(method, url, headers, json?.toString(), 15_000)
    }

    private fun send(method: String, path: String, query: Map<String, String> = emptyMap(), json: JSONObject? = null): JSONObject {
        val request = makeRequest(method, path, query, json)
        val response = try {
            transport.execute(request)
        } catch (_: IOException) {
            throw CommunityFailure.Offline
        }
        return when (response.status) {
            in 200..299 -> try {
                JSONObject(response.body.ifBlank { "{}" })
            } catch (_: JSONException) {
                throw CommunityFailure.Server(response.status)
            }
            429 -> throw CommunityFailure.RateLimited
            in 400..499 -> throw CommunityFailure.Rejected(
                try {
                    JSONObject(response.body).optString("error").ifEmpty { "The report was not accepted." }
                } catch (_: JSONException) {
                    "The report was not accepted."
                },
            )
            else -> throw CommunityFailure.Server(response.status)
        }
    }

    // endregion
}

private fun JSONArray.strings() = (0 until length()).map { getString(it) }

/** HTTPS only. Redirects are refused, nothing is cached and no cookies are kept. */
class UrlConnectionTransport : HttpTransport {
    override fun execute(request: HttpRequest): HttpResponse {
        require(request.url.startsWith("https://")) { "HTTPS only" }
        val connection = java.net.URL(request.url).openConnection() as javax.net.ssl.HttpsURLConnection
        try {
            connection.requestMethod = request.method
            connection.instanceFollowRedirects = false
            connection.useCaches = false
            connection.connectTimeout = request.timeoutMillis
            connection.readTimeout = request.timeoutMillis
            request.headers.forEach { (k, v) -> connection.setRequestProperty(k, v) }
            if (request.body != null) {
                connection.doOutput = true
                connection.outputStream.use { it.write(request.body.toByteArray(Charsets.UTF_8)) }
            }
            val status = connection.responseCode
            val stream = if (status in 200..299) connection.inputStream else connection.errorStream
            val text = stream?.use { it.readBytes().toString(Charsets.UTF_8) } ?: ""
            return HttpResponse(status, text)
        } finally {
            connection.disconnect()
        }
    }
}
