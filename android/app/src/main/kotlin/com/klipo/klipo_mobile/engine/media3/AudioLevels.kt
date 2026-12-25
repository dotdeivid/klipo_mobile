package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.util.Log
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.thumbnails.ThumbnailCache
import kotlinx.coroutines.ensureActive
import java.io.File
import java.nio.ByteOrder
import kotlin.coroutines.coroutineContext
import kotlin.math.abs

/**
 * Loudness over time of a sound, for drawing its waveform: decodes the first
 * audio track once and keeps the loudest sample of every step, scaled so the
 * loudest one is 255. Results are cached on disk.
 */
internal class AudioLevels(private val context: Context, cacheDir: File) {
    private val cache = ThumbnailCache(cacheDir)

    suspend fun read(uri: String, stepUs: Long): ByteArray {
        val key = "levels|$uri|$stepUs"
        cache.get(key)?.let { return it }
        val levels = decode(uri, stepUs)
        cache.put(key, levels)
        return levels
    }

    private suspend fun decode(uri: String, stepUs: Long): ByteArray {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            try {
                extractor.setDataSource(context, Uri.parse(uri), null)
            } catch (e: SecurityException) {
                throw EngineException(EngineErrorCode.PERMISSION_LOST, "No permission to read $uri", e)
            } catch (e: Exception) {
                throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot open $uri", e)
            }
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: throw EngineException(EngineErrorCode.NO_AUDIO, "No audio track in $uri")
            val format = extractor.getTrackFormat(track)
            extractor.selectTrack(track)
            val durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) else 0L
            val peaks = Peaks(stepUs, durationUs)
            val decoder = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec = decoder
            // Peaks read 16-bit samples; ask the codec for that, not its own choice.
            format.setInteger(MediaFormat.KEY_PCM_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            decoder.configure(format, null, null, 0)
            decoder.start()

            var output = decoder.outputFormat
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            while (true) {
                coroutineContext.ensureActive()
                if (!inputDone) {
                    val index = decoder.dequeueInputBuffer(TIMEOUT_US)
                    if (index >= 0) {
                        val size = extractor.readSampleData(decoder.getInputBuffer(index)!!, 0)
                        if (size < 0) {
                            decoder.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val index = decoder.dequeueOutputBuffer(info, TIMEOUT_US)
                when {
                    index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> output = decoder.outputFormat
                    index >= 0 -> {
                        if (info.size > 0) {
                            val buffer = decoder.getOutputBuffer(index)!!
                            buffer.position(info.offset).limit(info.offset + info.size)
                            peaks.add(buffer.order(ByteOrder.nativeOrder()), output, info.presentationTimeUs)
                        }
                        decoder.releaseOutputBuffer(index, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                    }
                }
            }
            return peaks.toBytes()
        } catch (e: EngineException) {
            throw e
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            Log.w(TAG, "Cannot decode the sound of $uri", e)
            throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot decode the sound of $uri", e)
        } finally {
            runCatching { codec?.stop() }.onFailure { Log.w(TAG, "Cannot stop the decoder", it) }
            codec?.release()
            extractor.release()
        }
    }

    /** Loudest sample of each step. */
    private class Peaks(private val stepUs: Long, durationUs: Long) {
        private var values = FloatArray(maxOf(1, (durationUs / stepUs + 1).toInt()))
        private var count = 0

        fun add(buffer: java.nio.ByteBuffer, format: MediaFormat, startUs: Long) {
            val channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            val sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            val float = format.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                format.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
            val frames = buffer.remaining() / (channels * if (float) 4 else 2)
            val samples = if (float) null else buffer.asShortBuffer()
            val floats = if (float) buffer.asFloatBuffer() else null
            // Every other frame is plenty to find the peaks, at half the work.
            var frame = 0
            while (frame < frames) {
                val step = ((startUs + frame * 1_000_000L / sampleRate) / stepUs).toInt()
                var peak = 0f
                val base = frame * channels
                for (channel in 0 until channels) {
                    val value = if (floats != null) abs(floats[base + channel]) else abs(samples!![base + channel] / 32768f)
                    if (value > peak) peak = value
                }
                put(step, peak)
                frame += 2
            }
        }

        private fun put(step: Int, peak: Float) {
            if (step < 0) return
            if (step >= values.size) values = values.copyOf(maxOf(step + 1, values.size * 2))
            if (peak > values[step]) values[step] = peak
            if (step >= count) count = step + 1
        }

        fun toBytes(): ByteArray {
            val loudest = (0 until count).maxOfOrNull { values[it] }?.takeIf { it > 0f } ?: 1f
            return ByteArray(count) { (values[it] / loudest * 255f).toInt().coerceIn(0, 255).toByte() }
        }
    }

    private companion object {
        const val TAG = "AudioLevels"
        const val TIMEOUT_US = 10_000L
    }
}
