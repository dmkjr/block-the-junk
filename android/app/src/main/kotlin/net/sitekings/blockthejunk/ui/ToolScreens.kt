package net.sitekings.blockthejunk.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import net.sitekings.blockthejunk.R
import net.sitekings.blockthejunk.BuildConfig
import net.sitekings.blockthejunk.core.Destination
import net.sitekings.blockthejunk.core.MessageFilter
import net.sitekings.blockthejunk.core.MessageFilterSettings
import net.sitekings.blockthejunk.core.ServiceEndpoint

private val fieldShape = androidx.compose.foundation.shape.RoundedCornerShape(14.dp)

@Composable
fun YouScreen(model: AppViewModel) {
    var confirmErase by remember { mutableStateOf(false) }
    val context = LocalContext.current
    Body {
        TabHeader("You", "Your details stay on this phone.")
        JunkCard {
            LinkRow("Complaint details") { model.push(Screen.Profile) }
            LinkRow("Where reports go") { model.push(Screen.Destinations) }
            LinkRow("Check a text") { model.push(Screen.TextCheck()) }
            LinkRow("Privacy") { model.push(Screen.Privacy) }
            LinkRow("Export and back up") { model.push(Screen.Backup) }
            LinkRow("Why we built this") { model.push(Screen.About) }
            LinkRow("Run the setup again") { model.push(Screen.Setup) }
        }
        JunkCard {
            Eyebrow("Help")
            LinkRow("Get help or report a wrong number") { Device.openUrl(context, ServiceEndpoint.SUPPORT) }
            LinkRow("Read the privacy policy") { Device.openUrl(context, ServiceEndpoint.PRIVACY_POLICY) }
            SoftButton("Delete everything on this phone", color = Junk.coral) { confirmErase = true }
        }
        Secondary("Version ${BuildConfig.VERSION_NAME}")
        SiteKingsMark()
    }
    if (confirmErase) {
        AlertDialog(
            onDismissRequest = { confirmErase = false },
            title = { Text("Delete everything?") },
            text = { Text("This deletes your log, complaint details, lists, settings and screened calls from this phone. It does not delete what you already shared with the community; reset your anonymous ID in Privacy first if you want that gone.") },
            confirmButton = { TextButton({ confirmErase = false; model.eraseEverything() }) { Text("Delete", color = Junk.coral) } },
            dismissButton = { TextButton({ confirmErase = false }) { Text("Cancel", color = Junk.secondary) } },
            containerColor = Junk.surface,
        )
    }
}

@Composable
fun ProfileScreen(model: AppViewModel) {
    var p by remember { mutableStateOf(model.vault.profile) }
    JunkCard {
        Eyebrow("Optional")
        Secondary("Your name and address fill the complaint text you copy. They stay on this phone, encrypted, and are never sent by the app.")
        ProfileFields(p) { p = it }
        if (!p.readyForFcc) Secondary("The FCC form needs every field above.")
        PrimaryButton("Save", enabled = p != model.vault.profile) { model.saveProfile(p.copy(state = p.state.trim())); model.pop() }
    }
}

/** The complaint-detail fields, shared by You > Complaint details and the setup wizard. */
@Composable
fun ProfileFields(p: net.sitekings.blockthejunk.core.Profile, onChange: (net.sitekings.blockthejunk.core.Profile) -> Unit) {
    ProfileField("First name", p.first) { onChange(p.copy(first = it)) }
    ProfileField("Last name", p.last) { onChange(p.copy(last = it)) }
    ProfileField("Street address", p.street) { onChange(p.copy(street = it)) }
    ProfileField("City", p.city) { onChange(p.copy(city = it)) }
    ProfileField("State (for example SC)", p.state) { onChange(p.copy(state = it)) }
    ProfileField("ZIP code", p.zip, KeyboardType.Number) { onChange(p.copy(zip = it)) }
    ProfileField("Phone", p.phone, KeyboardType.Phone) { onChange(p.copy(phone = it)) }
    ProfileField("Email", p.email, KeyboardType.Email) { onChange(p.copy(email = it)) }
}

