package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.CommunityNotSharedReason
import net.sitekings.blockthejunk.core.CommunityStatus
import net.sitekings.blockthejunk.core.Destination
import net.sitekings.blockthejunk.core.Vault
import net.sitekings.blockthejunk.data.MemoryStore
import net.sitekings.blockthejunk.net.QueuedSubmission
import org.json.JSONArray
import net.sitekings.blockthejunk.core.Numbers
import net.sitekings.blockthejunk.data.Repository
import net.sitekings.blockthejunk.net.CommunityClient
import net.sitekings.blockthejunk.net.CommunityFailure
import net.sitekings.blockthejunk.net.Refresher
import net.sitekings.blockthejunk.net.Submitter
import net.sitekings.blockthejunk.net.Telemetry
import net.sitekings.blockthejunk.net.TelemetryPolicy
import net.sitekings.blockthejunk.net.HttpResponse
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

private const val CONFIRMED = """{"generated_at":1764100000,"threshold":3,"policy":"confirmed","count":2,"numbers":["+18005550000","+18435551234"]}"""
private const val LABELS = """{"numbers":["+12125550100","+18435550182"],"expires_at":1800003600}"""
private val NOW = Instant.ofEpochSecond(1_800_000_000)

class ClientTest {
    @Test fun requestsUseHttpsAndContractPaths() {
        val client = CommunityClient(FakeTransport.json(body = "{}"))
        val lookup = client.makeRequest("GET", "/v1/lookup", mapOf("address" to "+18435550100"))
        assertEquals("https://junk.sitekings.net/v1/lookup?address=%2B18435550100", lookup.url)
        val delete = client.makeRequest("DELETE", "/v1/installs/abc")
        assertEquals("DELETE", delete.method)
        assertEquals("https://junk.sitekings.net/v1/installs/abc", delete.url)
        assertThrows(CommunityFailure.Rejected::class.java) { CommunityClient(FakeTransport.json(body = "{}"), baseUrl = "http://junk.sitekings.net").makeRequest("GET", "/health") }
    }

    @Test fun blocklistRequiresTheConfirmedPolicy() {
        assertEquals(listOf("+18005550000", "+18435551234"), CommunityClient(FakeTransport.json(body = CONFIRMED)).blocklist().confirmedNumbers)
        val legacy = """{"generated_at":1,"threshold":3,"count":1,"numbers":["+18005550000"]}"""
        assertNull(CommunityClient(FakeTransport.json(body = legacy)).blocklist().confirmedNumbers)
        val other = """{"generated_at":1,"threshold":3,"policy":"all","count":1,"numbers":["+18005550000"]}"""
        assertNull(CommunityClient(FakeTransport.json(body = other)).blocklist().confirmedNumbers)
    }

    @Test fun failuresAreClassified() {
        assertEquals(CommunityFailure.Offline, assertThrows(CommunityFailure::class.java) { CommunityClient(FakeTransport.offline()).blocklist() })
        assertEquals(CommunityFailure.RateLimited, assertThrows(CommunityFailure::class.java) { CommunityClient(FakeTransport.json(429, "{}")).blocklist() })
        val rejected = assertThrows(CommunityFailure.Rejected::class.java) { CommunityClient(FakeTransport.json(400, """{"error":"Bad address."}""")).blocklist() }
        assertEquals("Bad address.", rejected.message)
        assertFalse(rejected.isRetryable)
        assertTrue(assertThrows(CommunityFailure.Server::class.java) { CommunityClient(FakeTransport.json(503, "")).blocklist() }.isRetryable)
        assertThrows(CommunityFailure.Server::class.java) { CommunityClient(FakeTransport.json(200, "<html>")).blocklist() }
    }

    @Test fun reportBodyMatchesTheContract() {
        val transport = FakeTransport.json(body = """{"id":5,"address":"+18435550100","kind":"call","reports":7,"distinct_reporters":4}""")
        val result = CommunityClient(transport, appVersion = "1.0.0").submit(
            QueuedSubmission("6F9619FF-8B86-4011-B42D-00C04FC964FF", "call", "+18435550100", "x".repeat(5000), NOW), "uuid",
        )
        assertEquals(5, result.id)
        val sent = JSONObject(transport.requests.single().body!!)
        assertEquals(setOf("install_id", "client_report_id", "kind", "address", "body", "occurred_at", "app_version"), sent.keys().asSequence().toSet())
        assertEquals(4000, sent.getString("body").length)
        assertEquals("6f9619ff-8b86-4011-b42d-00c04fc964ff", sent.getString("client_report_id"))
        assertEquals("POST", transport.requests.single().method)
    }
}

