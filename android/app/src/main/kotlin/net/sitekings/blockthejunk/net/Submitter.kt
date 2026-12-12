package net.sitekings.blockthejunk.net

import net.sitekings.blockthejunk.core.Corroboration
import net.sitekings.blockthejunk.data.Repository

/** Sends only reports queued with consent. Failures stay in the encrypted vault. */
class Submitter(private val repo: Repository, private val client: CommunityClient, private val telemetry: Telemetry? = null) {
    private val drainLock = Any()

    /** Retries the queue. Stops at the first connectivity or rate-limit failure. */
    fun drain() = synchronized(drainLock) {
        if (repo.discardQueuedIfOptedOut()) return@synchronized
        val installId by lazy { repo.installId() }
        for (queued in repo.queue()) {
            val item = repo.prepareSubmission(queued.reportId) ?: continue
            try {
                val result = client.submit(item, installId)
                repo.recordShared(item.reportId, result.id)
                repo.saveCorroboration(item.address, Corroboration(result.reports, result.distinctReporters))
                telemetry?.record("community_submit", mapOf("result" to "shared", "kind" to item.kind))
            } catch (failure: CommunityFailure) {
                if (!failure.isRetryable) {
                    repo.recordRejected(item.reportId)
                    telemetry?.record("community_submit", mapOf("result" to "rejected", "kind" to item.kind))
                } else {
                    repo.recordFailure(item.reportId)
                    telemetry?.record("community_submit", mapOf("result" to if (failure == CommunityFailure.RateLimited) "rate_limited" else "queued", "kind" to item.kind))
                    if (failure == CommunityFailure.Offline || failure == CommunityFailure.RateLimited) return@synchronized
                }
            }
        }
    }

    /** Prevent a send from racing a successful server-side reset of the same install. */
    fun resetSharedData() = changeStoredData {
        repo.existingInstallId()?.let(client::deleteInstall)
        repo.clearCommunitySubmissions()
        repo.clearCorroboration()
        repo.clearInstallId()
    }

    fun eraseAll() = changeStoredData { repo.eraseAll() }

    private fun changeStoredData(change: () -> Unit) = synchronized(drainLock) {
        if (telemetry == null) change() else telemetry.clearAfter(change)
    }
}