@Composable
private fun ProfileField(label: String, value: String, type: KeyboardType = KeyboardType.Text, onChange: (String) -> Unit) {
    OutlinedTextField(
        value, onChange, Modifier.fillMaxWidth(), label = { Text(label) }, singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = type), colors = fieldColors(), shape = fieldShape,
    )
}

@Composable
fun DestinationsScreen(model: AppViewModel) {
    val context = LocalContext.current
    JunkCard {
        Eyebrow("Where reports go")
        Text("One report. Every place that can act on it.", Modifier.heading(), style = MaterialTheme.typography.titleLarge)
        Secondary("Choose which filing options appear after you save a report. Community sharing is optional and off until you turn it on.")
    }
    JunkCard {
        Destination.visible(Device.canSendText(context)).forEach { d ->
            ToggleRow(d.title, d.detail + "  " + d.kindsLabel, model.settings.isEnabled(d)) { model.setDestination(d, it) }
        }
    }
    if (model.settings.communityEnabled) {
        JunkCard {
            Eyebrow("Community sharing is on")
            Secondary("Eligible new reports share the sender, message, type, time, app version and your anonymous ID with junk.sitekings.net.")
            Secondary("Earlier reports stay private until you approve them individually.")
            if (model.pendingCount > 0) Secondary("${model.pendingCount} reports are waiting to share.")
            LinkRow("Review private reports") { model.push(Screen.PrivateReportReview) }
        }
    }
}

@Composable
fun PrivacyScreen(model: AppViewModel) {
    var confirmReset by remember { mutableStateOf(false) }
    val context = LocalContext.current
    JunkCard {
        Eyebrow("Our privacy promise")
        Text("Your profile stays on this phone. You choose whether to share junk reports and usage statistics.", fontWeight = FontWeight.SemiBold)
        Secondary("Community reports: when on, we receive the reported sender, the message, its type and time, the app version, and a random installation ID you can reset.")
        Secondary("Usage statistics: when on, basic app events and a separate anonymous activity count help us understand how the app is used.")
        Secondary("Call screening and the text checker run on this phone. No call log, text message, contact or phone state is read.")
    }
    JunkCard {
        ToggleRow(
            "Share anonymous usage statistics",
            "Share simple usage totals, including a 30-day count of active installations. The count uses a random token separate from your reports.",
            model.settings.shareUsage,
        ) { model.setShareUsage(it) }
    }
    JunkCard {
        Eyebrow("Anonymous ID")
        Secondary("A random ID made on this phone the first time you share something. It lets you delete what you shared. It is not linked to you.")
        Text(model.installIdPreview?.let { "$it…" } ?: "None yet. One is made only if you share.", style = MaterialTheme.typography.titleMedium)
        SoftButton(if (model.busy) "Working…" else "Delete shared data and reset", color = Junk.coral, enabled = !model.busy && model.installIdPreview != null) { confirmReset = true }
        if (model.notice.isNotEmpty()) Secondary(model.notice)
    }
    LinkRow("Read the privacy policy") { Device.openUrl(context, ServiceEndpoint.PRIVACY_POLICY) }
    if (confirmReset) {
        AlertDialog(
            onDismissRequest = { confirmReset = false },
            title = { Text("Reset anonymous ID?") },
            text = { Text("This deletes the reports and usage statistics this phone shared, then forgets the ID. Your log on this phone stays.") },
            confirmButton = { TextButton({ confirmReset = false; model.resetSharedData() }) { Text("Delete and reset", color = Junk.coral) } },
            dismissButton = { TextButton({ confirmReset = false }) { Text("Cancel", color = Junk.secondary) } },
            containerColor = Junk.surface,
        )
    }
}