class RefresherTest {
    private fun repo(change: (net.sitekings.blockthejunk.core.CommunitySettings) -> net.sitekings.blockthejunk.core.CommunitySettings = { it }) =
        Repository(net.sitekings.blockthejunk.data.MemoryStore(), net.sitekings.blockthejunk.data.MemoryStore()) { NOW }.also { it.updateSettings(change) }

    private fun router() = FakeTransport { request ->
        when (request.url.substringBefore("?").removePrefix("https://junk.sitekings.net")) {
            "/v1/blocklist" -> HttpResponse(200, CONFIRMED)
            "/v1/screening/labels" -> HttpResponse(200, LABELS)
            else -> HttpResponse(500, "unexpected")
        }
    }

    @Test fun defaultsOnlyFetchLabelsAndNeverWrite() {
        val transport = router()
        val repo = repo()
        val result = Refresher(repo, CommunityClient(transport), clock = { NOW }).refresh(force = true)
        assertTrue(result.ok)
        assertEquals(listOf("GET /v1/screening/labels"), transport.requests.map { it.method + " " + it.url.removePrefix("https://junk.sitekings.net") })
        assertEquals(listOf(12125550100L, 18435550182L), repo.labels()!!.first)
        assertEquals(1_800_003_600L, repo.labels()!!.second)
        assertTrue(repo.communityBlocklist().numbers.isEmpty())
    }

    @Test fun communityBlockingFetchesTheConfirmedList() {
        val transport = router()
        val repo = repo { it.copy(blockCommunityNumbers = true) }
        Refresher(repo, CommunityClient(transport), clock = { NOW }).refresh(force = true)
        assertEquals(setOf("GET /v1/blocklist", "GET /v1/screening/labels"), transport.requests.map { it.method + " " + it.url.removePrefix("https://junk.sitekings.net") }.toSet())
        assertEquals(listOf(18005550000L, 18435551234L), repo.communityBlocklist().numbers)
        assertEquals(NOW.epochSecond, repo.communityBlocklist().fetchedAt)
    }

    @Test fun anUntaggedListIsRefusedAndKeepsNothing() {
        val transport = FakeTransport { HttpResponse(200, """{"generated_at":1,"threshold":3,"count":1,"numbers":["+18005550000"]}""") }
        val repo = repo { it.copy(blockCommunityNumbers = true, identifySuspectedSpam = false) }
        val result = Refresher(repo, CommunityClient(transport), clock = { NOW }).refresh(force = true)
        assertTrue(result.communityFailed)
        assertTrue(repo.communityBlocklist().numbers.isEmpty())
    }

    @Test fun nothingIsFetchedWhenEverythingIsOff() {
        val transport = router()
        val repo = repo { it.copy(identifySuspectedSpam = false) }
        Refresher(repo, CommunityClient(transport), clock = { NOW }).refresh(force = true)
        assertTrue(transport.requests.isEmpty())
    }

    @Test fun freshListsAreNotFetchedAgainUnlessForced() {
        val transport = router()
        val repo = repo { it.copy(blockCommunityNumbers = true) }
        val refresher = Refresher(repo, CommunityClient(transport), clock = { NOW })
        refresher.refresh(force = true)
        transport.requests.clear()
        refresher.refresh(force = false)
        assertTrue(transport.requests.isEmpty())
        // Labels respect their expiry: once they lapse they are fetched again.
        Refresher(repo, CommunityClient(transport), clock = { Instant.ofEpochSecond(1_800_003_601) }).refresh(force = false)
        assertEquals(listOf("/v1/screening/labels"), transport.requests.map { it.url.removePrefix("https://junk.sitekings.net") }.filter { it.startsWith("/v1/screening") })
    }

