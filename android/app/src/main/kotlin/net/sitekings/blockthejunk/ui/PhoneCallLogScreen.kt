package net.sitekings.blockthejunk.ui

import android.Manifest
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import net.sitekings.blockthejunk.core.Numbers
import net.sitekings.blockthejunk.data.CallLogReader
import java.time.Instant

/**
 * The phone's own recent calls, read only after the user grants [Manifest.permission.READ_CALL_LOG]
 * from this screen. Each row offers the same actions as the rest of the app: block the caller,
 * always allow, or open a report. Nothing is copied into this app until one of those is tapped.
 */
@Composable
fun PhoneCallLogScreen(model: AppViewModel) {
    val context = LocalContext.current
    var granted by remember { mutableStateOf(CallLogReader.isPermissionGranted(context)) }
    var rows by remember { mutableStateOf<List<CallLogReader.Row>?>(null) }
    var asked by remember { mutableStateOf(false) }

    val permissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { isGranted ->
        granted = isGranted
        rows = if (isGranted) CallLogReader.read(context) else null
    }

    LaunchedEffect(Unit) {
        if (granted) rows = CallLogReader.read(context)
    }

    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        JunkCard {
            Eyebrow("This phone only")
            Secondary("Your phone's recent calls, read on this device so you can block junk callers without switching apps. Nothing is copied into Block The Junk unless you tap Block, Always allow, or Report.")
            if (!granted) {
                SoftButton(
                    "Show recent calls",
                    Modifier.semantics { contentDescription = "Show recent calls" },
                ) {
                    asked = true
                    permissionLauncher.launch(Manifest.permission.READ_CALL_LOG)
                }
                if (asked) {
                    Secondary("Android asks once per app. Without this permission the rest of the app works exactly the same.")
                }
            }
        }

        val list = rows
        when {
            list == null && !granted -> Unit
            list.isNullOrEmpty() -> JunkCard {
                Text("Nothing to review yet", Modifier.heading(), style = MaterialTheme.typography.titleLarge)
                Secondary("Recent calls from your phone show up here once the permission is on.")
            }
            else -> list.forEach { row -> CallLogRow(row, model) }
        }
    }
}

@Composable
private fun CallLogRow(row: CallLogReader.Row, model: AppViewModel) {
    val number = Numbers.phoneNumber(row.number)
    val who = number?.let { Numbers.pretty(it) } ?: "Hidden number"
    JunkCard {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (row.missed) StatusPill("Missed", Junk.amber)
                Text(
                    formatTime(Instant.ofEpochMilli(row.at)),
                    color = Junk.secondary,
                    style = MaterialTheme.typography.bodySmall,
                )
            }
            Text(who, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        }
        if (number != null && Numbers.isBlockable(number)) {
            val blocked = number in model.settings.personallyBlockedCallNumbers
            val allowed = number in model.settings.allowedCallNumbers
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                when {
                    blocked -> StatusPill("On your block list", Junk.mint)
                    allowed -> StatusPill("On Always Allow", Junk.sky)
                    else -> {
                        SoftButton(
                            "Block caller",
                            Modifier.semantics { contentDescription = "Block $who" },
                        ) { model.setBlocked(number, true) }
                        SoftButton(
                            "Always allow",
                            Modifier.semantics { contentDescription = "Always allow $who" },
                        ) { model.setAllowed(number, true) }
                    }
                }
                SoftButton("Report", Modifier.semantics { contentDescription = "Report $who" }) {
                    model.push(Screen.Report(prefill = "+$number", kind = "call", source = "call-log"))
                }
            }
        }
    }
}