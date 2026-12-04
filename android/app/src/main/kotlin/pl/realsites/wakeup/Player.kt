package pl.realsites.wakeup

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.util.Log

/** One player for previews and alarms; plays on the alarm stream so it sounds the same both ways. */
object Player {
    private var mp: MediaPlayer? = null
    private var onEnd: (() -> Unit)? = null
    var listener: ((Boolean) -> Unit)? = null

    val isPlaying get() = mp != null

    fun play(ctx: Context, path: String, gain: Float, done: (() -> Unit)? = null, loop: Boolean = false, startMs: Int = 0) {
        // swapping the sound (an edit while looping) ends the old one quietly: no "stopped" blink in the app
        mp?.let { old -> mp = null; onEnd = null; try { old.stop() } catch (_: Exception) {}; old.release() }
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
        p.start()
        mp = p
        onEnd = done
        listener?.invoke(true)
        Log.i("WakeUp", "playing $path gain $gain")
    }

    fun stop() {
        if (mp == null) return
        finish()
    }

    private fun finish() {
        val p = mp ?: return
        mp = null
        try { p.stop() } catch (_: Exception) {}
        p.release()
        val end = onEnd
        onEnd = null
        end?.invoke()
        listener?.invoke(false)
    }
}
