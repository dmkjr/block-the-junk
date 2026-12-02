package net.sitekings.blockthejunk.ui

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import net.sitekings.blockthejunk.R
import net.sitekings.blockthejunk.core.Destination
import net.sitekings.blockthejunk.core.Profile
import net.sitekings.blockthejunk.screening.Notifier

private const val STEPS = 5

/** Welcome, optional complaint details, protection role, where reports go, review. Nothing is turned on without a tap. */
@Composable
fun SetupWizard(model: AppViewModel, roleTick: Int, onRoleChanged: () -> Unit) {
    var step by rememberSaveable { mutableIntStateOf(0) }
    // Starts from what is already saved, so running the setup again doesn't blank it. Survives rotation.
    var profile by rememberSaveable(stateSaver = profileSaver) { mutableStateOf(model.vault.profile) }
    val context = LocalContext.current
    val held = remember(roleTick) { Device.isScreeningRoleHeld(context) }
    val available = remember(roleTick) { Device.isScreeningRoleAvailable(context) }
    val canNotify = remember(roleTick) { Notifier.canNotify(context) }
    val roleLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { onRoleChanged() }
    val notificationLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { onRoleChanged() }

    Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
        val progress = stringResource(R.string.cd_step_progress, step + 1, STEPS)
        Row(Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 14.dp).mergedRow(progress), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            repeat(STEPS) { i ->
                Spacer(
                    Modifier.weight(1f).height(4.dp).then(
                        Modifier.androidBackground(if (i <= step) Junk.mint else Junk.raised),
                    ),
                )
            }
        }
        Column(Modifier.weight(1f)) {
            Body {
                when (step) {
                    0 -> {
                        Image(painterResource(R.drawable.ic_mark), contentDescription = null, modifier = Modifier.size(72.dp))
                        Eyebrow("Block The Junk")
                        Text("Let's make every junk call count.", Modifier.heading(), style = MaterialTheme.typography.headlineSmall)
                        Secondary("Block spam calls on this phone, keep evidence, and file complaints where they matter. Free, open source and private.")
                        JunkCard {
                            Feature("01", "Turn on call screening", "Android checks each call against your lists before it rings.")
                            Feature("02", "Add complaint details (optional)", "Fill in complaints you choose to send. Your name and address stay on this phone.")
                            Feature("03", "Choose where reports go", "Agencies when you choose. Community sharing only if you opt in.")
                            Feature("04", "Report junk", "Share a text or number from any app, or type it in.")
                        }
                        JunkCard {
                            Text("No account. No ads. No tracking.", style = MaterialTheme.typography.titleMedium)
                            Secondary("Block The Junk never reads your call log, contacts or text messages.")
                        }
                    }
                    1 -> {
                        Eyebrow("Optional")
                        Text(stringResource(R.string.setup_details_title), Modifier.heading(), style = MaterialTheme.typography.headlineSmall)
                        Secondary(stringResource(R.string.setup_details_body))
                        JunkCard {
                            ProfileFields(profile) { profile = it }
                        }
                        Secondary(stringResource(R.string.setup_details_privacy))
                    }
                    2 -> {
                        Eyebrow("Protection")
                        Text("Stop reported junk before it rings.", Modifier.heading(), style = MaterialTheme.typography.headlineSmall)
                        Secondary("Android asks you to pick one call screening app. Block The Junk checks each incoming call on this phone, with no network. If anything goes wrong the call rings normally. Emergency calls are never touched.")
                        JunkCard {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Text("Call screening", style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                                StatusPill(if (held) "On" else "Off", if (held) Junk.mint else Junk.amber)
                            }
                            if (!held) {
                                if (available) PrimaryButton("Choose Block The Junk") { Device.screeningRoleIntent(context)?.let { roleLauncher.launch(it) } }
                                else Secondary("This phone doesn't offer call screening apps. You can still log and report junk.")
                            }
                        }
                        JunkCard {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Text("Notifications", style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                                StatusPill(if (canNotify) "On" else "Off", if (canNotify) Junk.mint else Junk.amber)
                            }
                            Secondary("Get a note when a call is blocked or looks like spam.")
                            if (!canNotify && Build.VERSION.SDK_INT >= 33) SoftButton("Allow notifications") { notificationLauncher.launch(Manifest.permission.POST_NOTIFICATIONS) }
                        }
                        Secondary(stringResource(R.string.text_filter_android_short))
                    }
                    3 -> {
                        Eyebrow("Where reports go")
                        Text("One report. Every place that can act on it.", Modifier.heading(), style = MaterialTheme.typography.headlineSmall)
                        Secondary("You file on the official sites yourself. Pick the places you want to see after you save a report.")
                        JunkCard {
                            Destination.visible(Device.canSendText(context)).forEach { d ->
                                ToggleRow(d.shortTitle, d.kindsLabel + if (d == Destination.COMMUNITY) ". Off until you turn it on." else "", model.settings.isEnabled(d)) { model.setDestination(d, it) }
                            }
                        }
                        Secondary("If you turn on community sharing, the sender, message and time go to the community database with a random ID you can reset.")
                    }
                    else -> {
                        Eyebrow("Review")
                        Text("You're ready to report junk.", Modifier.heading(), style = MaterialTheme.typography.headlineSmall)
                        JunkCard {
                            Summary("Complaint details", if (model.vault.profile.readyForFcc) "Saved on this phone" else if (model.vault.profile != Profile()) "Partly filled in" else "Not added")
                            Summary("Call screening", if (held) "On" else "Off")
                            Summary("Notifications", if (canNotify) "On" else "Off")
                            Summary("Community sharing", if (model.settings.communityEnabled) "On" else "Off")
                            Summary("Usage statistics", if (model.settings.shareUsage) "On" else "Off")
                            Summary("Filing options", Destination.visible(Device.canSendText(context)).filter { !it.automatic && model.settings.isEnabled(it) }.joinToString(", ") { it.shortTitle }.ifEmpty { "None" })
                        }
                        Secondary("You can add or change your name and address any time in You > Complaint details. Change anything here in You.")
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            if (step > 0) TextButton({ step-- }) { Text("Back", color = Junk.secondary) }
            Spacer(Modifier.weight(1f))
            val detailsStep = step == 1
            val detailsEmpty = profile == Profile()
            PrimaryButtonSmall(
                when {
                    step == STEPS - 1 -> "Finish"
                    detailsStep && detailsEmpty && model.vault.profile == Profile() -> "Skip for now"
                    step == 2 && !held -> "Skip for now"
                    else -> "Continue"
                },
            ) {
                if (detailsStep && profile != model.vault.profile) model.saveProfile(profile.copy(state = profile.state.trim()))
                if (step == STEPS - 1) {
                    model.finishSetup()
                    model.pop()
                } else {
                    step++
                }
            }
        }
    }
}

private val profileSaver = androidx.compose.runtime.saveable.Saver<Profile, String>(
    save = { it.toJson().toString() },
    restore = { Profile.fromJson(org.json.JSONObject(it)) },
)

@Composable
private fun Feature(number: String, title: String, detail: String) {
    Row(Modifier.mergedRow(), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(number, Modifier.clearAndSetSemantics {}, color = Junk.mint, style = MaterialTheme.typography.titleLarge)
        Column {
            Text(title, style = MaterialTheme.typography.titleMedium)
            Secondary(detail)
        }
    }
}

@Composable
private fun Summary(label: String, value: String) {
    Row(Modifier.fillMaxWidth().mergedRow("$label: $value"), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(label, Modifier.weight(1f), color = Junk.secondary)
        Text(value, Modifier.weight(1f))
    }
}

@Composable
private fun PrimaryButtonSmall(text: String, onClick: () -> Unit) {
    PrimaryButton(text, Modifier.padding(start = 16.dp).then(Modifier.fillMaxWidth(0.6f)), onClick = onClick)
}

private fun Modifier.androidBackground(color: androidx.compose.ui.graphics.Color) =
    this.then(Modifier.background(color, androidx.compose.foundation.shape.RoundedCornerShape(50)))
