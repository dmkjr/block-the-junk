package net.sitekings.blockthejunk.screening

import android.telecom.Call
import android.util.Log
import android.telecom.CallScreeningService
import android.telecom.TelecomManager
import net.sitekings.blockthejunk.App
import net.sitekings.blockthejunk.core.Decision
import net.sitekings.blockthejunk.core.Numbers
import net.sitekings.blockthejunk.core.Outcome
import net.sitekings.blockthejunk.core.ScreenedCall
import net.sitekings.blockthejunk.core.ScreeningEngine
import net.sitekings.blockthejunk.core.ScreeningLists
import net.sitekings.blockthejunk.core.Why
import java.time.Instant

/**
 * Judges each incoming call on the device from lists saved on the phone. No network, no call log. The system allows about
 * five seconds, so the answer is sent first and the history and notification follow. Any failure lets the call ring.
 */
class JunkCallScreeningService : CallScreeningService() {
    override fun onScreenCall(callDetails: Call.Details) {
        var number: Long? = null
        var decision = Decision(Outcome.ALLOWED, Why.ERROR)
        var lists: ScreeningLists? = null
        try {
            if (callDetails.callDirection == Call.Details.DIRECTION_INCOMING) {
                number = callerNumber(callDetails)
                lists = (application as App).repo.screeningLists()
                decision = ScreeningEngine.decide(number, lists)
            } else {
                decision = Decision(Outcome.ALLOWED, Why.NOT_LISTED)
            }
        } catch (_: Throwable) {
            decision = Decision(Outcome.ALLOWED, Why.ERROR)
        }
        respond(callDetails, decision)
        // The outcome and reason only, never the number, so the log shows what happened without recording who called.
        Log.i(TAG, "screened incoming call: outcome=${decision.outcome} why=${decision.why}")

        // Everything below is best effort and can never change the answer.
        try {
            if (decision.outcome != Outcome.ALLOWED || decision.why == Why.ERROR) {
                val now = Instant.now()
                val app = application as App
                app.repo.appendCall(ScreenedCall(now, number?.let { "+$it" } ?: "", decision.outcome.label, decision.why.text))
                if (lists?.settings?.notifyScreenedCalls != false) Notifier.notifyScreened(this, number, decision, now.epochSecond)
            }
        } catch (_: Throwable) {
        }
    }

    private companion object {
        const val TAG = "BlockTheJunk"
    }

    private fun respond(details: Call.Details, decision: Decision) {
        val builder = CallScreeningService.CallResponse.Builder()
        when {
            decision.reject -> builder.setDisallowCall(true).setRejectCall(true).setSkipNotification(true)
            decision.silence -> builder.setSilenceCall(true)
        }
        respondToCall(details, builder.build())
    }

    /** Null for a hidden number. A number that cannot be a US or international caller ID counts as 0 and is never blocked. */
    private fun callerNumber(details: Call.Details): Long? {
        val handle = details.handle
        if (handle == null || details.handlePresentation != TelecomManager.PRESENTATION_ALLOWED) return null
        val raw = handle.schemeSpecificPart.orEmpty()
        return Numbers.phoneNumber(raw) ?: 0L
    }
}
