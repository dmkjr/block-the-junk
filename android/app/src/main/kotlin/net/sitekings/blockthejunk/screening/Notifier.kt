package net.sitekings.blockthejunk.screening

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import net.sitekings.blockthejunk.R
import net.sitekings.blockthejunk.core.Decision
import net.sitekings.blockthejunk.core.Numbers
import net.sitekings.blockthejunk.core.Outcome
import net.sitekings.blockthejunk.ui.MainActivity

/** Local notifications for calls this app screened. Nothing here leaves the phone. */
object Notifier {
    const val CHANNEL = "screened"
    const val EXTRA_OPEN = "open"
    const val OPEN_CALLS = "calls"

    fun createChannel(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(CHANNEL, context.getString(R.string.channel_screened), NotificationManager.IMPORTANCE_DEFAULT)
        channel.description = context.getString(R.string.channel_screened_description)
        manager.createNotificationChannel(channel)
    }

    /** Before Android 13 notifications need no permission, only that they aren't switched off. */
    fun canNotify(context: Context): Boolean {
        val allowed = Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        return allowed && context.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() == true
    }

    fun notifyScreened(context: Context, number: Long?, decision: Decision, at: Long) {
        if (decision.outcome == Outcome.ALLOWED || !canNotify(context)) return
        val who = number?.let { Numbers.pretty(it) } ?: "a hidden number"
        val (title, text) = when (decision.outcome) {
            Outcome.BLOCKED -> "Blocked a call" to "Blocked $who. ${decision.why.text}."
            Outcome.SILENCED -> "Silenced a suspected spam call" to "Silenced $who. People recently complained about it."
            else -> "Possible spam call" to "$who may be spam. People recently complained about it."
        }
        val open = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java).putExtra(EXTRA_OPEN, OPEN_CALLS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_shield)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .build()
        try {
            context.getSystemService(NotificationManager::class.java)?.notify((at % Int.MAX_VALUE).toInt(), notification)
        } catch (_: SecurityException) {
            // Permission revoked between the check and the call. Screening already finished.
        }
    }
}
