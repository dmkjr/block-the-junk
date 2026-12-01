package net.sitekings.blockthejunk.ui

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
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
import androidx.compose.ui.graphics.toArgb
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.runtime.rememberUpdatedState
import net.sitekings.blockthejunk.screening.Notifier

class MainActivity : ComponentActivity() {
    private val model: AppViewModel by viewModels()
    private var roleTick by mutableIntStateOf(0)

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Junk.ink.toArgb()),
            navigationBarStyle = SystemBarStyle.dark(Junk.ink.toArgb()),
        )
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
        when {
            intent?.action == Intent.ACTION_SEND && intent.type?.startsWith("text/") == true -> {
                val text = intent.getStringExtra(Intent.EXTRA_TEXT).orEmpty().take(8000)
                if (text.isNotBlank()) model.openShared(text)
            }
            intent?.getStringExtra(Notifier.EXTRA_OPEN) == Notifier.OPEN_CALLS -> {
                model.stack.clear()
                model.stack.add(Screen.Calls)
            }
        }
    }

    companion object {
        val notificationPermission: String? = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.POST_NOTIFICATIONS else null
    }
}
