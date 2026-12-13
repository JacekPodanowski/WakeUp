package pl.realsites.wakeup

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import java.io.File

/**
 * Plays one alarm and stops by itself. Holds a wake lock only while playing. The quiet notification (required for a
 * foreground service) carries a "Zatrzymaj" action and a full-screen intent: the black `RingActivity`, a tap on it stops.
 */
class RingService : Service() {
    private var lock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            Player.stop()
            stopSelf()
            return START_NOT_STICKY
        }
        foreground()
        lock = (getSystemService(POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "WakeUp:ring").apply { acquire(10 * 60 * 1000L) }

        var wav = intent?.getStringExtra("wav")
        if (wav == null || !File(wav).exists()) {
            // the sound was re-rendered after scheduling: take any rendered alarm sound rather than stay silent
            wav = File(filesDir, "render").listFiles()?.firstOrNull { it.name.endsWith(".wav") }?.absolutePath
            Log.w("WakeUp", "alarm sound missing, fallback $wav")
        }
        if (wav == null) { stopSelf(); return START_NOT_STICKY }
        try {
            Player.play(this, wav, intent?.getFloatExtra("gain", 1f) ?: 1f, done = { stopSelf() })
        } catch (e: Exception) {
            Log.e("WakeUp", "ring failed", e)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun foreground() {
        val nm = getSystemService(NotificationManager::class.java)
        // high importance, or the full-screen intent would not open over the lock screen; still silent
        nm.createNotificationChannel(NotificationChannel(CHANNEL, "Budzik", NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(null, null)
            enableVibration(false)
        })
        val stop = PendingIntent.getService(this, 2, Intent(this, RingService::class.java).setAction(ACTION_STOP), PendingIntent.FLAG_IMMUTABLE)
        val ring = Intent(this, RingActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
        val open = PendingIntent.getActivity(this, 3, ring, PendingIntent.FLAG_IMMUTABLE)
        val n = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_wave)
            .setContentTitle("Budzik gra")
            .setContentIntent(open)
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_ALARM)
            .setFullScreenIntent(open, true)
            .addAction(Notification.Action.Builder(null, "Zatrzymaj", stop).build())
            .build()
        if (Build.VERSION.SDK_INT >= 29) startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        else startForeground(1, n)
        try { startActivity(ring) } catch (e: Exception) { Log.i("WakeUp", "ring screen: only the notification may open it ($e)") }
    }

    override fun onDestroy() {
        Player.stop()
        RingActivity.current?.let { a -> a.runOnUiThread { a.finish() } } // the ring is over: so is its screen
        lock?.let { if (it.isHeld) it.release() }
        super.onDestroy()
    }

    companion object {
        const val CHANNEL = "ring2"
        const val ACTION_STOP = "pl.realsites.wakeup.STOP"
    }
}
