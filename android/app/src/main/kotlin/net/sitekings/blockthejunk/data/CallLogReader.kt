package net.sitekings.blockthejunk.data

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.provider.CallLog
import androidx.core.content.ContextCompat

/**
 * Reads the phone's own call history, newest first. This is the only place the app touches
 * CallLog; the caller must hold READ_CALL_LOG and must ask the user first. Every row is
 * converted through [Numbers.phoneNumber], so anything that is not a full caller number
 * (unknown, withheld, short codes) simply becomes null and is dropped by the caller.
 */
object CallLogReader {
    /** Newest rows only; the list is a quick "review and block" surface, not an archive. */
    const val MAX_ROWS = 100

    /** True when the system is allowed to hand the call log to this app. */
    fun isPermissionGranted(context: Context): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CALL_LOG) == PackageManager.PERMISSION_GRANTED

    /** Rows for the "Recent calls" list: numbers, when the call happened, and whether it was missed. */
    data class Row(
        val number: String,
        val at: Long,
        val missed: Boolean,
    )

    /**
     * The last [maxRows] call-log rows. Returns null when the permission is missing so the UI
     * can tell the user instead of showing an empty list. Rows with no usable number are kept
     * (they show as unknown) so the list matches what the phone shows.
     */
    fun read(context: Context, maxRows: Int = MAX_ROWS): List<Row>? {
        if (!isPermissionGranted(context)) return null
        val rows = mutableListOf<Row>()
        val cursor = context.contentResolver.query(
            CallLog.Calls.CONTENT_URI,
            arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.DATE, CallLog.Calls.TYPE),
            null, null,
            "${CallLog.Calls.DATE} DESC LIMIT $maxRows",
        )
        cursor?.use {
            val numberColumn = it.getColumnIndexOrThrow(CallLog.Calls.NUMBER)
            val dateColumn = it.getColumnIndexOrThrow(CallLog.Calls.DATE)
            val typeColumn = it.getColumnIndexOrThrow(CallLog.Calls.TYPE)
            while (it.moveToNext()) {
                rows += Row(
                    number = it.getString(numberColumn).orEmpty(),
                    at = it.getLong(dateColumn),
                    missed = it.getInt(typeColumn) == CallLog.Calls.MISSED_TYPE,
                )
            }
        }
        return rows
    }
}