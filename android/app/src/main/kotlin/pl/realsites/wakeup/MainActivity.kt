package pl.realsites.wakeup

import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** The one channel to Dart (`lib/core/native.dart`). */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "wakeup")
        channel = ch
        Player.listener = { playing -> runOnUiThread { channel?.invokeMethod("playing", playing) } }
        ch.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "filesDir" -> result.success(filesDir.absolutePath)
                    "reschedule" -> { Scheduler.reschedule(this); result.success(null) }
                    "play" -> {
                        Player.play(
                            this,
                            call.argument<String>("path")!!,
                            (call.argument<Double>("gain") ?: 1.0).toFloat(),
                            loop = call.argument<Boolean>("loop") ?: false,
                            startMs = call.argument<Int>("startMs") ?: 0,
                        )
                        result.success(null)
                    }
                    "stop" -> { stopService(Intent(this, RingService::class.java)); Player.stop(); result.success(null) }
                    "status" -> {
                        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val alarms = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                        val exact = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()
                        result.success(mapOf(
                            "volume" to audio.getStreamVolume(AudioManager.STREAM_ALARM),
                            "max" to audio.getStreamMaxVolume(AudioManager.STREAM_ALARM),
                            "exact" to exact,
                            "playing" to Player.isPlaying,
                        ))
                    }
                    "showAlarmVolume" -> {
                        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        audio.adjustStreamVolume(AudioManager.STREAM_ALARM, AudioManager.ADJUST_SAME, AudioManager.FLAG_SHOW_UI)
                        result.success(null)
                    }
                    "openExactAlarmSettings" -> {
                        if (Build.VERSION.SDK_INT >= 31) {
                            startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:$packageName")))
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                android.util.Log.e("WakeUp", "channel ${call.method} failed", e)
                result.error("native", "${call.method}: ${e.message}", null)
            }
        }
    }

    override fun onDestroy() {
        Player.listener = null
        channel = null
        super.onDestroy()
    }
}
