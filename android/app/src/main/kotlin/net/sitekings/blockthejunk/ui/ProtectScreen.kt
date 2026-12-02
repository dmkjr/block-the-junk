package net.sitekings.blockthejunk.ui

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.res.stringResource
import net.sitekings.blockthejunk.R
import net.sitekings.blockthejunk.core.BlockedPrefixes
import net.sitekings.blockthejunk.core.Numbers
import net.sitekings.blockthejunk.core.ScreeningEngine.Standing
import net.sitekings.blockthejunk.screening.Notifier

@Composable
fun ProtectScreen(model: AppViewModel, roleTick: Int, onRoleChanged: () -> Unit) {
    Body {
        TabHeader("Block The Junk", "Stop junk before it rings.")
        ProtectionStatusCard(model, roleTick, onRoleChanged)
        NumberCheckCard(model)
        BlockOptionsCard(model)
        RangesCard(model)
        MyListsCard(model)
        JunkCard {
            Eyebrow("Texts")
            Secondary(stringResource(R.string.text_filter_android_short))
            LinkRow("Check a text") { model.push(Screen.TextCheck()) }
        }
        JunkCard {
            Eyebrow("Screened calls")
            Secondary("Calls this app screened, kept only on this phone. ${model.history.size} saved.")
            LinkRow("Open screened calls") { model.push(Screen.Calls) }
        }
        SiteKingsMark()
    }
}

@Composable
fun ProtectionStatusCard(model: AppViewModel, roleTick: Int, onRoleChanged: () -> Unit) {
    val context = LocalContext.current
    val held = remember(roleTick) { Device.isScreeningRoleHeld(context) }
    val available = remember(roleTick) { Device.isScreeningRoleAvailable(context) }
    val canNotify = remember(roleTick) { Notifier.canNotify(context) }
    val roleLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { onRoleChanged() }
    val notificationLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { onRoleChanged() }

    JunkCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Eyebrow("Call protection")
            StatusPill(if (held) "On" else "Off", if (held) Junk.mint else Junk.amber)
        }
        Text(
            if (held) "Block The Junk is screening your calls." else "Choose Block The Junk as your call screening app.",
            modifier = Modifier.heading(),
            style = MaterialTheme.typography.titleLarge,
        )
        Secondary(
            if (held) "Each incoming call is checked on this phone against your lists. The app can't see your call history or contacts."
            else "Android needs your OK before an app can screen calls. Nothing is blocked until you do this.",
        )
        if (!held) {
            if (available) {
                PrimaryButton("Turn on call screening") {
                    Device.screeningRoleIntent(context)?.let { roleLauncher.launch(it) }
                }
            } else {
                Secondary("This phone doesn't offer call screening apps.")
            }
        }
        if (!canNotify) {
            Secondary("Notifications are off, so you won't see which calls were blocked.")
            SoftButton("Allow notifications") {
                if (Build.VERSION.SDK_INT >= 33) notificationLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
        // Three across breaks words at large text sizes, so stack them there.
        val stats = listOf(
            Triple("Blocked", model.blockedCount, Junk.coral),
            Triple("Ranges", model.settings.blockedPrefixes.size, Junk.sky),
            Triple("Suspected", model.labelCount, Junk.amber),
        )
        if (androidx.compose.ui.platform.LocalDensity.current.fontScale > 1.3f) {
            stats.forEach { (label, count, color) -> Stat(label, count.toString(), color, Modifier.fillMaxWidth()) }
        } else Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            stats.forEach { (label, count, color) -> Stat(label, count.toString(), color, Modifier.weight(1f)) }
        }
    }
}

