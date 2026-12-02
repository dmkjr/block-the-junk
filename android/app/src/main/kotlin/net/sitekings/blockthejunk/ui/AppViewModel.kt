package net.sitekings.blockthejunk.ui

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.sitekings.blockthejunk.App
import net.sitekings.blockthejunk.core.BackupException
import net.sitekings.blockthejunk.core.BlockedPrefixes
import net.sitekings.blockthejunk.core.CommunitySettings
import net.sitekings.blockthejunk.core.CommunityStatus
import net.sitekings.blockthejunk.core.Corroboration
import net.sitekings.blockthejunk.core.Destination
import net.sitekings.blockthejunk.core.JunkReport
import net.sitekings.blockthejunk.core.ListBackup
import net.sitekings.blockthejunk.core.QuickRoute
import net.sitekings.blockthejunk.core.MessageFilterSettings
import net.sitekings.blockthejunk.core.Profile
import net.sitekings.blockthejunk.core.ScreenedCall
import net.sitekings.blockthejunk.core.ScreeningEngine
import net.sitekings.blockthejunk.core.ScreeningLists
import net.sitekings.blockthejunk.core.Vault
import net.sitekings.blockthejunk.data.Repository
import net.sitekings.blockthejunk.net.CommunityClient
import net.sitekings.blockthejunk.net.CommunityFailure
import net.sitekings.blockthejunk.screening.RefreshWorker

sealed interface Screen {
    data object Setup : Screen
    data class Report(val prefill: String = "", val kind: String = "auto", val source: String = "app", val hint: String? = null) : Screen
    data class PickNumber(val numbers: List<String>) : Screen
    data class Detail(val id: String) : Screen
    data object Calls : Screen
    data class TextCheck(val prefill: String = "") : Screen
    data object Profile : Screen
    data object Destinations : Screen
    data object Privacy : Screen
    data object Backup : Screen
    data object About : Screen
}

enum class Tab(val title: String) { PROTECT("Protect"), LOG("Log"), YOU("You") }

class AppViewModel(application: Application) : AndroidViewModel(application) {
    private val app = application as App
    private val repo: Repository get() = app.repo

    var tab by mutableStateOf(Tab.PROTECT)
    val stack = mutableStateListOf<Screen>()

    var settings by mutableStateOf(CommunitySettings())
        private set
    var vault by mutableStateOf(Vault())
        private set
    var history by mutableStateOf<List<ScreenedCall>>(emptyList())
        private set
    var filter by mutableStateOf(MessageFilterSettings())
        private set
    var lists by mutableStateOf(ScreeningLists())
        private set
    var labelCount by mutableStateOf(0)
        private set
    var corroboration by mutableStateOf<Map<String, Corroboration>>(emptyMap())
        private set
    var pendingCount by mutableStateOf(0)
        private set
    var installIdPreview by mutableStateOf<String?>(null)
        private set
    var notice by mutableStateOf("")
    var busy by mutableStateOf(false)
        private set
    var loaded by mutableStateOf(false)
        private set
    var setupDone by mutableStateOf(true)
        private set

    init {
        reload()
    }

    // region Navigation

    fun push(screen: Screen) {
        notice = ""
        stack.add(screen)
    }

    fun pop() {
        if (stack.isNotEmpty()) stack.removeAt(stack.lastIndex)
    }

    /** Back button: true when it was handled by closing a screen. */
    fun back(): Boolean {
        if (stack.isEmpty()) return false
        pop()
        return true
    }

    fun openShared(text: String) = open(QuickRoute.CheckText(text))

    /** A launcher shortcut or a share lands here. Replaces whatever was open so the user sees the new request. */
    fun open(route: QuickRoute) {
        stack.clear()
        stack.add(
            when (route) {
                is QuickRoute.Report -> Screen.Report(route.prefill, route.kind, route.source, route.hint)
                is QuickRoute.PickNumber -> Screen.PickNumber(route.numbers)
                is QuickRoute.CheckText -> Screen.TextCheck(route.text)
            },
        )
    }

    // endregion

    fun reload() {
        viewModelScope.launch {
            val snapshot = withContext(Dispatchers.IO) {
                try {
                    Snapshot(
                        repo.settings(), repo.vault(), repo.callHistory(), repo.filterSettings(), repo.screeningLists(),
                        repo.activeLabels().size, repo.queue().size, repo.existingInstallId(), repo.setupDone, repo.corroboration(),
                    )
                } catch (_: Throwable) {
                    null
                }
            } ?: return@launch
            settings = snapshot.settings
            vault = snapshot.vault
            history = snapshot.history
            filter = snapshot.filter
            lists = snapshot.lists
            labelCount = snapshot.labels
            pendingCount = snapshot.pending
            installIdPreview = snapshot.installId?.take(8)
            setupDone = snapshot.setupDone
            corroboration = snapshot.corroboration
            loaded = true
        }
    }

