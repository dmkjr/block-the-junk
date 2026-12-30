package net.sitekings.blockthejunk.ui

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.runtime.rememberUpdatedState
import net.sitekings.blockthejunk.R
import net.sitekings.blockthejunk.core.QuickReport
import net.sitekings.blockthejunk.core.VCard
import net.sitekings.blockthejunk.screening.Notifier

class MainActivity : ComponentActivity() {
    private val model: AppViewModel by viewModels()
    private var roleTick by mutableIntStateOf(0)

    override fun onCreate(savedInstanceState: Bundle?) {
        // Default transparent system bars; the app paints its own ink background and pads for insets.
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) handle(intent)
        setContent {
            JunkTheme {
                val lifecycle = androidx.lifecycle.compose.LocalLifecycleOwner.current
                DisposableEffect(lifecycle) {
                    val observer = LifecycleEventObserver { _, event ->
                        if (event == Lifecycle.Event.ON_RESUME) {
                            roleTick++
                            model.reload()
                        }
                    }
                    lifecycle.lifecycle.addObserver(observer)
                    onDispose { lifecycle.lifecycle.removeObserver(observer) }
                }
                BackHandler(enabled = model.stack.isNotEmpty()) { model.back() }
                AppRoot(model, roleTick, onRoleChanged = { roleTick++ })
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    override fun onStop() {
        super.onStop()
        // Usage statistics, if the user turned them on, leave in one batch when the app goes to the background.
        Thread { runCatching { (application as net.sitekings.blockthejunk.App).telemetry.flush() } }.start()
    }

    private fun handle(intent: Intent?) {
        val action = intent?.action
        val type = intent?.type
        when {
            intent == null -> Unit
            QuickReport.shortcut(action) != null -> model.open(QuickReport.shortcut(action)!!)
            (action == Intent.ACTION_SEND || action == Intent.ACTION_SEND_MULTIPLE) && QuickReport.isVCard(type) -> {
                val cards = sharedCards(intent)
                model.open(QuickReport.sharedContact(cards, getString(R.string.share_no_number)))
            }
            (action == Intent.ACTION_SEND || action == Intent.ACTION_SEND_MULTIPLE) && QuickReport.isImage(type) ->
                model.sharedImage(sharedImageUris(intent), getString(R.string.share_image_note))
            action == Intent.ACTION_SEND && type?.startsWith("text/") == true ->
                QuickReport.sharedText(intent.getStringExtra(Intent.EXTRA_TEXT))?.let { model.open(it) }
            intent?.getStringExtra(Notifier.EXTRA_OPEN) == Notifier.OPEN_CALLS -> {
                model.stack.clear()
                model.stack.add(Screen.Calls)
            }
        }
    }

    /** vCard text from the share: inline text, or the file(s) the sender attached, read with a size cap. */
    @Suppress("DEPRECATION")
    private fun sharedCards(intent: Intent): List<String> {
        val cards = mutableListOf<String>()
        intent.getStringExtra(Intent.EXTRA_TEXT)?.let { cards += it }
        val uris = sharedImageUris(intent)
        uris.take(10).forEach { uri ->
            runCatching {
                contentResolver.openInputStream(uri)?.use { stream ->
                    val bytes = stream.readBounded(VCard.MAX_CHARS)
                    cards += bytes.toString(Charsets.UTF_8)
                }
            }
        }
        return cards
    }

    /** Image URIs from a share, oldest Android included. Capped so one share cannot open a thousand images. */
    @Suppress("DEPRECATION")
    private fun sharedImageUris(intent: Intent): List<android.net.Uri> = buildList {
        if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, android.net.Uri::class.java)?.let { add(it) }
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, android.net.Uri::class.java)?.let { addAll(it) }
        } else {
            (intent.getParcelableExtra<android.os.Parcelable>(Intent.EXTRA_STREAM) as? android.net.Uri)?.let { add(it) }
            intent.getParcelableArrayListExtra<android.os.Parcelable>(Intent.EXTRA_STREAM)?.filterIsInstance<android.net.Uri>()?.let { addAll(it) }
        }
    }.take(10)

    companion object {
        val notificationPermission: String? = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.POST_NOTIFICATIONS else null
    }
}