    @Test fun networkFailureKeepsThePreviousListsAndReportsIt() {
        val repo = repo { it.copy(blockCommunityNumbers = true) }
        repo.saveCommunityBlocklist(net.sitekings.blockthejunk.core.CommunityBlocklistCache(listOf(18005550000L), 1))
        val result = Refresher(repo, CommunityClient(FakeTransport.offline()), clock = { NOW }).refresh(force = true)
        assertTrue(result.communityFailed && result.labelsFailed)
        assertEquals(listOf(18005550000L), repo.communityBlocklist().numbers)
    }
}

class SubmitterTest {
    private fun repo(share: Boolean) = Repository(net.sitekings.blockthejunk.data.MemoryStore(), net.sitekings.blockthejunk.data.MemoryStore()) { NOW }
        .also { r -> r.updateSettings { it.copy(shareCommunityReports = share) } }

    private val ok = """{"id":9,"address":"+18435550100","kind":"call","reports":1,"distinct_reporters":1}"""

    @Test fun nothingLeavesThePhoneByDefault() {
        val transport = FakeTransport.json(body = ok)
        val repo = repo(share = false)
        val saved = repo.addReport("8435550100", "call", "", "app")
        Submitter(repo, CommunityClient(transport)).drain()
        assertEquals(CommunityStatus.NOT_SHARED, repo.report(saved.id)?.community)
        assertEquals(CommunityNotSharedReason.SHARING_OFF, repo.report(saved.id)?.communityNotSharedReason)
        assertTrue(transport.requests.isEmpty())
        assertNull("No anonymous ID until sharing is used", repo.existingInstallId())
    }

    @Test fun optedInReportsAreSentAndMarkedShared() {
        val transport = FakeTransport.json(body = ok)
        val repo = repo(share = true)
        val saved = repo.addReport("8435550100", "call", "", "app")
        Submitter(repo, CommunityClient(transport)).drain()
        assertEquals(CommunityStatus.SHARED, repo.report(saved.id)?.community)
        assertEquals(9, repo.report(saved.id)!!.remoteId)
        assertNotNull(repo.existingInstallId())
        assertTrue(repo.queue().isEmpty())
    }

    @Test fun offlineReportsWaitInTheQueueAndSendLater() {
        val repo = repo(share = true)
        val saved = repo.addReport("8435550100", "call", "", "app")
        val offline = Submitter(repo, CommunityClient(FakeTransport.offline()))
        offline.drain()
        assertEquals(CommunityStatus.WAITING, repo.report(saved.id)?.community)
        assertEquals(1, repo.queue().size)
        val back = FakeTransport.json(body = ok)
        Submitter(repo, CommunityClient(back)).drain()
        assertEquals(CommunityStatus.SHARED, repo.report(saved.id)!!.community)
        assertEquals(1, back.requests.size)
    }

    @Test fun turningSharingOffForgetsWhatWaits() {
        val repo = repo(share = true)
        val saved = repo.addReport("8435550100", "call", "", "app")
        Submitter(repo, CommunityClient(FakeTransport.offline())).drain()
        repo.setCommunitySharing(false)
        val transport = FakeTransport.json(body = ok)
        Submitter(repo, CommunityClient(transport)).drain()
        assertTrue(transport.requests.isEmpty())
        assertEquals(CommunityStatus.NOT_SHARED, repo.report(saved.id)!!.community)
        assertTrue(repo.queue().isEmpty())
    }

    @Test fun rejectedReportsAreDroppedAndNotRetried() {
        val repo = repo(share = true)
        val saved = repo.addReport("8435550100", "call", "", "app")
        Submitter(repo, CommunityClient(FakeTransport.json(400, """{"error":"No."}"""))).drain()
        assertEquals(CommunityStatus.NOT_SHARED, repo.report(saved.id)?.community)
        assertEquals(CommunityNotSharedReason.REJECTED, repo.report(saved.id)?.communityNotSharedReason)
        assertTrue(repo.queue().isEmpty())
    }