    private class Snapshot(
        val settings: CommunitySettings, val vault: Vault, val history: List<ScreenedCall>, val filter: MessageFilterSettings,
        val lists: ScreeningLists, val labels: Int, val pending: Int, val installId: String?, val setupDone: Boolean,
        val corroboration: Map<String, Corroboration>,
    )

    private fun io(after: () -> Unit = {}, work: () -> Unit) {
        viewModelScope.launch {
            withContext(Dispatchers.IO) { runCatching(work) }
            reload()
            after()
        }
    }

    // region Protection

    val blockedCount get() = (lists.reported.toList() + settings.personallyBlockedCallNumbers + (if (settings.blockCommunityNumbers) lists.community.toList() else emptyList())).toSet().size

    fun standing(number: Long) = ScreeningEngine.standing(number, lists)

    fun setBlocked(number: Long, blocked: Boolean) = io {
        repo.updateSettings { it.copy(personallyBlockedCallNumbers = if (blocked) it.personallyBlockedCallNumbers + number else it.personallyBlockedCallNumbers - number) }
    }

    fun setAllowed(number: Long, allowed: Boolean) = io {
        repo.updateSettings { it.copy(allowedCallNumbers = if (allowed) it.allowedCallNumbers + number else it.allowedCallNumbers - number) }
    }

    /** False when the limit of ranges is reached. */
    fun setPrefix(prefix: Long, blocked: Boolean): Boolean {
        if (blocked && settings.blockedPrefixes.size >= BlockedPrefixes.MAX_COUNT && prefix !in settings.blockedPrefixes) return false
        io { repo.updateSettings { it.copy(blockedPrefixes = if (blocked) it.blockedPrefixes + prefix else it.blockedPrefixes - prefix) } }
        return true
    }

    fun update(change: (CommunitySettings) -> CommunitySettings) = io { repo.updateSettings(change) }

    fun setCommunityBlocking(on: Boolean) {
        update { it.copy(blockCommunityNumbers = on) }
        if (on) refreshNow(quiet = true)
    }

    fun setSuspected(on: Boolean) {
        update { it.copy(identifySuspectedSpam = on) }
        if (on) refreshNow(quiet = true)
    }

