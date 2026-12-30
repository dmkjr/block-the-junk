package net.sitekings.blockthejunk.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.role
import net.sitekings.blockthejunk.R
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import net.sitekings.blockthejunk.core.CommunityStatus
import net.sitekings.blockthejunk.core.ComplaintText
import net.sitekings.blockthejunk.core.Destination
import net.sitekings.blockthejunk.core.JunkReport
import net.sitekings.blockthejunk.core.Numbers
import net.sitekings.blockthejunk.core.Outcome
import net.sitekings.blockthejunk.core.StateComplaintRoute

@Composable
fun LogScreen(model: AppViewModel) {
    val reports = model.vault.visibleReports
    Body {
        Column(Modifier.statusBarsPadding()) { Eyebrow("Log") }
        PrimaryButton("Report junk") { model.push(Screen.Report()) }
        if (model.settings.communityEnabled && model.privateReportsForReview.isNotEmpty()) {
            JunkCard {
                LinkRow("Review private reports") { model.push(Screen.PrivateReportReview) }
                Secondary("Choose what to share, one report at a time.")
            }
        }
        if (reports.isEmpty()) {
            JunkCard {
                Text("Nothing logged yet", Modifier.heading(), style = MaterialTheme.typography.titleLarge)
                Secondary("Report a call, text or email to keep evidence on this phone. Reporting a call adds its number to your personal protection. You can also share a text or number from another app to Block The Junk.")
            }
        }
        reports.forEach { ReportRow(model, it) }
        SiteKingsMark()
    }
}

private val JunkReport.displayBody: String?
    get() = body.takeUnless { text ->
        text.isBlank() || text == address ||
            (kind == "call" && Numbers.phoneNumber(text)?.let { it == Numbers.phoneNumber(address) } == true)
    }

@Composable
private fun ReportRow(model: AppViewModel, report: JunkReport) {
    val corroboration = model.corroboration(report)
    val kindLabel = report.kind.replaceFirstChar { it.uppercase() }
    val communityLabel = when (report.community) {
        CommunityStatus.SHARED -> "Shared with the community."
        CommunityStatus.WAITING -> "Waiting to share."
        else -> ""
    }
    val corroborationText = corroboration?.let { pluralStringResource(R.plurals.corroboration_row, it.reports, it.reports, it.distinctReporters) }
    val confirmedText = if (model.isCommunityConfirmed(report)) "Community-confirmed: in the shared block list." else null
    val spoken = listOfNotNull(
        stringResource(R.string.cd_report_row, kindLabel, report.headline, formatTime(report.createdAt)),
        communityLabel.ifEmpty { null },
        corroborationText,
        confirmedText,
        report.displayBody,
    ).joinToString(" ")
    val openLabel = stringResource(R.string.cd_report_row_open)
    // One TalkBack item for the whole row, with a short description and a clear action instead of five separate texts.
    JunkCard(Modifier.clickable(onClickLabel = openLabel, role = Role.Button) { model.push(Screen.Detail(report.id)) }.mergedRow(spoken)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatusPill(report.kind.replaceFirstChar { it.uppercase() }, when (report.kind) { "call" -> Junk.coral; "email" -> Junk.amber; else -> Junk.sky })
            if (report.community == CommunityStatus.SHARED) StatusPill("Shared", Junk.mint)
            if (report.community == CommunityStatus.WAITING) StatusPill("Waiting to share", Junk.amber)
        }
        Text(report.headline, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
        report.displayBody?.let { Text(it, color = Junk.secondary, maxLines = 2, overflow = TextOverflow.Ellipsis) }
        corroborationText?.let { Text(it, color = Junk.mint, style = MaterialTheme.typography.bodySmall) }
        confirmedText?.let { Text(it, color = Junk.mint, style = MaterialTheme.typography.bodySmall) }
        Text(formatTime(report.createdAt), color = Junk.secondary, style = MaterialTheme.typography.bodySmall)
    }
}