    @Test fun queueKeepsOrderAndDropsAfterMaxAttempts() {
        val repo = repo(share = true)
        val first = repo.addReport("8435550100", "call", "warranty", "app")
        val second = repo.addReport("8435550101", "text", "prize", "app")
        assertFalse(repo.shareEarlierReport(first.id))
        assertEquals(listOf(first.id, second.id), repo.queue().map { it.reportId })
        assertTrue(repo.recordFailure(second.id))
        assertEquals(1, repo.queue().last().attempts)
        repeat(Repository.MAX_ATTEMPTS - 2) { assertTrue(repo.recordFailure(second.id)) }
        assertFalse(repo.recordFailure(second.id))
        assertEquals(listOf(first.id), repo.queue().map { it.reportId })
        assertEquals(CommunityNotSharedReason.RETRY_EXPIRED, repo.report(second.id)?.communityNotSharedReason)
    }

    @Test fun enablingSharingNeverSubmitsOldPrivateReportsWithoutPerEntryConfirmation() {
        val repo = repo(share = false)
        val chosen = repo.addReport("8435550100", "call", "private note", "app")
        val kept = repo.addReport("8435550101", "call", "", "app")
        val transport = FakeTransport.json(body = ok)
        val submitter = Submitter(repo, CommunityClient(transport))

        repo.setCommunitySharing(true)
        submitter.drain()
        assertTrue(transport.requests.isEmpty())
        assertTrue(repo.shareEarlierReport(chosen.id))
        assertFalse(repo.shareEarlierReport(chosen.id))
        submitter.drain()
        assertFalse(repo.shareEarlierReport(chosen.id))
        assertEquals(CommunityStatus.NOT_SHARED, repo.report(kept.id)?.community)
        val submitted = JSONObject(transport.requests.single().body!!)
        assertEquals(chosen.id.lowercase(), submitted.getString("client_report_id"))
        assertFalse(submitted.toString().contains("private note"))
    }

    @Test fun sharingRevokedWhileOfflineNeedsFreshConfirmation() {
        val repo = repo(share = false)
        val report = repo.addReport("8435550100", "call", "", "app")
        repo.setCommunitySharing(true)
        assertTrue(repo.shareEarlierReport(report.id))
        Submitter(repo, CommunityClient(FakeTransport.offline())).drain()
        repo.setCommunitySharing(false)
        assertEquals(CommunityNotSharedReason.SHARING_TURNED_OFF, repo.report(report.id)?.communityNotSharedReason)
        repo.setCommunitySharing(true)
        val transport = FakeTransport.json(body = ok)
        Submitter(repo, CommunityClient(transport)).drain()
        assertTrue(transport.requests.isEmpty())
        assertTrue(repo.shareEarlierReport(report.id))
    }

    @Test fun unsupportedSenderAndMissingSenderStayLocal() {
        val repo = repo(share = true)
        val missing = repo.addReport("Just a voicemail", "call", "", "app")
        val international = repo.addReport("+44 20 7123 4567", "call", "", "app")
        assertEquals(CommunityNotSharedReason.NO_SENDER, missing.communityNotSharedReason)
        assertEquals(CommunityNotSharedReason.UNSUPPORTED_SENDER, international.communityNotSharedReason)
        assertTrue(repo.queue().isEmpty())
    }

    @Test fun confirmationCanQueueAtMostOneRequestAcrossRetries() {
        val repo = repo(share = false)
        val report = repo.addReport("8435550100", "call", "", "app")
        repo.setCommunitySharing(true)
        assertTrue(repo.shareEarlierReport(report.id))
        val first = FakeTransport.json(503, "{}")
        val second = FakeTransport.json(body = ok)
        Submitter(repo, CommunityClient(first)).drain()
        Submitter(repo, CommunityClient(second)).drain()
        assertEquals(
            JSONObject(first.requests.single().body!!).getString("client_report_id"),
            JSONObject(second.requests.single().body!!).getString("client_report_id"),
        )
        assertEquals(CommunityStatus.SHARED, repo.report(report.id)?.community)
    }
    @Test fun privacyResetDropsQueuedReportsAndClearsReceipts() {
        val repo = repo(share = true)
        val shared = repo.addReport("8435550100", "call", "", "app")
        val transport = FakeTransport { request ->
            if (request.method == "DELETE") HttpResponse(200, "{}") else HttpResponse(200, ok)
        }
        val submitter = Submitter(repo, CommunityClient(transport))
        submitter.drain()
        val pending = repo.addReport("8435550101", "call", "", "app")
        submitter.resetSharedData()
        submitter.drain()
        assertEquals(listOf("POST", "DELETE"), transport.requests.map { it.method })
        assertNull(repo.existingInstallId())
        assertTrue(repo.queue().isEmpty())
        assertEquals(CommunityNotSharedReason.RESET, repo.report(shared.id)?.communityNotSharedReason)
        assertEquals(CommunityNotSharedReason.RESET, repo.report(pending.id)?.communityNotSharedReason)
    }

