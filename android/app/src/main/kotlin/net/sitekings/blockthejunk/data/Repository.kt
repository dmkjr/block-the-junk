package net.sitekings.blockthejunk.data

import net.sitekings.blockthejunk.core.BlockedPrefixes
import net.sitekings.blockthejunk.core.CommunityBlocklistCache
import net.sitekings.blockthejunk.core.CommunitySettings
import net.sitekings.blockthejunk.core.CommunityStatus
import net.sitekings.blockthejunk.core.Corroboration
import net.sitekings.blockthejunk.core.InstallIds
import net.sitekings.blockthejunk.core.Intake
import net.sitekings.blockthejunk.core.JunkReport
import net.sitekings.blockthejunk.core.ListBackup
import net.sitekings.blockthejunk.core.MessageFilterLists
import net.sitekings.blockthejunk.core.MessageFilter
import net.sitekings.blockthejunk.core.MessageFilterSettings
import net.sitekings.blockthejunk.core.NumberListCodec
import net.sitekings.blockthejunk.core.NumberSet
import net.sitekings.blockthejunk.core.Numbers
import net.sitekings.blockthejunk.core.Profile
import net.sitekings.blockthejunk.core.ScreenedCall
import net.sitekings.blockthejunk.core.ScreeningLists
import net.sitekings.blockthejunk.core.Vault
import net.sitekings.blockthejunk.net.QueuedSubmission
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant

/**
 * Everything the app keeps on the device. [secure] holds the profile, evidence, settings, history and the retry queue
 * (encrypted); [plain] holds the public community lists, which carry no personal data.
 * The screening service reads through this class without any network access.
 */
class Repository(private val secure: KeyValueStore, private val plain: KeyValueStore, private val clock: () -> Instant = { Instant.now() }) {
    private val lock = Any()

    // region Corroboration

    /** What the community database said about each address this phone shared, kept to show on log rows. */
    fun corroboration(): Map<String, Corroboration> = synchronized(lock) {
        Corroboration.mapFromJson(secure.get(CORROBORATION)?.let { String(it) })
    }

    fun saveCorroboration(address: String, value: Corroboration) = synchronized(lock) {
        // Bounded so it can't grow without limit; the newest answers are kept.
        val next = (corroboration() - address + (address to value)).entries.toList().takeLast(MAX_CORROBORATION).associate { it.toPair() }
        secure.put(CORROBORATION, Corroboration.mapToJson(next).toByteArray())
    }

    fun clearCorroboration() = synchronized(lock) { secure.put(CORROBORATION, null) }

    // endregion

    // region Settings and profile

    fun settings(): CommunitySettings = synchronized(lock) { readSettings() }

    private fun readSettings(): CommunitySettings =
        secure.get(SETTINGS)?.let { runCatching { CommunitySettings.fromJson(JSONObject(String(it))) }.getOrNull() } ?: CommunitySettings()

    fun updateSettings(change: (CommunitySettings) -> CommunitySettings): CommunitySettings = synchronized(lock) {
        val next = change(readSettings())
        secure.put(SETTINGS, next.toJson().toString().toByteArray())
        next
    }

    fun filterSettings(): MessageFilterSettings = synchronized(lock) {
        secure.get(FILTER)?.let { runCatching { MessageFilterSettings.fromJson(JSONObject(String(it))) }.getOrNull() } ?: MessageFilterSettings()
    }

    fun saveFilterSettings(value: MessageFilterSettings) = synchronized(lock) { secure.put(FILTER, value.toJson().toString().toByteArray()) }

    var setupDone: Boolean
        get() = plain.get(SETUP_DONE) != null
        set(value) = plain.put(SETUP_DONE, if (value) byteArrayOf(1) else null)

    // endregion

    // region Evidence

    fun vault(): Vault = synchronized(lock) { readVault() }

    private fun readVault(): Vault =
        secure.get(VAULT)?.let { runCatching { Vault.fromJson(JSONObject(String(it))) }.getOrNull() } ?: Vault()

    private fun writeVault(vault: Vault) = secure.put(VAULT, vault.toJson().toString().toByteArray())

    fun saveProfile(profile: Profile) = synchronized(lock) { writeVault(readVault().copy(profile = profile)) }

    fun addReport(raw: String, hint: String, note: String, source: String): JunkReport = synchronized(lock) {
        val parsed = Intake.parse(raw, hint)
        val report = JunkReport(
            id = java.util.UUID.randomUUID().toString().uppercase(), createdAt = clock().truncatedTo(java.time.temporal.ChronoUnit.SECONDS),
            kind = parsed.kind, address = parsed.address, body = parsed.text, note = note, source = source,
        )
        val vault = readVault()
        writeVault(vault.copy(reports = listOf(report) + vault.reports))
        report
    }

    fun report(id: String): JunkReport? = vault().reports.firstOrNull { it.id == id }

