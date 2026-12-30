package net.sitekings.blockthejunk.screening

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import net.sitekings.blockthejunk.App
import java.util.concurrent.TimeUnit

/** Every 6 hours: refresh the community lists the user turned on and retry waiting reports. Does nothing otherwise. */
class RefreshWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        val app = applicationContext as App
        try {
            app.submitter.drain()
            val result = app.refresher.refresh(force = false)
            app.telemetry.flush()
            if (result.ok && app.repo.queue().isEmpty()) Result.success() else Result.retry()
        } catch (_: Exception) {
            Result.retry()
        } finally {
            app.refreshUpdates.tryEmit(Unit)
        }
    }

    companion object {
        private const val PERIODIC = "refresh-community-lists"
        private const val RETRY = "retry-reports"
        private val online = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()

        fun schedule(context: Context) {
            val request = PeriodicWorkRequestBuilder<RefreshWorker>(6, TimeUnit.HOURS).setConstraints(online).build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(PERIODIC, ExistingPeriodicWorkPolicy.KEEP, request)
        }

        /** Soon, once there is a connection. Used after a report waits for the network. */
        fun runSoon(context: Context) {
            // Same hardening as App.onCreate: callers run inside viewModelScope coroutines,
            // so a WorkManager init failure here would crash the app. Fail quietly instead.
            runCatching {
                val request = OneTimeWorkRequestBuilder<RefreshWorker>().setConstraints(online).build()
                WorkManager.getInstance(context).enqueueUniqueWork(RETRY, ExistingWorkPolicy.REPLACE, request)
            }
        }
    }
}