    @Test fun localEraseWaitsForSubmissionAndClearsItsReceiptsAndTelemetry() {
        val repo = repo(share = true)
        repo.updateSettings { it.copy(shareUsage = true) }
        repo.addReport("8435550100", "call", "", "app")
        val sending = CountDownLatch(1)
        val release = CountDownLatch(1)
        val erasing = CountDownLatch(1)
        val client = CommunityClient(FakeTransport {
            sending.countDown()
            check(release.await(5, TimeUnit.SECONDS))
            HttpResponse(200, ok)
        })
        val telemetry = Telemetry(client, { repo.settings().shareUsage }, { repo.installId() })
        val submitter = Submitter(repo, client, telemetry)
        val executor = Executors.newFixedThreadPool(2)
        try {
            val drain = executor.submit { submitter.drain() }
            assertTrue(sending.await(5, TimeUnit.SECONDS))
            val erase = executor.submit {
                erasing.countDown()
                submitter.eraseAll()
            }
            assertTrue(erasing.await(5, TimeUnit.SECONDS))
            assertThrows(TimeoutException::class.java) { erase.get(100, TimeUnit.MILLISECONDS) }
            release.countDown()
            drain.get(5, TimeUnit.SECONDS)
            erase.get(5, TimeUnit.SECONDS)
            assertTrue(repo.vault().reports.isEmpty())
            assertTrue(repo.corroboration().isEmpty())
            assertNull(repo.existingInstallId())
            assertEquals(0, telemetry.pending)
        } finally {
            release.countDown()
            executor.shutdownNow()
        }
    }

    @Test fun privacyResetWaitsForTelemetryAndDropsPendingEvents() {
        val repo = repo(share = true)
        repo.updateSettings { it.copy(shareUsage = true) }
        val sending = CountDownLatch(1)
        val release = CountDownLatch(1)
        val resetting = CountDownLatch(1)
        val transport = FakeTransport { request ->
            if (request.method == "POST") {
                sending.countDown()
                check(release.await(5, TimeUnit.SECONDS))
            }
            HttpResponse(200, "{}")
        }
        val client = CommunityClient(transport)
        val telemetry = Telemetry(client, { repo.settings().shareUsage }, { repo.installId() })
        val submitter = Submitter(repo, client, telemetry)
        telemetry.record("app_open")
        val executor = Executors.newFixedThreadPool(2)
        try {
            val flush = executor.submit { telemetry.flush() }
            assertTrue(sending.await(5, TimeUnit.SECONDS))
            telemetry.record("app_open")
            val reset = executor.submit {
                resetting.countDown()
                submitter.resetSharedData()
            }
            assertTrue(resetting.await(5, TimeUnit.SECONDS))
            assertThrows(TimeoutException::class.java) { reset.get(100, TimeUnit.MILLISECONDS) }
            release.countDown()
            flush.get(5, TimeUnit.SECONDS)
            reset.get(5, TimeUnit.SECONDS)
            assertEquals(0, telemetry.pending)
            telemetry.flush()
            assertEquals(listOf("POST", "DELETE"), transport.requests.map { it.method })
            assertNull(repo.existingInstallId())
        } finally {
            release.countDown()
            executor.shutdownNow()
        }
    }

    @Test fun failedPrivacyResetPreservesPendingTelemetryAndInstallId() {
        val repo = repo(share = true)
        val install = repo.installId()
        val client = CommunityClient(FakeTransport.offline())
        val telemetry = Telemetry(client, { true }, { repo.installId() })
        val submitter = Submitter(repo, client, telemetry)
        telemetry.record("app_open")

        assertThrows(CommunityFailure::class.java) { submitter.resetSharedData() }

        assertEquals(1, telemetry.pending)
        assertEquals(install, repo.existingInstallId())
    }