@Composable
fun ReportScreen(model: AppViewModel, screen: Screen.Report) {
    var text by remember { mutableStateOf(screen.prefill) }
    var note by remember { mutableStateOf("") }
    var kind by remember { mutableStateOf(screen.kind) }
    var saving by remember { mutableStateOf(false) }
    var saveFailed by remember { mutableStateOf(false) }
    val context = LocalContext.current

    screen.hint?.let { hint ->
        JunkCard { Secondary(hint, Modifier.semantics { liveRegion = LiveRegionMode.Polite }) }
    }
    JunkCard {
        Eyebrow("What did you get?")
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf("auto" to "Detect", "call" to "Call", "text" to "Text", "email" to "Email").forEach { (value, label) ->
                FilterChip(
                    kind == value, { kind = value }, label = { Text(label) }, modifier = Modifier.semantics { role = Role.RadioButton },
                    colors = FilterChipDefaults.filterChipColors(selectedContainerColor = Junk.mint, selectedLabelColor = Junk.ink, labelColor = Junk.secondary),
                )
            }
        }
        OutlinedTextField(
            text, { text = it }, Modifier.fillMaxWidth(), label = { Text("Number, email address or message") }, minLines = 3, maxLines = 8,
            colors = fieldColors(), shape = androidx.compose.foundation.shape.RoundedCornerShape(14.dp),
        )
        SoftButton("Paste from clipboard") { Device.readClipboard(context)?.let { text = it } }
        OutlinedTextField(
            note, { note = it }, Modifier.fillMaxWidth(), label = { Text("Notes (optional)") }, minLines = 2, maxLines = 5,
            colors = fieldColors(), shape = androidx.compose.foundation.shape.RoundedCornerShape(14.dp),
        )
        Secondary("Your report is saved to your log. Reporting a call adds its number to your personal protection, subject to Always Allow.")
        Secondary(
            if (model.settings.communityEnabled) "Community sharing is on. Eligible new reports are queued to share. Your notes stay on this phone."
            else "Community sharing is off. This report stays on this phone.",
        )
        if (saveFailed) Secondary("Couldn't save the report on this phone. Try again.")
        PrimaryButton(if (saving) "Saving…" else "Save report", enabled = text.isNotBlank() && !saving) {
            saving = true
            saveFailed = false
            model.saveReport(text, kind, note, screen.source) { report ->
                saving = false
                if (report == null) saveFailed = true
                else if (model.stack.lastOrNull() == screen) {
                    model.pop()
                    model.push(Screen.Detail(report.id))
                }
            }
        }
    }
}

/** A shared contact card held more than one number. Only the one the user taps goes into the report. */
@Composable
fun PickNumberScreen(model: AppViewModel, screen: Screen.PickNumber) {
    JunkCard {
        Eyebrow("Shared contact")
        Secondary(stringResource(R.string.share_pick_number))
        screen.numbers.forEach { number ->
            val pretty = Numbers.phoneNumber(number)?.let { Numbers.pretty(it) } ?: number
            SoftButton("Report $pretty", Modifier.fillMaxWidth()) {
                model.open(net.sitekings.blockthejunk.core.QuickRoute.Report(prefill = number, kind = "call", source = "share"))
            }
        }
    }
}

@Composable
fun DetailScreen(model: AppViewModel, id: String, roleTick: Int) {
    val report = model.vault.reports.firstOrNull { it.id == id }
    if (report == null) {
        JunkCard { Text("This entry was removed.") }
        return
    }
    val context = LocalContext.current
    var note by remember(report.id) { mutableStateOf(report.note) }
    var confirmRemove by remember { mutableStateOf(false) }
    val screeningOn = remember(roleTick) { Device.isScreeningRoleHeld(context) }

    JunkCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatusPill(report.kind.replaceFirstChar { it.uppercase() }, Junk.coral)
            StatusPill(report.community.label, if (report.community == CommunityStatus.SHARED) Junk.mint else Junk.secondary)
        }
        Text(report.headline, Modifier.heading(), style = MaterialTheme.typography.headlineSmall)
        Text(formatTime(report.createdAt), color = Junk.secondary)
        model.corroboration(report)?.let { Text(pluralStringResource(R.plurals.corroboration_row, it.reports, it.reports, it.distinctReporters), color = Junk.mint) }
        report.displayBody?.let { Text(it) }
    }

    ProtectionReceipt(model, report, screeningOn)
    CommunityReceipt(model, report)
    FilingReceipt(report)
    if (model.notice.isNotBlank()) Secondary(model.notice, Modifier.semantics { liveRegion = LiveRegionMode.Polite })

    JunkCard {
        Eyebrow("Notes")
        OutlinedTextField(
            note, { note = it }, Modifier.fillMaxWidth(), minLines = 2, maxLines = 6, colors = fieldColors(),
            shape = androidx.compose.foundation.shape.RoundedCornerShape(14.dp),
        )
        SoftButton("Save note", enabled = note != report.note) { model.saveNote(report.id, note) }
    }

    val destinations = Destination.guided(report, model.settings, Device.canSendText(context))
    JunkCard {
        Eyebrow("Where to report it")
        Secondary("File complaints yourself through the options below. After you submit, tap \"I filed it\" to record it in your log.")
        if (destinations.isEmpty()) Secondary("No filing destinations apply. Turn some on in Where reports go.")
    }
    destinations.forEach { FilingCard(model, report, it) }

    JunkCard {
        SoftButton(report.logRemovalTitle, color = Junk.coral) { confirmRemove = true }
    }
    if (confirmRemove) {
        AlertDialog(
            onDismissRequest = { confirmRemove = false },
            title = { Text(report.logRemovalTitle) },
            text = { Text(report.logRemovalMessage) },
            confirmButton = {
                TextButton({ confirmRemove = false; model.removeFromLog(report.id); model.pop() }) { Text(report.logRemovalConfirmation, color = Junk.coral) }
            },
            dismissButton = { TextButton({ confirmRemove = false }) { Text("Cancel", color = Junk.secondary) } },
            containerColor = Junk.surface,
        )
    }
}

