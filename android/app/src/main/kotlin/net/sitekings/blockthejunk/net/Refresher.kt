package net.sitekings.blockthejunk.net

import net.sitekings.blockthejunk.core.CommunityBlocklistCache
import net.sitekings.blockthejunk.core.Numbers
import net.sitekings.blockthejunk.data.Repository
import java.time.Instant

/**
 * Downloads the community blocklist and suspected-spam labels. Only GET /v1/blocklist and GET /v1/screening/labels,
 * and only for the options the user turned on. The screening service never calls this: it reads what was saved.
 */
class Refresher(
    private val repo: Repository,
    private val client: CommunityClient,
    private val telemetry: Telemetry? = null,
    private val clock: () -> Instant = { Instant.now() },
) {
    data class Result(val communityFailed: Boolean, val labelsFailed: Boolean, val communityCount: Int, val labelCount: Int) {
        val ok get() = !communityFailed && !labelsFailed
    }

    fun refresh(force: Boolean): Result {
        val now = clock().epochSecond
        val settings = repo.settings()
        var communityFailed = false
        var labelsFailed = false

        if (settings.blockCommunityNumbers) {
            val cache = repo.communityBlocklist()
            if (force || cache.isStale(now)) {
                try {
                    val list = client.blocklist()
                    // Lists that are not tagged "confirmed" are refused: they predate the review requirement.
                    val confirmed = list.confirmedNumbers ?: throw CommunityFailure.Server(200)
                    val numbers = Numbers.merge(confirmed.mapNotNull(Numbers::phoneNumber))
                    repo.saveCommunityBlocklist(CommunityBlocklistCache(numbers, now))
                    telemetry?.record("blocklist_refreshed", mapOf("count" to TelemetryPolicy.countBucket(numbers.size)))
                } catch (_: CommunityFailure) {
                    communityFailed = true
                    telemetry?.record("error", mapOf("area" to "blocklist"))
                }
            }
        }

        if (settings.identifySuspectedSpam) {
            val expiresAt = repo.labels()?.second ?: 0L
            if (force || expiresAt <= now) {
                try {
                    val labels = client.screeningLabels()
                    repo.saveLabels(labels.numbers.mapNotNull(Numbers::phoneNumber), labels.expiresAt)
                } catch (_: CommunityFailure) {
                    labelsFailed = true
                }
            }
        }

        // Presence counts active installs. Only while usage statistics are on, and only with its own random token.
        if (settings.shareUsage) {
            try {
                client.recordDevicePresence(repo.installId(Repository.PRESENCE_ID))
            } catch (_: CommunityFailure) {
            }
        }
        return Result(communityFailed, labelsFailed, repo.communityBlocklist().numbers.size, repo.activeLabels(now).size)
    }
}
