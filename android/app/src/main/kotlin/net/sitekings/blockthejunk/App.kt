package net.sitekings.blockthejunk

import android.app.Application
import android.os.Build
import kotlinx.coroutines.flow.MutableSharedFlow
import net.sitekings.blockthejunk.data.AesGcmBox
import net.sitekings.blockthejunk.data.FileStore
import net.sitekings.blockthejunk.data.KeystoreKey
import net.sitekings.blockthejunk.data.Repository
import net.sitekings.blockthejunk.net.CommunityClient
import net.sitekings.blockthejunk.net.Refresher
import net.sitekings.blockthejunk.net.Submitter
import net.sitekings.blockthejunk.net.Telemetry
import net.sitekings.blockthejunk.screening.Notifier
import net.sitekings.blockthejunk.screening.RefreshWorker
import java.io.File

class App : Application() {
    /** Encrypted files for personal data; the public community lists are plain. Both stay out of backups. */
    val repo: Repository by lazy {
        val root = File(noBackupFilesDir, "data")
        Repository(FileStore(File(root, "secure"), AesGcmBox(KeystoreKey::get)), FileStore(File(root, "public")))
    }

    val client: CommunityClient by lazy {
        CommunityClient(appVersion = BuildConfigInfo.version(this), osVersion = Build.VERSION.RELEASE)
    }

    val telemetry: Telemetry by lazy {
        Telemetry(client, isEnabled = { repo.settings().shareUsage }, installId = { repo.installId() })
    }

    val refreshUpdates = MutableSharedFlow<Unit>(extraBufferCapacity = 1)
    val submitter: Submitter by lazy { Submitter(repo, client, telemetry) }
    val refresher: Refresher by lazy { Refresher(repo, client, telemetry) }

    override fun onCreate() {
        super.onCreate()
        // Hardening: a system-service failure here (notification channel, WorkManager init)
        // must never take down cold start. Each step fails quietly; the app still opens.
        runCatching { Notifier.createChannel(this) }
        runCatching { RefreshWorker.schedule(this) }
    }
}

object BuildConfigInfo {
    fun version(app: Application): String =
        try {
            app.packageManager.getPackageInfo(app.packageName, 0).versionName ?: "0"
        } catch (_: Exception) {
            "0"
        }
}