    @Test fun legacyQueueMigratesOnlyEntriesWithRecordedConsent() {
        val secure = MemoryStore()
        val repo = Repository(secure, MemoryStore()) { NOW }
        val consented = repo.addReport("8435550100", "call", "", "app")
        val oldPrivate = repo.addReport("8435550101", "call", "", "app")
        val abandoned = repo.addReport("8435550102", "call", "", "app")
        repo.updateSettings { it.copy(shareCommunityReports = true) }
        val oldVault = Vault(reports = listOf(
            consented.copy(community = CommunityStatus.WAITING),
            oldPrivate,
            abandoned.copy(community = CommunityStatus.WAITING),
        ))
        secure.put(Repository.VAULT, oldVault.toJson().toString().toByteArray())
        secure.put(
            Repository.QUEUE,
            JSONArray().put(QueuedSubmission(consented.id, consented.kind, consented.address, consented.body, NOW, 2).toJson()).toString().toByteArray(),
        )

        assertEquals(consented.id, repo.queue().single().reportId)
        assertEquals(2, repo.queue().single().attempts)
        assertEquals(CommunityStatus.NOT_SHARED, repo.report(oldPrivate.id)?.community)
        assertEquals(CommunityNotSharedReason.RETRY_EXPIRED, repo.report(abandoned.id)?.communityNotSharedReason)
        Submitter(repo, CommunityClient(FakeTransport.json(body = ok))).drain()
        assertNull(secure.get(Repository.QUEUE))
        assertEquals(CommunityStatus.SHARED, repo.report(consented.id)?.community)
    }

}

class TelemetryTest {
    @Test fun filingMetricMatchesServerContract() {
        val transport = FakeTransport.json(body = "{}")
        val telemetry = Telemetry(CommunityClient(transport), { true }, { "id" })
        for (destination in Destination.entries) telemetry.recordUserFilingConfirmation(destination)
        telemetry.flush()

        val events = JSONObject(transport.requests.single().body!!).getJSONArray("events")
        assertEquals(3, events.length())
        for ((index, destination) in listOf("fcc", "ftc", "stateAG").withIndex()) {
            val event = events.getJSONObject(index)
            assertEquals("agency_filing_recorded", event.getString("name"))
            assertEquals(destination, event.getJSONObject("props").getString("destination"))
            assertEquals("user_confirmed", event.getJSONObject("props").getString("receipt"))
        }
    }

    @Test fun unknownEventNamesAreDropped() {
        assertNull(TelemetryPolicy.sanitize("report_text", mapOf("kind" to "call")))
        assertNotNull(TelemetryPolicy.sanitize("report_saved", mapOf("kind" to "call")))
    }

    @Test fun propsAreFilteredToSafeAllowlistedValues() {
        val event = TelemetryPolicy.sanitize("report_saved", mapOf("kind" to "call", "address" to "+18435550100", "source" to "a@b.com", "result" to "https://x", "status" to "8435550100", "area" to "ok"))!!
        assertEquals(mapOf("kind" to "call", "area" to "ok"), event.props)
        assertEquals("2026-11-30T15:04:00Z", TelemetryPolicy.minuteStamp(Instant.parse("2026-11-30T15:04:59Z")))
    }

    @Test fun countBuckets() {
        assertEquals(listOf("0", "1-99", "100-999", "1k-10k", "10k+"), listOf(0, 5, 100, 1000, 10000).map(TelemetryPolicy::countBucket))
    }

    @Test fun disabledTelemetryRecordsNothing() {
        val transport = FakeTransport.json(body = """{"accepted":1}""")
        var on = false
        val telemetry = Telemetry(CommunityClient(transport), { on }, { "id" })
        telemetry.record("app_open")
        assertEquals(0, telemetry.pending)
        on = true
        telemetry.record("app_open")
        assertEquals(1, telemetry.pending)
        telemetry.flush()
        assertEquals(0, telemetry.pending)
        assertEquals("/v1/telemetry", transport.requests.single().url.removePrefix("https://junk.sitekings.net"))
        on = false
        telemetry.record("app_open")
        telemetry.flush()
        assertEquals(1, transport.requests.size)
    }

    @Test fun numbersNeverReachTheEvent() {
        assertEquals(null, Numbers.phoneNumber("x"))
        assertFalse(TelemetryPolicy.isSafe("+18435550100"))
    }
}
