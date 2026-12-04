package pl.realsites.wakeup

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** The alarm fired: play it in the foreground service. Boot, app update or a clock change: set the next one again. */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        if (intent.action == Scheduler.ACTION_RING) {
            val svc = Intent(ctx, RingService::class.java)
                .putExtra("wav", intent.getStringExtra("wav"))
                .putExtra("gain", intent.getFloatExtra("gain", 1f))
            ctx.startForegroundService(svc)
        }
        Scheduler.reschedule(ctx)
    }
}
