package net.sitekings.blockthejunk.ui

import android.app.role.RoleManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.widget.Toast

/** Small wrappers around system actions. Nothing here sends anything by itself: the user finishes every step in another app. */
object Device {
    fun toast(context: Context, text: String) = Toast.makeText(context, text, Toast.LENGTH_LONG).show()

    fun copy(context: Context, label: String, text: String) {
        val clipboard = context.getSystemService(ClipboardManager::class.java) ?: return
        val clip = ClipData.newPlainText(label, text)
        // A complaint carries the user's name and address, so keep it out of the clipboard preview.
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            clip.description.extras = android.os.PersistableBundle().apply { putBoolean(android.content.ClipDescription.EXTRA_IS_SENSITIVE, true) }
        }
        clipboard.setPrimaryClip(clip)
    }

    fun readClipboard(context: Context): String? {
        val clipboard = context.getSystemService(ClipboardManager::class.java) ?: return null
        val item = clipboard.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0) ?: return null
        return item.coerceToText(context)?.toString()
    }

    /** Opens an official website in the browser. Opening a form never counts as filing it. */
    fun openUrl(context: Context, url: String): Boolean {
        require(url.startsWith("https://")) { "HTTPS only" }
        return start(context, Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    }

    fun composeText(context: Context, recipient: String, body: String): Boolean =
        start(context, Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:$recipient")).putExtra("sms_body", body))

    fun composeEmail(context: Context, recipient: String, subject: String, body: String): Boolean =
        start(
            context,
            Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:$recipient")).putExtra(Intent.EXTRA_SUBJECT, subject).putExtra(Intent.EXTRA_TEXT, body),
        )

    fun canSendText(context: Context): Boolean =
        context.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)

    fun isScreeningRoleHeld(context: Context): Boolean {
        val roles = context.getSystemService(RoleManager::class.java) ?: return false
        return roles.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING) && roles.isRoleHeld(RoleManager.ROLE_CALL_SCREENING)
    }

    fun isScreeningRoleAvailable(context: Context): Boolean =
        context.getSystemService(RoleManager::class.java)?.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING) == true

    fun screeningRoleIntent(context: Context): Intent? =
        context.getSystemService(RoleManager::class.java)?.takeIf { it.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING) }
            ?.createRequestRoleIntent(RoleManager.ROLE_CALL_SCREENING)

    private fun start(context: Context, intent: Intent): Boolean =
        try {
            context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
}