@Composable
private fun ProtectionReceipt(model: AppViewModel, report: JunkReport, screeningOn: Boolean) {
    val number = Numbers.reportedCallNumber(report)
    JunkCard {
        Eyebrow("Personal protection")
        if (number == null) {
            Secondary(
                when (report.kind) {
                    "text" -> "Text report saved. Call blocking settings were not changed."
                    "email" -> "Email report saved. Call blocking settings were not changed."
                    else -> "No eligible call number was added to your protection."
                },
            )
        } else {
            val allowed = number in model.settings.allowedCallNumbers
            val decision = model.checkProtection(number)
            val message = when {
                allowed -> "Always allowed. Calls from this number can ring."
                decision.reject -> "This number is on your personal protection list."
                else -> "The app could not confirm this number is blocked."
            }
            Secondary(message, Modifier.semantics { liveRegion = LiveRegionMode.Polite })
            if (!screeningOn) Secondary("Turn on call screening in Protect to apply your rules on this phone.")
            if (allowed) {
                SoftButton("Undo Always Allow", color = Junk.coral) { model.setAllowed(number, false) }
            } else {
                SoftButton("Always allow this number") { model.setAllowed(number, true) }
            }
        }
    }
}

@Composable
private fun CommunityReceipt(model: AppViewModel, report: JunkReport) {
    var confirmShare by remember(report.id) { mutableStateOf(false) }
    JunkCard {
        Eyebrow("Community sharing")
        val detail = when (report.community) {
            CommunityStatus.SHARED -> "The community database acknowledged this report."
            CommunityStatus.WAITING -> "Queued with your consent. The app will retry while sharing is on."
            CommunityStatus.NOT_SHARED -> report.communitySenderProblem?.detail ?: report.communityNotSharedReason?.detail
                ?: "This report is private. You can choose whether to share it."
        }
        Text(report.community.label, style = MaterialTheme.typography.titleMedium)
        Secondary(detail, Modifier.semantics { liveRegion = LiveRegionMode.Polite })
        if (report.canReviewForSharing && model.settings.communityEnabled) {
            SoftButton("Share this report") { confirmShare = true }
        }
    }
    if (confirmShare) {
        ShareReportDialog(report, onDismiss = { confirmShare = false }) {
            confirmShare = false
            model.shareEarlierReport(report.id)
        }
    }
}

@Composable
private fun FilingReceipt(report: JunkReport) {
    val verified = report.destinationsSent.toSet()
    val userMarked = report.destinationsReportedFiled.toMutableSet()
    if (report.carrierReportSentAt != null) userMarked += Destination.CARRIER_7726.raw
    val opened = report.destinationsAwaitingReceipt.toSet()
    val recorded = Destination.entries.filter { it != Destination.COMMUNITY && it.raw in (verified + userMarked + opened) }
    JunkCard {
        Eyebrow("Agency and carrier filing")
        if (recorded.isEmpty()) {
            Secondary("No filings recorded. Open a filing option below when you're ready.")
        } else {
            recorded.forEach { destination ->
                val state = when (destination.raw) {
                    in verified -> "Verified filing"
                    in userMarked -> "You marked it as filed"
                    else -> "Opened, awaiting your confirmation"
                }
                Secondary("$state · " + destination.shortTitle)
            }
        }
    }
}