@Composable
fun TextCheckScreen(model: AppViewModel, prefill: String) {
    var sender by remember { mutableStateOf("") }
    var text by remember { mutableStateOf(prefill) }
    var keyword by remember { mutableStateOf("") }
    var verdict by remember { mutableStateOf<MessageFilter.Verdict?>(null) }
    LaunchedEffect(Unit) { if (prefill.isNotBlank()) verdict = model.checkText(null, prefill) }

    JunkCard {
        Eyebrow("Check this text")
        Secondary("Paste or share a text you aren't sure about. The check runs on this phone and nothing is sent anywhere.")
        Secondary(stringResource(R.string.text_filter_android_note))
        OutlinedTextField(
            sender, { sender = it; verdict = null }, Modifier.fillMaxWidth(), label = { Text("Sender (optional)") }, singleLine = true,
            colors = fieldColors(), shape = fieldShape,
        )
        OutlinedTextField(
            text, { text = it; verdict = null }, Modifier.fillMaxWidth(), label = { Text("The text message") }, minLines = 3, maxLines = 8,
            colors = fieldColors(), shape = fieldShape,
        )
        PrimaryButton("Check this text", enabled = text.isNotBlank()) { verdict = model.checkText(sender.ifBlank { null }, text) }
        verdict?.let { v ->
            val junk = v is MessageFilter.Verdict.Junk
            Text(if (junk) "Looks like junk" else "Looks fine", Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = if (junk) Junk.coral else Junk.mint, style = MaterialTheme.typography.titleLarge)
            Secondary(v.reason.explanation)
            Secondary("This is a guess from patterns, not proof. Never tap links you don't trust.")
            if (junk) SoftButton("Report this text", color = Junk.coral) { model.push(Screen.Report(prefill = text, kind = "text", source = "share")) }
        }
    }
    JunkCard {
        Eyebrow("What to flag")
        Secondary("Texts from senders you blocked or reported are always flagged. Always Allow wins over everything here.")
        ToggleRow("Known scam patterns", "Fake toll, delivery, bank and job texts with risky links. Verification codes are left alone.", model.filter.scamPatterns) { model.saveFilter(model.filter.copy(scamPatterns = it)) }
        ToggleRow("Political fundraising", "Donation requests from campaigns and committees.", model.filter.political) { model.saveFilter(model.filter.copy(political = it)) }
        ToggleRow("Texts from email addresses", "Can also catch some alerts sent by email.", model.filter.emailSenders) { model.saveFilter(model.filter.copy(emailSenders = it)) }
    }
    JunkCard {
        Text("Flagged phrases", Modifier.heading(), style = MaterialTheme.typography.titleLarge)
        Secondary("Flag any text that contains one of these words or phrases.")
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(keyword, { keyword = it }, Modifier.weight(1f), label = { Text("Word or phrase") }, singleLine = true, colors = fieldColors(), shape = fieldShape)
            SoftButton("Add", enabled = MessageFilterSettings.cleanKeyword(keyword) != null) {
                model.filter.addKeyword(keyword)?.let { model.saveFilter(it); keyword = "" }
            }
        }
        model.filter.keywords.forEach { word ->
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(word, Modifier.weight(1f))
                val removeLabel = stringResource(R.string.cd_remove_item, word)
                TextButton({ model.saveFilter(model.filter.copy(keywords = model.filter.keywords - word)) }, Modifier.semantics { contentDescription = removeLabel }) { Text("Remove", color = Junk.coral) }
            }
        }
    }
}

@Composable
fun BackupScreen(model: AppViewModel) {
    val context = LocalContext.current
    val json = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        if (uri != null) write(context, uri, model.backupJson(), model)
    }
    val csv = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/csv")) { uri ->
        if (uri != null) write(context, uri, model.csv(), model)
    }
    val open = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            val text = try {
                context.contentResolver.openInputStream(uri)?.use { stream ->
                    // Read one byte past the limit so an oversized file is refused instead of loaded.
                    val bytes = stream.readBounded(20_000_001)
                    if (bytes.size > 20_000_000) null else bytes.toString(Charsets.UTF_8)
                }
            } catch (_: Exception) {
                null
            }
            if (text == null) model.notice = "That file isn't a Block The Junk backup." else model.restore(text)
        }
    }
    JunkCard {
        Eyebrow("Take it with you")
        Secondary("Your log stays on this phone and is left out of Android backups, so save a backup before you change phones. Your name and address are never included. The file works with the iPhone app too.")
        PrimaryButton("Save a backup file") { json.launch("Block The Junk backup.json") }
        SoftButton("Export evidence as a spreadsheet", Modifier.fillMaxWidth()) { csv.launch("Block The Junk evidence.csv") }
        SoftButton("Restore from a backup", Modifier.fillMaxWidth(), color = Junk.sky) { open.launch(arrayOf("application/json", "text/plain", "application/octet-stream")) }
        if (model.notice.isNotEmpty()) Secondary(model.notice)
    }
}

