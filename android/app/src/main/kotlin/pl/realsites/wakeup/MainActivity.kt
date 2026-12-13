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
    private var pick: Pair<String, MethodChannel.Result>? = null // the WAV path to write, the waiting answer

    companion object { private const val PICK_SAMPLE = 7 }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "wakeup")
        channel = ch
        Player.listener = { playing ->
            val ringing = Player.isRinging
            runOnUiThread { channel?.invokeMethod("playing", mapOf("playing" to playing, "ringing" to ringing)) }
        }
        ch.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "filesDir" -> result.success(filesDir.absolutePath)
                    "pickSample" -> {
                        pick?.second?.success(null)
                        pick = call.argument<String>("dest")!! to result
                        @Suppress("DEPRECATION")
                        startActivityForResult(
                            Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
                                // flac and mp3 under every name file managers give them
                                .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(
                                    "audio/*", "audio/flac", "audio/x-flac", "audio/mpeg", "audio/mp3", "application/ogg",
                                )),
                            PICK_SAMPLE,
                        )
                    }
                    "decodeFile" -> {
                        val src = call.argument<String>("src")!!
                        val dest = call.argument<String>("dest")!!
                        Thread {
                            try {
                                Decoder.toWav(this, android.net.Uri.fromFile(java.io.File(src)), java.io.File(dest))
                                runOnUiThread { result.success(null) }
                            } catch (e: Exception) {
                                android.util.Log.e("WakeUp", "decodeFile failed", e)
                                runOnUiThread { result.error("decode", e.message ?: "decode", null) }
                            }
                        }.start()
                    }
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
                            "lockScreen" to LockScreen.allowed(this),
                            "playing" to Player.isPlaying,
                            "ringing" to Player.isRinging,
                        ))
                    }
                    "showAlarmVolume" -> {
                        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        audio.adjustStreamVolume(AudioManager.STREAM_ALARM, AudioManager.ADJUST_SAME, AudioManager.FLAG_SHOW_UI)
                        result.success(null)
                    }
                    "openLockScreenSettings" -> { LockScreen.openSettings(this); result.success(null) }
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

    /** The picked file is decoded off the main thread; the answer is its name, null when nothing was picked. */
    @Deprecated("the Flutter activity still delivers results here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_SAMPLE) return
        val (dest, result) = pick ?: return
        pick = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) return result.success(null)
        Thread {
            try {
                Decoder.toWav(this, uri, java.io.File(dest))
                val name = contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
                runOnUiThread { result.success(name ?: "Sampel") }
            } catch (e: Exception) {
                android.util.Log.e("WakeUp", "sample decode failed", e)
                runOnUiThread { result.error("decode", e.message ?: "nie udało się odczytać pliku", null) }
            }
        }.start()
    }

    override fun onDestroy() {
        Player.listener = null
        channel = null
        super.onDestroy()
    }
}
