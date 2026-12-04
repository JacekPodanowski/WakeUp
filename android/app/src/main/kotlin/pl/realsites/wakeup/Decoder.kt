package pl.realsites.wakeup

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Any audio file the phone can play (mp3, m4a, ogg, wav, flac…) to a mono 16-bit WAV at its own sample rate,
 * at most [MAX_SECONDS] long. Dart resamples it to the synth's rate and uses it as a sound's voice.
 */
object Decoder {
    const val MAX_SECONDS = 300 // a whole wake-up track (a few minutes) fits

    fun toWav(ctx: Context, uri: Uri, out: File) {
        val ex = MediaExtractor()
        ex.setDataSource(ctx, uri, null)
        try {
            val track = (0 until ex.trackCount).firstOrNull {
                ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: error("w pliku nie ma dźwięku")
            ex.selectTrack(track)
            val inFmt = ex.getTrackFormat(track)
            var rate = inFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = inFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var float = false
            val codec = MediaCodec.createDecoderByType(inFmt.getString(MediaFormat.KEY_MIME)!!)
            codec.configure(inFmt, null, null, 0)
            codec.start()
            val mono = ByteArrayOutputStream()
            var frames = 0L
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            try {
                while (true) {
                    if (!inputDone) {
                        val i = codec.dequeueInputBuffer(10_000)
                        if (i >= 0) {
                            val n = ex.readSampleData(codec.getInputBuffer(i)!!, 0)
                            if (n < 0) {
                                codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                inputDone = true
                            } else {
                                codec.queueInputBuffer(i, 0, n, ex.sampleTime, 0)
                                ex.advance()
                            }
                        }
                    }
                    val o = codec.dequeueOutputBuffer(info, 10_000)
                    if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val f = codec.outputFormat
                        rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        float = f.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                            f.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                    } else if (o >= 0) {
                        val buf = codec.getOutputBuffer(o)!!.order(ByteOrder.nativeOrder())
                        buf.position(info.offset)
                        buf.limit(info.offset + info.size)
                        frames += downmix(buf, channels, float, mono)
                        codec.releaseOutputBuffer(o, false)
                        val full = frames >= MAX_SECONDS.toLong() * rate
                        if (full || info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                    }
                }
            } finally {
                codec.stop()
                codec.release()
            }
            val pcm = mono.toByteArray()
            val keep = minOf(pcm.size, MAX_SECONDS * rate * 2)
            if (keep < rate / 10 * 2) error("plik jest pusty lub za krótki")
            writeWav(out, pcm, keep, rate)
        } finally {
            ex.release()
        }
    }

    /** One buffer of interleaved PCM to mono 16-bit little-endian; returns the frames written. */
    private fun downmix(buf: ByteBuffer, channels: Int, float: Boolean, out: ByteArrayOutputStream): Int {
        val bytes = if (float) 4 else 2
        val frames = buf.remaining() / (bytes * channels)
        val tmp = ByteArray(frames * 2)
        for (f in 0 until frames) {
            var sum = 0f
            for (c in 0 until channels) sum += if (float) buf.getFloat() else buf.getShort() / 32768f
            val v = (sum / channels * 32767f).toInt().coerceIn(-32768, 32767)
            tmp[f * 2] = (v and 0xff).toByte()
            tmp[f * 2 + 1] = (v shr 8 and 0xff).toByte()
        }
        out.write(tmp)
        return frames
    }

    private fun writeWav(file: File, pcm: ByteArray, size: Int, rate: Int) {
        val h = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        h.put("RIFF".toByteArray()).putInt(36 + size).put("WAVE".toByteArray())
        h.put("fmt ".toByteArray()).putInt(16).putShort(1).putShort(1).putInt(rate).putInt(rate * 2)
            .putShort(2).putShort(16)
        h.put("data".toByteArray()).putInt(size)
        file.parentFile?.mkdirs()
        val tmp = File(file.path + ".tmp")
        tmp.outputStream().use { it.write(h.array()); it.write(pcm, 0, size) }
        if (!tmp.renameTo(file)) error("nie można zapisać ${file.name}")
    }
}