@Composable
private fun Stat(label: String, value: String, color: Color, modifier: Modifier) {
    Column(modifier.background(Junk.raised, RoundedCornerShape(16.dp)).padding(12.dp).mergedRow("$label: $value"), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(value, color = color, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        Text(label, color = Junk.secondary, fontSize = 12.sp)
    }
}

@Composable
fun NumberCheckCard(model: AppViewModel) {
    var entry by remember { mutableStateOf("") }
    var directory by remember { mutableStateOf<String?>(null) }
    var asking by remember { mutableStateOf(false) }
    var working by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val number = Numbers.phoneNumber(entry)?.takeIf { it >= Numbers.MINIMUM_BLOCKABLE }

    JunkCard {
        Text("Check a number", Modifier.heading(), style = MaterialTheme.typography.titleLarge)
        Secondary("Checked against the lists on this phone. The number is not sent anywhere.")
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                entry, { entry = it; directory = null }, Modifier.weight(1f), label = { Text("Phone number") }, singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone), colors = fieldColors(),
                shape = RoundedCornerShape(14.dp),
            )
            SoftButton("Paste") { Device.readClipboard(context)?.let { entry = it } }
        }
        if (number != null) {
            val standing = model.standing(number)
            val (title, color) = when (standing) {
                Standing.ALWAYS_ALLOWED -> "On your Always Allow list" to Junk.mint
                Standing.PERSONALLY_BLOCKED -> "You block this number" to Junk.coral
                Standing.REPORTED -> "You reported this number, so it is blocked" to Junk.coral
                Standing.COMMUNITY_BLOCKED -> "Confirmed spam from the community list" to Junk.coral
                Standing.COMMUNITY_OFF -> "On the community list, which you haven't turned on" to Junk.amber
                Standing.IN_RANGE -> "In a number range you block" to Junk.coral
                Standing.SUSPECTED -> "Suspected spam: people recently complained about it" to Junk.amber
                Standing.NOT_LISTED -> "Not on any list on this phone" to Junk.secondary
            }
            Text(title, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = color, fontWeight = FontWeight.SemiBold)
            if (standing == Standing.NOT_LISTED) Secondary("A number that isn't listed can still be spam, and caller ID can be faked.")
            if (standing == Standing.NOT_LISTED || standing == Standing.SUSPECTED || standing == Standing.COMMUNITY_OFF) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SoftButton("Block", color = Junk.coral) { model.setBlocked(number, true); entry = "" }
                    SoftButton("Always allow") { model.setAllowed(number, true); entry = "" }
                }
            }
            SoftButton("Look up in community directory", color = Junk.sky, enabled = !working) { asking = true }
            directory?.let { Secondary(it, Modifier.semantics { liveRegion = LiveRegionMode.Polite }) }
        } else if (entry.isNotBlank()) {
            Secondary("Enter a 10-digit US number or a full international number.")
        }
    }

    if (asking && number != null) {
        AlertDialog(
            onDismissRequest = { asking = false },
            title = { Text("Look up this number online?") },
            text = {
                Text(
                    "This sends the number and a random anonymous ID to junk.sitekings.net, so it is no longer only on this phone. " +
                        "The directory unlocks after you have reported 3 numbers that other people also reported.",
                )
            },
            confirmButton = {
                TextButton({
                    asking = false
                    working = true
                    model.lookup("+$number") { result ->
                        working = false
                        directory = result.fold(
                            { d ->
                                when {
                                    !d.unlocked -> "Locked: ${d.validated} of ${d.required} confirmed reports so far."
                                    d.results.isEmpty() -> "No reports in the community directory."
                                    else -> d.results.first().let { "${it.reports} reports from ${it.distinctReporters} installations." }
                                }
                            },
                            { (it as? net.sitekings.blockthejunk.net.CommunityFailure)?.message ?: "Couldn't reach Block The Junk." },
                        )
                    }
                }) { Text("Look up", color = Junk.mint) }
            },
            dismissButton = { TextButton({ asking = false }) { Text("Cancel", color = Junk.secondary) } },
            containerColor = Junk.surface,
        )
    }
}

