package net.sitekings.blockthejunk.net

import java.time.Instant
import java.time.temporal.ChronoUnit

data class TelemetryEvent(val name: String, val at: String, val props: Map<String, String>)

/** What anonymous usage statistics may contain. No message bodies, numbers, emails or names. */
object TelemetryPolicy {
    val allowedNames = setOf(
        "app_open", "setup_completed", "report_saved", "community_submit", "destination_opened",
        "destination_toggled", "blocklist_refreshed", "call_protection_status", "error", "agency_filing_recorded",
    )
    val allowedProps = setOf("kind", "source", "destination", "result", "enabled", "count", "status", "area", "receipt")
    const val MAX_PROPS = 8
    const val MAX_VALUE_LENGTH = 64

    /** Null for unknown events. Drops unknown keys and any value that looks like personal data. */
    fun sanitize(name: String, props: Map<String, String>, at: Instant = Instant.now()): TelemetryEvent? {
        if (name !in allowedNames) return null
        val clean = linkedMapOf<String, String>()
        for (key in props.keys.sorted()) {
            if (key !in allowedProps) continue
            val value = props[key] ?: continue
            if (clean.size >= MAX_PROPS || !isSafe(value)) continue
            clean[key] = value.take(MAX_VALUE_LENGTH)
        }
        return TelemetryEvent(name, minuteStamp(at), clean)
    }

    fun isSafe(value: String) = value.isNotEmpty() && !value.contains("@") && !value.contains("://") && value.count { it.isDigit() } < 7

    /** Times are rounded to the minute. */
    fun minuteStamp(at: Instant): String = at.truncatedTo(ChronoUnit.MINUTES).toString()

    fun countBucket(count: Int) = when {
        count < 1 -> "0"
        count < 100 -> "1-99"
        count < 1000 -> "100-999"
        count < 10_000 -> "1k-10k"
        else -> "10k+"
    }
}

/** Batches allowlisted events. Nothing is recorded unless the user turned usage statistics on. */
class Telemetry(
    private val client: CommunityClient,
    private val isEnabled: () -> Boolean,
    private val installId: () -> String,
) {
    private val lock = Any()
    private val buffer = mutableListOf<TelemetryEvent>()

    val pending get() = synchronized(lock) { buffer.size }

    fun record(name: String, props: Map<String, String> = emptyMap()) {
        if (!isEnabled()) return
        val event = TelemetryPolicy.sanitize(name, props) ?: return
        synchronized(lock) {
            buffer += event
            if (buffer.size > MAX_BUFFERED) buffer.subList(0, buffer.size - MAX_BUFFERED).clear()
        }
    }

    /** Sends what is buffered. Keeps the events for the next try if the network fails. */
    fun flush() {
        if (!isEnabled()) {
            discard()
            return
        }
        val batch = synchronized(lock) { buffer.take(50) }
        if (batch.isEmpty()) return
        try {
            client.sendTelemetry(batch, installId())
            synchronized(lock) { buffer.subList(0, minOf(batch.size, buffer.size)).clear() }
        } catch (_: CommunityFailure) {
            // Kept for the next flush; the buffer is capped.
        }
    }

    fun discard() = synchronized(lock) { buffer.clear() }

    companion object {
        const val MAX_BUFFERED = 100
    }
}
