package net.sitekings.blockthejunk.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Checkbox
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import net.sitekings.blockthejunk.core.Numbers
import net.sitekings.blockthejunk.core.ScreenshotNumbers

/**
 * A screenshot of a call history was shared into the app. The text is read on this phone with
 * ML Kit (the image never leaves the device and is never kept), every number found is listed,
 * and each one starts selected: the user de-selects anything they do not want acted on, then
 * one tap blocks the rest.
 */
@Composable
fun ScreenshotImportScreen(model: AppViewModel, screen: Screen.ScreenshotImport) {
    val context = LocalContext.current
    var state by remember { mutableStateOf<ImportStatus>(ImportStatus.Working) }
    val selected = remember { mutableStateMapOf<String, Boolean>() }

    LaunchedEffect(screen) {
        val numbers = withContext(Dispatchers.IO) {
            runCatching { readNumbersFromImages(context, screen) }.getOrNull()
        }
        if (numbers.isNullOrEmpty()) {
            state = ImportStatus.NothingFound
        } else {
            numbers.forEach { selected[it] = true }
            state = ImportStatus.Ready(numbers)
        }
    }

    val ready = (state as? ImportStatus.Ready)?.numbers.orEmpty()
    val chosen = ready.filter { selected[it] == true }

    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        JunkCard {
            Eyebrow("Read on this phone")
            Secondary("Numbers were read from the image on this device. The image itself is never kept or uploaded. Deselect anything you do not want to act on, then block the rest.")
        }

        when (val current = state) {
            ImportStatus.Working -> JunkCard {
                Text("Reading the image…", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                Secondary("This happens on your phone; the image never leaves it.")
            }
            ImportStatus.NothingFound -> JunkCard {
                Text(
                    screen.fallbackNote.ifBlank { "No phone numbers were found in that image." },
                    style = MaterialTheme.typography.bodyLarge,
                )
                Secondary("You can still report the caller by hand from the Protect tab.")
                SoftButton("Open report form") { model.push(Screen.Report(kind = "call", source = "share")) }
            }
            is ImportStatus.Ready -> {
                ready.forEach { number ->
                    val digits = Numbers.phoneNumber(number)
                    val pretty = digits?.let { Numbers.pretty(it) } ?: number
                    val blockable = digits != null && Numbers.isBlockable(digits)
                    JunkCard {
                        Row(
                            Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            Checkbox(
                                checked = selected[number] == true,
                                onCheckedChange = { selected[number] = it },
                                enabled = blockable,
                            )
                            Text(pretty, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold)
                        }
                        if (!blockable) Secondary("Too short to be a caller number; nothing to block here.")
                    }
                }
                JunkCard {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SoftButton("Select all") { ready.forEach { selected[it] = true } }
                        SoftButton("Clear all") { ready.forEach { selected[it] = false } }
                    }
                    PrimaryButton("Block ${chosen.size} selected", enabled = chosen.isNotEmpty()) {
                        chosen.forEach { number ->
                            val digits = Numbers.phoneNumber(number)
                            if (digits != null && Numbers.isBlockable(digits)) model.setBlocked(digits, true)
                        }
                        model.pop()
                    }
                }
            }
        }
    }
}

private sealed interface ImportStatus {
    data object Working : ImportStatus
    data object NothingFound : ImportStatus
    data class Ready(val numbers: List<String>) : ImportStatus
}

/** OCR every shared image on-device, one pass at a time, and return the normalized caller numbers. */
private fun readNumbersFromImages(context: android.content.Context, screen: Screen.ScreenshotImport): List<String> {
    val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
    val found = LinkedHashSet<String>()
    for (uri in screen.uris) {
        val image = InputImage.fromFilePath(context, uri)
        val result = Tasks.await(recognizer.process(image))
        ScreenshotNumbers.candidates(result.text).forEach { found += it }
    }
    return found.toList()
}