    /** Applies a change to one stored report, reading the latest data first. */
    fun modifyReport(id: String, change: (JunkReport) -> JunkReport): Unit = synchronized(lock) {
        val vault = readVault()
        if (vault.reports.none { it.id == id }) return
        writeVault(vault.copy(reports = vault.reports.map { if (it.id == id) change(it) else it }))
    }

    /** Evidence that was shared or filed is hidden and kept; an unsubmitted entry is deleted. Returns true when it was deleted. */
    fun removeFromLog(id: String): Boolean = synchronized(lock) {
        val vault = readVault()
        val report = vault.reports.firstOrNull { it.id == id } ?: return false
        if (!report.retainsSubmission) {
            writeVault(vault.copy(reports = vault.reports.filter { it.id != id }))
            true
        } else {
            writeVault(vault.copy(reports = vault.reports.map { if (it.id == id) it.copy(hiddenFromLog = true) else it }))
            false
        }
    }

    /** Adds reports from a backup, keeping what is already here. Returns how many were new. */
    fun mergeReports(reports: List<JunkReport>): Int = synchronized(lock) {
        val vault = readVault()
        val known = vault.reports.map { it.id }.toSet()
        val added = reports.filter { it.id !in known }
        if (added.isEmpty()) return 0
        writeVault(vault.copy(reports = (vault.reports + added).sortedByDescending { it.createdAt }))
        added.size
    }

    /** Adds a backup's lists to this device's. Returns how many reports were new. */
    fun restore(backup: ListBackup): Int = synchronized(lock) {
        updateSettings { s ->
            s.copy(
                personallyBlockedCallNumbers = s.personallyBlockedCallNumbers + backup.blockedNumbers.filter(Numbers::isBlockable),
                allowedCallNumbers = s.allowedCallNumbers + backup.allowedNumbers.filter(Numbers::isBlockable),
                blockedPrefixes = (s.blockedPrefixes + backup.blockedPrefixes.filter { BlockedPrefixes.parse(it.toString()) == it }).sorted().take(BlockedPrefixes.MAX_COUNT).toSet(),
            )
        }
        var filter = filterSettings()
        backup.keywords.forEach { word -> filter = filter.addKeyword(word) ?: filter }
        saveFilterSettings(filter)
        mergeReports(backup.reports)
    }

    fun backup(): ListBackup {
        val s = settings()
        return ListBackup(
            reports = vault().reports, blockedNumbers = s.personallyBlockedCallNumbers.sorted(), allowedNumbers = s.allowedCallNumbers.sorted(),
            blockedPrefixes = s.blockedPrefixes.sorted(), keywords = filterSettings().keywords,
        )
    }

    // endregion

    // region Lists from the community

    fun communityBlocklist(): CommunityBlocklistCache = synchronized(lock) {
        val decoded = plain.get(COMMUNITY)?.let(NumberListCodec::decode) ?: return CommunityBlocklistCache.EMPTY
        CommunityBlocklistCache(decoded.numbers.toList(), decoded.epochSeconds)
    }

    fun saveCommunityBlocklist(cache: CommunityBlocklistCache) = synchronized(lock) {
        plain.put(COMMUNITY, NumberListCodec.encode(Numbers.merge(cache.numbers), cache.fetchedAt))
    }

    /** Suspected-spam labels and when they expire. Null when nothing was downloaded. */
    fun labels(): Pair<List<Long>, Long>? = synchronized(lock) {
        val decoded = plain.get(LABELS)?.let(NumberListCodec::decode) ?: return null
        decoded.numbers.toList() to decoded.epochSeconds
    }

    fun saveLabels(numbers: Collection<Long>, expiresAt: Long) = synchronized(lock) {
        plain.put(LABELS, NumberListCodec.encode(Numbers.merge(numbers), expiresAt))
    }

    /** Labels that have not expired, so a stale list never marks a number. */
    fun activeLabels(now: Long = clock().epochSecond): List<Long> = labels()?.takeIf { it.second > now }?.first ?: emptyList()

    /** Loads what the screening decision needs. No network. */
    fun screeningLists(): ScreeningLists = synchronized(lock) {
        val s = readSettings()
        ScreeningLists(
            settings = s,
            reported = NumberSet(Numbers.localNumbers(readVault().reports)),
            community = if (s.blockCommunityNumbers) NumberSet(communityBlocklist().numbers) else NumberSet.EMPTY,
            suspected = if (s.identifySuspectedSpam) NumberSet(activeLabels()) else NumberSet.EMPTY,
        )
    }

    /** Lists for the "check this text" tool. */
    fun messageLists(): MessageFilterLists {
        val s = settings()
        val lists = screeningLists()
        return MessageFilterLists(
            allowed = s.allowedCallNumbers,
            blocked = s.personallyBlockedCallNumbers + lists.reported.toList() + lists.community.toList(),
            suspected = lists.suspected.toList().toSet(),
            prefixes = s.blockedPrefixes,
            reportedSenders = vault().reports.filter { it.kind == "text" }.map { MessageFilter.normalize(it.address) }.toSet(),
        )
    }