    fun refreshNow(quiet: Boolean = false) {
        if (busy) return
        busy = true
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    val r = app.refresher.refresh(force = true)
                    app.submitter.drain()
                    r
                }.getOrNull()
            }
            busy = false
            reload()
            if (!quiet || result?.ok != true) {
                notice = when {
                    result == null -> "Couldn't update the lists. Try again."
                    result.communityFailed -> "Couldn't refresh the community list. Try again later."
                    result.labelsFailed -> "Couldn't refresh suspected spam labels. Try again later."
                    else -> "Lists updated. ${result.communityCount} community numbers, ${result.labelCount} suspected."
                }
            }
        }
    }

    // endregion

    // region Reports

    /** Saves the evidence, then shares it only if the user opted in. [then] gets the saved report. */
    fun saveReport(raw: String, hint: String, note: String, source: String, then: (JunkReport) -> Unit) {
        viewModelScope.launch {
            val report = withContext(Dispatchers.IO) {
                val saved = repo.addReport(raw, hint, note, source)
                app.telemetry.record("report_saved", mapOf("kind" to saved.kind, "source" to source))
                saved
            }
            reload()
            then(report)
            if (settings.communityEnabled) {
                withContext(Dispatchers.IO) { runCatching { app.submitter.reportSaved(report) } }
                reload()
                if (repo.queue().isNotEmpty()) RefreshWorker.runSoon(getApplication())
            }
        }
    }

    fun markOpened(id: String, destination: Destination) {
        io {
            repo.modifyReport(id) { r ->
                if (destination.raw in r.destinationsReportedFiled) r else r.copy(destinationsAwaitingReceipt = (r.destinationsAwaitingReceipt + destination.raw).distinct())
            }
            app.telemetry.record("destination_opened", mapOf("destination" to destination.raw))
        }
    }

    /** Only the user can say a complaint was filed. */
    fun markFiled(id: String, destination: Destination, filed: Boolean) {
        io {
            repo.modifyReport(id) { r ->
                if (filed) {
                    r.copy(
                        destinationsAwaitingReceipt = r.destinationsAwaitingReceipt - destination.raw,
                        destinationsReportedFiled = (r.destinationsReportedFiled + destination.raw).distinct(),
                    )
                } else {
                    r.copy(destinationsReportedFiled = r.destinationsReportedFiled - destination.raw)
                }
            }
            if (filed) app.telemetry.record("agency_filing_recorded", mapOf("destination" to destination.raw, "receipt" to "user_reported"))
        }
    }

    fun markCarrierSent(id: String) = io {
        repo.modifyReport(id) { it.copy(carrierReportSentAt = java.time.Instant.now().truncatedTo(java.time.temporal.ChronoUnit.SECONDS)) }
    }

    fun saveNote(id: String, note: String) = io { repo.modifyReport(id) { it.copy(note = note) } }

    fun removeFromLog(id: String) = io { repo.removeFromLog(id) }

    fun sameSenderCount(report: JunkReport) =
        vault.reports.count { it.address.equals(report.address, ignoreCase = true) }

    /** What the community database recorded about this sender, when the user shares and more than one installation reported it. */
    fun corroboration(report: JunkReport): Corroboration? =
        if (settings.communityEnabled) corroboration[report.address]?.takeIf { it.isCorroborated } else null

    fun saveProfile(profile: Profile) = io { repo.saveProfile(profile) }

    // endregion

    // region Sharing and privacy

    fun setDestination(destination: Destination, enabled: Boolean) {
        io { repo.updateSettings { it.with(destination, enabled) }
            if (destination == Destination.COMMUNITY && !enabled) app.submitter.optOut()
            app.telemetry.record("destination_toggled", mapOf("destination" to destination.raw, "enabled" to enabled.toString())) }
    }

    fun setShareUsage(on: Boolean) {
        io {
            repo.updateSettings { it.copy(shareUsage = on) }
            if (!on) stopUsageSharing()
        }
    }

    private fun stopUsageSharing() {
        app.telemetry.discard()
        repo.existingInstallId(Repository.PRESENCE_ID)?.let { token ->
            try {
                app.client.deleteDevicePresence(token)
                repo.clearInstallId(Repository.PRESENCE_ID)
            } catch (_: CommunityFailure) {
                // Left in place so a later reset can try again.
            }
        }
    }

    /** Deletes what this phone shared, then forgets the ID. A new one is made only if sharing is used again. */
    fun resetSharedData() {
        if (busy) return
        busy = true
        viewModelScope.launch {
            val message = withContext(Dispatchers.IO) {
                try {
                    repo.existingInstallId()?.let { app.client.deleteInstall(it) }
                    stopUsageSharing()
                    repo.clearInstallId()
                    repo.clearQueue()
                    repo.clearCorroboration()
                    val ids = repo.vault().reports.map { it.id }
                    ids.forEach { id -> repo.modifyReport(id) { it.copy(community = CommunityStatus.NOT_SHARED, remoteId = null) } }
                    "Deleted what this phone shared and forgot its anonymous ID. Your log on this phone stays."
                } catch (e: CommunityFailure) {
                    "Couldn't reach Block The Junk, so nothing was changed. Try again later."
                }
            }
            busy = false
            notice = message
            reload()
        }
    }

    fun lookup(number: String, then: (Result<CommunityClient.Directory>) -> Unit) {
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching { app.client.phoneDirectory(CommunityClient.DirectoryMode.REVERSE, number, repo.installId()) }
            }
            reload()
            then(result)
        }
    }

    // endregion

    // region Backup, history, setup

    fun backupJson(): String = repo.backup().toJson()

    fun csv(): String = net.sitekings.blockthejunk.core.EvidenceCsv.make(repo.vault().visibleReports)

    fun restore(text: String) {
        if (text.length > ListBackup.MAX_BYTES) {
            notice = "That file isn't a Block The Junk backup."
            return
        }
        viewModelScope.launch {
            val message = withContext(Dispatchers.IO) {
                try {
                    val added = repo.restore(ListBackup.decode(text))
                    "Restored your lists and $added new ${if (added == 1) "entry" else "entries"}."
                } catch (e: BackupException) {
                    e.message ?: "That file isn't a Block The Junk backup."
                }
            }
            notice = message
            reload()
        }
    }

    fun saveFilter(value: MessageFilterSettings) {
        filter = value
        io { repo.saveFilterSettings(value) }
    }

    fun checkText(sender: String?, body: String) =
        net.sitekings.blockthejunk.core.MessageFilter.classify(sender, body, filter, repo.messageLists())

    fun clearHistory() = io { repo.clearCallHistory() }

    /** Also fetches the public label list now; the periodic refresh can be hours away, for example after everything was deleted. */
    fun finishSetup() = io(after = { net.sitekings.blockthejunk.screening.RefreshWorker.runSoon(app) }) { repo.setupDone = true; app.telemetry.record("setup_completed") }

    fun eraseEverything() = io(after = { notice = "Everything on this phone was deleted." }) { repo.eraseAll() }

    // endregion
}
