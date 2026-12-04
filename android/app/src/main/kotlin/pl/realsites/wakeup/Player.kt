package pl.realsites.wakeup

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.VolumeShaper
import android.os.Handler
import android.os.Looper
import android.util.Log

/**
 * One player for previews and alarms; plays on the alarm stream so it sounds the same both ways.
 * Nothing ever starts or stops on a hard edge (that is a click): every start fades in, every stop and every swap
 * (an edit while looping) fades out, so a swap is a short crossfade.
 */
object Player {
    private const val FADE_IN_MS = 40L
    private const val FADE_OUT_MS = 80L

    private var mp: MediaPlayer? = null
    private var onEnd: (() -> Unit)? = null
    private val main = Handler(Looper.getMainLooper())
    var listener: ((Boolean) -> Unit)? = null

    val isPlaying get() = mp != null
    /** An alarm (not a preview) is sounding: only the ring service passes `done`. */
    val isRinging get() = mp != null && onEnd != null

    fun play(ctx: Context, path: String, gain: Float, done: (() -> Unit)? = null, loop: Boolean = false, startMs: Int = 0) {
        // the old sound fades out under the new one: no "stopped" blink in the app, no click
        mp?.let { old -> mp = null; onEnd = null; fadeOutAndRelease(old) }
        val p = MediaPlayer()
        p.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
        )
        p.setDataSource(path)
        p.setVolume(gain, gain)
        p.setOnCompletionListener { finish() }
        p.setOnErrorListener { _, what, extra -> Log.e("WakeUp", "player error $what/$extra for $path"); finish(); true }
        p.isLooping = loop
        p.prepare()
        if (startMs > 0) p.seekTo(startMs % maxOf(1, p.duration))
        shape(p, 0f, 1f, FADE_IN_MS)
        p.start()
        mp = p
        onEnd = done
        listener?.invoke(true)
        Log.i("WakeUp", "playing $path gain $gain")
    }

    fun stop() {
        if (mp == null) return
        finish(fade = true)
    }

    private fun finish(fade: Boolean = false) {
        val p = mp ?: return
        mp = null
        if (fade) fadeOutAndRelease(p) else release(p)
        val end = onEnd
        onEnd = null
        end?.invoke()
        listener?.invoke(false)
    }

    private fun shape(p: MediaPlayer, from: Float, to: Float, ms: Long) {
        try {
            val cfg = VolumeShaper.Configuration.Builder()
                .setDuration(ms)
                .setCurve(floatArrayOf(0f, 1f), floatArrayOf(from, to))
                .setInterpolatorType(VolumeShaper.Configuration.INTERPOLATOR_TYPE_CUBIC)
                .build()
            p.createVolumeShaper(cfg).apply(VolumeShaper.Operation.PLAY)
        } catch (e: Exception) {
            Log.w("WakeUp", "fade unavailable: $e")
        }
    }

    private fun fadeOutAndRelease(p: MediaPlayer) {
        p.setOnCompletionListener(null)
        p.setOnErrorListener(null)
        try {
            if (p.isPlaying) {
                shape(p, 1f, 0f, FADE_OUT_MS)
                main.postDelayed({ release(p) }, FADE_OUT_MS + 20)
                return
            }
        } catch (_: Exception) {}
        release(p)
    }

    private fun release(p: MediaPlayer) {
        try { p.stop() } catch (_: Exception) {}
        p.release()
    }
}
