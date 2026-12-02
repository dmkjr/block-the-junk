package net.sitekings.blockthejunk.net

import net.sitekings.blockthejunk.core.CommunityStatus
import net.sitekings.blockthejunk.core.Corroboration
import net.sitekings.blockthejunk.core.JunkReport
import net.sitekings.blockthejunk.data.Repository

/** Sends saved reports to the community database, but only while the user has opted in. Failures stay in the retry queue. */
class Submitter(private val repo: Repository, private val client: CommunityClient, private val telemetry: Telemetry? = null) {
    private val drainLock = Any()

    /** Call after a report is saved. Returns where it stands. */
    fun reportSaved(report: JunkReport): CommunityStatus {
        if (repo.report(report.id) == null) return CommunityStatus.NOT_SHARED
        val settings = repo.settings()
        if (!settings.communityEnabled || report.address == "unknown" || report.address.isEmpty()) {
            repo.modifyReport(report.id) { it.copy(community = CommunityStatus.NOT_SHARED) }
            return CommunityStatus.NOT_SHARED
        }
        repo.modifyReport(report.id) { it.copy(community = CommunityStatus.WAITING) }
        repo.enqueue(report)
        drain()
        return repo.report(report.id)?.community ?: CommunityStatus.WAITING
    }

    /** Retries everything in the queue. Stops at the first connection failure. */
    fun drain() = synchronized(drainLock) {
        if (!repo.settings().communityEnabled) {
            optOut()
            return@synchronized
        }
        val installId by lazy { repo.installId() }
        for (item in repo.queue()) {
            if (!repo.settings().communityEnabled) {
                optOut()
                return@synchronized
            }
            if (repo.report(item.reportId) == null) {
                repo.dequeue(item.reportId)
                continue
            }
            try {
                val result = client.submit(item, installId)
                repo.dequeue(item.reportId)
                repo.modifyReport(item.reportId) { it.copy(community = CommunityStatus.SHARED, remoteId = result.id) }
                repo.saveCorroboration(item.address, Corroboration(result.reports, result.distinctReporters))
                telemetry?.record("community_submit", mapOf("result" to "shared", "kind" to item.kind))
            } catch (failure: CommunityFailure) {
                if (!failure.isRetryable) {
                    repo.dequeue(item.reportId)
                    repo.modifyReport(item.reportId) { it.copy(community = CommunityStatus.NOT_SHARED) }
                    telemetry?.record("community_submit", mapOf("result" to "rejected", "kind" to item.kind))
                } else {
                    if (!repo.recordFailure(item.reportId)) {
                        repo.modifyReport(item.reportId) { it.copy(community = CommunityStatus.NOT_SHARED) }
                    }
                    telemetry?.record("community_submit", mapOf("result" to if (failure == CommunityFailure.RateLimited) "rate_limited" else "queued", "kind" to item.kind))
                    if (failure == CommunityFailure.Offline || failure == CommunityFailure.RateLimited) return@synchronized
                }
            }
        }
    }

    /** The community destination was turned off: forget anything still waiting. */
    fun optOut() {
        val waiting = repo.queue().map { it.reportId }
        repo.clearQueue()
        waiting.forEach { id -> repo.modifyReport(id) { it.copy(community = CommunityStatus.NOT_SHARED) } }
    }

    val pendingCount get() = repo.queue().size
}