@Composable
fun PrivateReportReviewScreen(model: AppViewModel) {
    var selected by remember { mutableStateOf<JunkReport?>(null) }
    JunkCard {
        Secondary("Earlier reports stay private. Review each report and choose whether to share it with Block The Junk.")
        if (!model.settings.communityEnabled) Secondary("Turn on community sharing in Where reports go to review your reports.")
        else if (model.privateReportsForReview.isEmpty()) Secondary("There are no eligible private reports to review.")
    }
    if (model.settings.communityEnabled) {
        model.privateReportsForReview.forEach { report ->
            JunkCard {
                Text(report.headline, Modifier.heading(), style = MaterialTheme.typography.titleMedium)
                Secondary(formatTime(report.createdAt))
                if (report.body.isNotBlank() && report.body != report.address) {
                    Text(report.body, maxLines = 3, overflow = TextOverflow.Ellipsis)
                }
                SoftButton("Review and share", Modifier.semantics { contentDescription = "Review and share " + report.headline }) {
                    selected = report
                }
                SoftButton("Keep private", Modifier.semantics { contentDescription = "Keep private " + report.headline }) {
                    model.keepPrivate(report.id)
                }
            }
        }
    }
    if (model.notice.isNotBlank()) Secondary(model.notice, Modifier.semantics { liveRegion = LiveRegionMode.Polite })
    selected?.let { report ->
        ShareReportDialog(report, onDismiss = { selected = null }) {
            selected = null
            model.shareEarlierReport(report.id)
        }
    }
}

@Composable
private fun ShareReportDialog(report: JunkReport, onDismiss: () -> Unit, onShare: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Share this report?") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("Block The Junk receives the sender, type, time, content shown here, app version and your anonymous installation ID. Your notes and complaint details stay on this phone.")
                Text(report.kind.replaceFirstChar { it.uppercase() } + " · " + report.headline)
                Text(formatTime(report.createdAt))
                if (report.body.isNotBlank() && report.body != report.address) Text(report.body.take(4000))
            }
        },
        confirmButton = { TextButton(onShare) { Text("Share this report", color = Junk.mint) } },
        dismissButton = { TextButton(onDismiss) { Text("Cancel", color = Junk.secondary) } },
        containerColor = Junk.surface,
    )
}