@Composable
fun BlockOptionsCard(model: AppViewModel) {
    val s = model.settings
    JunkCard {
        Eyebrow("What to block")
        Secondary("Always Allow wins over everything. Numbers you block or report are always blocked.")
        ToggleRow(
            "Confirmed community spam", "Block numbers reported by at least three installations and reviewed by a person. Downloads a list every 6 hours.",
            s.blockCommunityNumbers,
        ) { model.setCommunityBlocking(it) }
        ToggleRow(
            "Label suspected spam", "Notify you about calls from numbers people recently complained about to the FCC or the FTC.",
            s.identifySuspectedSpam,
        ) { model.setSuspected(it) }
        ToggleRow(
            "Silence suspected spam", "Mute the ring for suspected spam instead of only notifying you. The call still reaches your phone log.",
            s.silenceSuspectedSpam, enabled = s.identifySuspectedSpam,
        ) { v -> model.update { it.copy(silenceSuspectedSpam = v) } }
        ToggleRow(
            "Block hidden numbers", "Reject calls with no caller ID. Some doctors and offices call this way.",
            s.blockHiddenNumbers,
        ) { v -> model.update { it.copy(blockHiddenNumbers = v) } }
        ToggleRow(
            "Notify me about screened calls", "Show a notification when a call is blocked, silenced or looks like spam.",
            s.notifyScreenedCalls,
        ) { v -> model.update { it.copy(notifyScreenedCalls = v) } }
        SoftButton("Update lists now", enabled = !model.busy) { model.refreshNow() }
        if (model.notice.isNotEmpty()) Secondary(model.notice)
    }
}

@Composable
fun RangesCard(model: AppViewModel) {
    var entry by remember { mutableStateOf("") }
    val prefix = BlockedPrefixes.parse(entry)
    val full = model.settings.blockedPrefixes.size >= BlockedPrefixes.MAX_COUNT
    JunkCard {
        Text("Block a number range", Modifier.heading(), style = MaterialTheme.typography.titleLarge)
        Secondary(
            "Robocallers often copy the first six digits of your own number. Block all 10,000 numbers in a range like (843) 555. " +
                "Add people you trust in that range to Always Allow first.",
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                entry, { entry = it }, Modifier.weight(1f), label = { Text("Area code and next 3 digits") }, singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone), colors = fieldColors(),
                shape = RoundedCornerShape(14.dp),
            )
            SoftButton("Block", color = Junk.coral, enabled = prefix != null && !full) {
                if (prefix != null && model.setPrefix(prefix, true)) entry = ""
            }
        }
        if (full) Secondary("You can block up to ${BlockedPrefixes.MAX_COUNT} ranges.")
        else if (entry.count { it.isDigit() } >= 6 && prefix == null) Secondary("Enter a US area code and the next three digits. Toll-free ranges can't be blocked.")
        model.settings.blockedPrefixes.sorted().forEach { item ->
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(BlockedPrefixes.display(item), Modifier.weight(1f), fontWeight = FontWeight.SemiBold)
                val removeLabel = stringResource(R.string.cd_remove_item, BlockedPrefixes.display(item))
                TextButton({ model.setPrefix(item, false) }, Modifier.semantics { contentDescription = removeLabel }) { Text("Remove", color = Junk.coral) }
            }
        }
    }
}

@Composable
fun MyListsCard(model: AppViewModel) {
    var entry by remember { mutableStateOf("") }
    val number = Numbers.phoneNumber(entry)?.takeIf { it >= Numbers.MINIMUM_BLOCKABLE }
    JunkCard {
        Text("Your lists", Modifier.heading(), style = MaterialTheme.typography.titleLarge)
        Secondary("Always Allow numbers always ring. Blocked numbers are rejected before they ring.")
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                entry, { entry = it }, Modifier.weight(1f), label = { Text("Add a number") }, singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone), colors = fieldColors(),
                shape = RoundedCornerShape(14.dp),
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SoftButton("Always allow", enabled = number != null) { number?.let { model.setAllowed(it, true); entry = "" } }
            SoftButton("Block", color = Junk.coral, enabled = number != null) { number?.let { model.setBlocked(it, true); entry = "" } }
        }
        NumberList("Always allow", model.settings.allowedCallNumbers.sorted(), Junk.mint) { model.setAllowed(it, false) }
        NumberList("Blocked by you", model.settings.personallyBlockedCallNumbers.sorted(), Junk.coral) { model.setBlocked(it, false) }
    }
}

@Composable
private fun NumberList(title: String, numbers: List<Long>, color: Color, onRemove: (Long) -> Unit) {
    if (numbers.isEmpty()) return
    Eyebrow(title, color)
    numbers.forEach { n ->
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(Numbers.pretty(n), Modifier.weight(1f))
            val removeLabel = stringResource(R.string.cd_remove_item, Numbers.pretty(n))
            TextButton({ onRemove(n) }, Modifier.semantics { contentDescription = removeLabel }) { Text("Remove", color = Junk.secondary) }
        }
    }
}