    // endregion

    // region Anonymous IDs

    fun existingInstallId(key: String = INSTALL_ID): String? = synchronized(lock) {
        secure.get(key)?.let { String(it) }?.takeIf(InstallIds::isValid)
    }

    /** Creates the random ID the first time it is needed. */
    fun installId(key: String = INSTALL_ID): String = synchronized(lock) { existingInstallId(key) ?: regenerateInstallId(key) }

    fun regenerateInstallId(key: String = INSTALL_ID): String = synchronized(lock) {
        InstallIds.newId().also { secure.put(key, it.toByteArray()) }
    }

    fun clearInstallId(key: String = INSTALL_ID) = synchronized(lock) { secure.put(key, null) }

    // endregion

    // region Retry queue

    fun queue(): List<QueuedSubmission> = synchronized(lock) { readQueue() }

    private fun readQueue(): List<QueuedSubmission> {
        val data = secure.get(QUEUE) ?: return emptyList()
        return runCatching {
            val array = JSONArray(String(data))
            (0 until array.length()).map { QueuedSubmission.fromJson(array.getJSONObject(it)) }
        }.getOrDefault(emptyList())
    }

    private fun mutateQueue(change: (MutableList<QueuedSubmission>) -> Unit) = synchronized(lock) {
        val items = readQueue().toMutableList()
        change(items)
        secure.put(QUEUE, if (items.isEmpty()) null else JSONArray().also { a -> items.forEach { a.put(it.toJson()) } }.toString().toByteArray())
    }

    fun enqueue(report: JunkReport) = mutateQueue { items ->
        items.removeAll { it.reportId == report.id }
        items += QueuedSubmission(report.id, report.kind.lowercase(), report.address, report.body, report.createdAt)
        if (items.size > MAX_QUEUE) repeat(items.size - MAX_QUEUE) { items.removeAt(0) }
    }

    fun dequeue(reportId: String) = mutateQueue { items -> items.removeAll { it.reportId == reportId } }

    /** Counts a failed attempt; returns false when the item was dropped for good. */
    fun recordFailure(reportId: String): Boolean {
        var kept = true
        mutateQueue { items ->
            val i = items.indexOfFirst { it.reportId == reportId }
            if (i < 0) return@mutateQueue
            items[i] = items[i].copy(attempts = items[i].attempts + 1)
            if (items[i].attempts >= MAX_ATTEMPTS) {
                items.removeAt(i)
                kept = false
            }
        }
        return kept
    }

    fun clearQueue() = mutateQueue { it.clear() }

    // endregion

    // region Screened-call history

    fun callHistory(): List<ScreenedCall> = synchronized(lock) { readHistory() }

    private fun readHistory(): List<ScreenedCall> {
        val data = secure.get(HISTORY) ?: return emptyList()
        return runCatching {
            val array = JSONArray(String(data))
            (0 until array.length()).map { ScreenedCall.fromJson(array.getJSONObject(it)) }
        }.getOrDefault(emptyList())
    }

    /** Newest first, capped. A no-op unless the user keeps history. */
    fun appendCall(call: ScreenedCall): Unit = synchronized(lock) {
        if (!readSettings().keepCallHistory) return
        val next = (listOf(call) + readHistory()).take(ScreenedCall.MAX)
        secure.put(HISTORY, JSONArray().also { a -> next.forEach { a.put(it.toJson()) } }.toString().toByteArray())
    }

    fun clearCallHistory() = synchronized(lock) { secure.put(HISTORY, null) }

    // endregion

    /** Deletes everything this app keeps on the device. */
    fun eraseAll() = synchronized(lock) {
        listOf(SETTINGS, FILTER, VAULT, INSTALL_ID, PRESENCE_ID, QUEUE, HISTORY, CORROBORATION).forEach { secure.put(it, null) }
        listOf(COMMUNITY, LABELS, SETUP_DONE).forEach { plain.put(it, null) }
    }

    companion object {
        const val SETTINGS = "settings"
        const val FILTER = "message-filter"
        const val VAULT = "vault"
        const val INSTALL_ID = "install_id"
        const val PRESENCE_ID = "device_presence_id"
        const val QUEUE = "submission_queue"
        const val HISTORY = "screened-calls"
        const val CORROBORATION = "community-corroboration.v1"
        const val MAX_CORROBORATION = 500
        const val COMMUNITY = "community-blocklist.v2"
        const val LABELS = "screening-labels.v1"
        const val SETUP_DONE = "setup-done"
        const val MAX_QUEUE = 200
        const val MAX_ATTEMPTS = 20

        fun forTesting() = Repository(MemoryStore(), MemoryStore())
    }
}