private fun write(context: android.content.Context, uri: android.net.Uri, text: String, model: AppViewModel) {
    model.notice = try {
        context.contentResolver.openOutputStream(uri)?.use { it.write(text.toByteArray(Charsets.UTF_8)) }
        "Saved."
    } catch (_: Exception) {
        "Couldn't save the file. Try again."
    }
}

@Composable
fun AboutScreen(model: AppViewModel) {
    val context = LocalContext.current
    JunkCard {
        Eyebrow("Our goal")
        Text("Help end cold calls, robocalls and spam.", Modifier.heading(), style = MaterialTheme.typography.headlineSmall)
        Secondary("Your phone should ring because someone you want to hear from is calling. Blocking helps you today. Reporting gives agencies and carriers evidence they can use to stop callers for everyone.")
    }
    AboutSection("Open source", Junk.sky, listOf(
        "The code for this app and its server is public under the Mozilla Public License 2.0.",
        "Anyone can read it, check our privacy claims, suggest fixes or build on it.",
        "Reviewed spam numbers are published as open data, without messages or reporter IDs.",
    )) {
        LinkRow("Read the source code") { Device.openUrl(context, ServiceEndpoint.SOURCE) }
        LinkRow("See the open data") { Device.openUrl(context, ServiceEndpoint.OPEN_DATA) }
    }
    AboutSection("Privacy first", Junk.mint, listOf(
        "No account, ads, trackers or third-party SDKs.",
        "The app can't see your call history, contacts or text messages. It screens each incoming call on this phone against your lists.",
        "It doesn't filter your texts, because Android lets only your default messaging app do that. You can check a text you're unsure about.",
        "Your name and address stay on this phone, encrypted, and go only into complaints you send.",
        "Community sharing and usage statistics start off. You can delete what you shared at any time.",
    )) {
        LinkRow("See exactly what is shared") { model.push(Screen.Privacy) }
        LinkRow("Read the privacy policy") { Device.openUrl(context, ServiceEndpoint.PRIVACY_POLICY) }
    }
    AboutSection("Free, for everyone", Junk.coral, listOf(
        "Every feature is free. There are no purchases or subscriptions, and we don't sell data.",
        "Built by SiteKings in Charleston, South Carolina. Not affiliated with the FCC, the FTC or any carrier.",
    )) {
        LinkRow("Get help or report a wrong number") { Device.openUrl(context, ServiceEndpoint.SUPPORT) }
    }
    AboutSection("Where the data comes from", Junk.amber, listOf(
        "Spam labels use consumer complaints published by the FCC and the FTC. Complaints are unverified and caller ID can be faked, so these numbers are labeled, never blocked automatically.",
        "Community blocking uses only numbers reported by at least three installations and reviewed by a person.",
    )) {}
    Secondary("Version ${BuildConfig.VERSION_NAME}")
    SiteKingsMark()
}

@Composable
private fun AboutSection(title: String, color: androidx.compose.ui.graphics.Color, points: List<String>, links: @Composable () -> Unit) {
    JunkCard {
        Text(title, Modifier.heading(), style = MaterialTheme.typography.titleLarge, color = color)
        points.forEach { point ->
            Row(Modifier.mergedRow(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("✓", Modifier.clearAndSetSemantics {}, color = color, fontWeight = FontWeight.Bold)
                Text(point, style = MaterialTheme.typography.bodyMedium)
            }
        }
        links()
    }
}

internal fun java.io.InputStream.readBounded(limit: Int): ByteArray {
    val out = java.io.ByteArrayOutputStream()
    val buffer = ByteArray(8192)
    while (out.size() < limit) {
        val n = read(buffer, 0, minOf(buffer.size, limit - out.size()))
        if (n < 0) break
        out.write(buffer, 0, n)
    }
    return out.toByteArray()
}