@Composable
private fun FilingCard(model: AppViewModel, report: JunkReport, destination: Destination) {
    val context = LocalContext.current
    val profile = model.vault.profile
    val verified = destination.raw in report.destinationsSent
    val filed = destination.raw in report.destinationsReportedFiled
    val opened = destination.raw in report.destinationsAwaitingReceipt
    val same = model.sameSenderCount(report)

    fun packet(footer: List<String>) = ComplaintText.packet(report, profile, same, model.corroboration(report)?.summary, footer = footer)

    fun copyThenOpen(url: String, text: String) {
        Device.copy(context, "Complaint", text)
        if (Device.openUrl(context, url)) {
            model.markOpened(report.id, destination)
            Device.toast(context, "Complaint copied. Paste it into the form, review it and submit.")
        } else {
            Device.toast(context, "No browser found. The complaint is copied.")
        }
    }

    JunkCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(destination.shortTitle, style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f).heading())
            StatusPill(destination.stepLabel, Junk.sky)
        }
        Secondary(destination.detail)
        when (destination) {
            Destination.FCC -> {
                if (!profile.readyForFcc) Secondary("The FCC form asks for your name, address, phone and email. Add them in You > Complaint details to fill the copied text.")
                SoftButton("Copy complaint and open FCC form") { copyThenOpen(Destination.FCC_URL, packet(ComplaintText.fccFooter)) }
            }
            Destination.FTC -> {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SoftButton("Unwanted call") { copyThenOpen(Destination.FTC_UNWANTED_CALL_URL, packet(emptyList())) }
                    SoftButton("Scam or fraud") { copyThenOpen(Destination.FTC_FRAUD_URL, packet(emptyList())) }
                }
            }
            Destination.CARRIER_7726 -> {
                Destination.carrierSender(report)?.let { sender ->
                    SoftButton("Copy sender $sender") { Device.copy(context, "Sender", sender); Device.toast(context, "Sender copied.") }
                }
                SoftButton("Open text to 7726") {
                    if (Device.composeText(context, "7726", report.body.ifBlank { report.address })) {
                        model.markOpened(report.id, destination)
                    } else {
                        Device.toast(context, "No messaging app found.")
                    }
                }
                if (report.carrierReportSentAt != null) Secondary("You said you sent this on ${formatTime(report.carrierReportSentAt)}.")
            }
            Destination.APWG -> {
                val action = destination.action(report)
                if (action is Destination.Action.Email) {
                    SoftButton("Write email to APWG") {
                        if (Device.composeEmail(context, action.recipient, "Phishing report", report.body.ifBlank { report.address })) model.markOpened(report.id, destination)
                        else Device.toast(context, "No email app found.")
                    }
                } else if (action is Destination.Action.Open) {
                    SoftButton("Open the APWG form") {
                        Device.copy(context, "Message", report.body)
                        if (Device.openUrl(context, action.url)) model.markOpened(report.id, destination)
                    }
                }
            }
            Destination.STATE_AG -> {
                val route = StateComplaintRoute(profile.state)
                Text(route.name?.let { "$it consumer protection" } ?: "Set your state in Complaint details to go straight to your office.", color = Junk.text)
                if (route.requiresSouthCarolinaAccount) {
                    Secondary("Copy your complaint, then sign in or register with South Carolina Consumer Affairs in your browser. Paste your complaint into the state’s form.")
                    SoftButton("Copy complaint") {
                        Device.copy(context, "Complaint", packet(emptyList()))
                        Device.toast(context, "Complaint copied.")
                    }
                    SoftButton("Sign in or register in browser") {
                        if (Device.openUrl(context, route.url)) {
                            model.markOpened(report.id, destination)
                        } else {
                            Device.toast(context, "No browser found.")
                        }
                    }
                } else {
                    SoftButton("Copy complaint and open the portal") { copyThenOpen(route.url, packet(emptyList())) }
                }
            }
            Destination.COMMUNITY -> Unit
        }
        when {
            verified -> StatusPill("Verified filing", Junk.mint)
            filed -> {
                StatusPill("You marked this as filed", Junk.mint)
                TextButton({ model.markFiled(report.id, destination, false) }, Modifier.semantics { contentDescription = "Undo: ${destination.shortTitle} filed" }) { Text("Undo", color = Junk.secondary) }
            }
            opened -> {
                StatusPill("Opened. Not confirmed.", Junk.amber)
                SoftButton("I filed it", Modifier.semantics { contentDescription = "I filed it with ${destination.shortTitle}" }) { model.markFiled(report.id, destination, true) }
            }
        }
    }
}

@Composable
fun CallsScreen(model: AppViewModel) {
    JunkCard {
        Eyebrow("This phone only")
        Secondary("Calls Block The Junk screened and acted on. The list is capped at 200, never uploaded, and you can clear it any time. Android doesn't give this app your phone's own call log.")
        ToggleRow("Keep this list", "Turn off to stop recording and clear what's saved.", model.settings.keepCallHistory) { on ->
            model.update { it.copy(keepCallHistory = on) }
            if (!on) model.clearHistory()
        }
        if (model.history.isNotEmpty()) SoftButton("Clear screened calls", color = Junk.coral) { model.clearHistory() }
    }
    if (model.history.isEmpty()) {
        JunkCard {
            Text("No screened calls yet", Modifier.heading(), style = MaterialTheme.typography.titleLarge)
            Secondary("When a call is blocked, silenced or flagged, it shows up here.")
        }
    }
    model.history.forEach { call ->
        val color: Color = when (call.outcome) {
            Outcome.BLOCKED.label -> Junk.coral
            Outcome.SILENCED.label, Outcome.SUSPECTED.label -> Junk.amber
            else -> Junk.mint
        }
        val number = call.number.takeIf { it.isNotEmpty() }?.let { Numbers.phoneNumber(it) }
        val who = number?.let { Numbers.pretty(it) } ?: "Hidden number"
        JunkCard {
            // The facts read as one item; the buttons below stay separate so each can be activated.
            Column(Modifier.mergedRow("${call.outcome}. $who. ${formatTime(call.at)}. ${call.reason}"), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    StatusPill(call.outcome, color)
                    Text(formatTime(call.at), color = Junk.secondary, style = MaterialTheme.typography.bodySmall)
                }
                Text(who, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                Secondary(call.reason)
            }
            if (number != null) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SoftButton("Report", Modifier.semantics { contentDescription = "Report $who" }) { model.push(Screen.Report(prefill = "+$number", kind = "call")) }
                    SoftButton("Always allow", Modifier.semantics { contentDescription = "Always allow $who" }, enabled = number !in model.settings.allowedCallNumbers) { model.setAllowed(number, true) }
                }
            }
        }
    }
}
