package pl.realsites.wakeup

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import org.json.JSONArray
import java.io.File
import java.time.Instant
import java.time.ZoneId

/**
 * Sets ONE system alarm clock: the earliest future event of `schedule.json` (written by Dart, `lib/core/store.dart`).
 * Weekly events roll forward by whole calendar weeks (keeps the wall-clock time across DST).
 * Called after every change in the app, after each ring, after boot and after a clock or zone change.
 */
object Scheduler {
    data class Event(val at: Long, val wav: String, val gain: Float)

    const val ACTION_RING = "pl.realsites.wakeup.RING"

    fun next(ctx: Context, now: Long = System.currentTimeMillis()): Event? {
        val file = File(ctx.filesDir, "schedule.json")
        if (!file.exists()) return null
        val arr = JSONArray(file.readText())
        val zone = ZoneId.systemDefault()
        var best: Event? = null
        for (i in 0 until arr.length()) {
            val o = arr.getJSONObject(i)
            var at = o.getLong("at")
            if (o.optBoolean("weekly")) {
                var t = Instant.ofEpochMilli(at).atZone(zone)
                while (t.toInstant().toEpochMilli() <= now) t = t.plusWeeks(1)
                at = t.toInstant().toEpochMilli()
            }
            if (at <= now) continue
            if (best == null || at < best.at) best = Event(at, o.getString("wav"), o.optDouble("gain", 1.0).toFloat())
        }
        return best
    }

    fun reschedule(ctx: Context) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val e = try { next(ctx) } catch (x: Exception) { Log.e("WakeUp", "schedule.json unreadable", x); null }
        val ring = Intent(ctx, AlarmReceiver::class.java).setAction(ACTION_RING)
        if (e == null) {
            am.cancel(PendingIntent.getBroadcast(ctx, 0, ring, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            Log.i("WakeUp", "no alarm ahead")
            return
        }
        ring.putExtra("wav", e.wav).putExtra("gain", e.gain)
        val pi = PendingIntent.getBroadcast(ctx, 0, ring, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        if (Build.VERSION.SDK_INT >= 31 && !am.canScheduleExactAlarms()) {
            // permission revoked: still ring, maybe a few minutes late; the app shows the fix
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, e.at, pi)
        } else {
            val show = PendingIntent.getActivity(ctx, 1, Intent(ctx, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
            am.setAlarmClock(AlarmManager.AlarmClockInfo(e.at, show), pi)
        }
        Log.i("WakeUp", "next ring at ${Instant.ofEpochMilli(e.at)} gain ${e.gain}")
    }
}
