package com.klipo.klipo_mobile.speech

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import java.io.Closeable
import java.nio.ByteOrder
import java.util.ArrayDeque
import java.util.concurrent.ExecutionException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.Future

/**
 * The sound of a media file as the recognizer reads it: mono, 16 kHz, floats in [-1, 1], in chunks of about one
 * second (the recognizer is much slower fed a decoded buffer at a time).
 *
 * Every call into a system decoder costs about a millisecond (it runs in another process), a few thousand calls per
 * song: decoding alone took ~25 s for a 3.5-minute song, against ~3.5 s of recognition. So the file is decoded in
 * [SEGMENT_US] pieces, [PARALLEL] at once, each by its own decoder, and handed out in order: memory stays bounded.
 *
 * Blocking: run it on a background thread. [close] frees every decoder, also when stopped halfway.
 */
internal class SpeechAudioDecoder(private val context: Context, private val uri: String) :
    Iterator<FloatArray>, Closeable {
    private val running = ArrayDeque<Future<Segment>>()
    private val pool = Executors.newFixedThreadPool(PARALLEL)
    private val ready = ArrayDeque<FloatArray>()
    private var resampler: MonoResampler? = null
    private val gathered = FloatArray(CHUNK)
    private var gatheredCount = 0
    private var nextStartUs = 0L
    private var ended = false

    // Time of the first sound sample: the song's 0, whatever the file stores there.
    private val originUs: Long

    init {
        originUs = try {
            val extractor = openExtractor()
            try {
                extractor.selectTrack(audioTrack(extractor))
                extractor.sampleTime.coerceAtLeast(0)
            } finally {
                extractor.release()
            }
        } catch (t: Throwable) {
            // Never used: its threads must not outlive the failed construction.
            pool.shutdownNow()
            throw t
        }
        // Pieces follow one another until one comes back empty: the stated duration, when there is one, may be
        // wrong.
        repeat(PARALLEL) { startNext() }
    }

    override fun hasNext(): Boolean {
        while (ready.isEmpty() && running.isNotEmpty()) {
            val segment = await(running.removeFirst())
            if (segment.mono.isEmpty()) {
                ended = true
                running.forEach { it.cancel(true) }
                running.clear()
            } else {
                startNext()
                gather(segment)
            }
        }
        if (ready.isEmpty() && running.isEmpty() && gatheredCount > 0) {
            ready.add(gathered.copyOf(gatheredCount))
            gatheredCount = 0
        }
        return ready.isNotEmpty()
    }

    override fun next(): FloatArray {
        if (!hasNext()) throw NoSuchElementException()
        return ready.removeFirst()
    }

    override fun close() {
        running.forEach { it.cancel(true) }
        running.clear()
        pool.shutdownNow()
    }

    private fun startNext() {
        if (ended) return
        val range = nextStartUs until nextStartUs + SEGMENT_US
        nextStartUs += SEGMENT_US
        running.add(pool.submit<Segment> { decode(range) })
    }

    private fun await(future: Future<Segment>): Segment = try {
        future.get()
    } catch (e: ExecutionException) {
        throw e.cause ?: e
    }

    // Resamples a piece and cuts it into chunks of [CHUNK] samples.
    private fun gather(segment: Segment) {
        val resampler = resampler ?: MonoResampler(segment.rate).also { resampler = it }
        val samples = resampler.push(segment.mono)
        var from = 0
        while (from < samples.size) {
            val n = minOf(samples.size - from, CHUNK - gatheredCount)
            samples.copyInto(gathered, gatheredCount, from, from + n)
            gatheredCount += n
            from += n
            if (gatheredCount == CHUNK) {
                ready.add(gathered.copyOf())
                gatheredCount = 0
            }
        }
    }

    private class Segment(val mono: FloatArray, val rate: Int)

    // Decodes the sound from [range.first] to before [range.last] + 1 (song time) into mono floats at the source rate:
    // empty past the end. Starts a little earlier and drops that part: a decoder needs the previous frame to rebuild
    // the first one cleanly.
    private fun decode(range: LongRange): Segment {
        val extractor = openExtractor()
        var codec: MediaCodec? = null
        try {
            val format = extractor.getTrackFormat(audioTrack(extractor).also { extractor.selectTrack(it) })
            if (range.first > 0) {
                extractor.seekTo(originUs + range.first - PREROLL_US, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            }
            codec = try {
                MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!).apply {
                    format.setInteger(MediaFormat.KEY_PCM_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
                    configure(format, null, null, 0)
                    start()
                }
            } catch (e: Exception) {
                throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot decode the sound of $uri", e)
            }
            val out = FloatList()
            val info = MediaCodec.BufferInfo()
            var output = codec.outputFormat
            var inputDone = false
            while (!Thread.currentThread().isInterrupted) {
                // Feed every free input buffer without waiting; only the output is waited for.
                while (!inputDone) {
                    val index = codec.dequeueInputBuffer(0)
                    if (index < 0) break
                    val size = extractor.readSampleData(codec.getInputBuffer(index)!!, 0)
                    if (size < 0 || extractor.sampleTime - originUs > range.last) {
                        codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        codec.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
                        extractor.advance()
                    }
                }
                val index = codec.dequeueOutputBuffer(info, TIMEOUT_US)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) output = codec.outputFormat
                if (index < 0) continue
                if (info.size > 0) {
                    val buffer = codec.getOutputBuffer(index)!!
                    buffer.position(info.offset).limit(info.offset + info.size)
                    out.addMono(pcmOf(buffer, output), output, info.presentationTimeUs - originUs, range)
                }
                codec.releaseOutputBuffer(index, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
            }
            return Segment(out.toArray(), output.getInteger(MediaFormat.KEY_SAMPLE_RATE))
        } finally {
            codec?.let { runCatching { it.stop() }; it.release() }
            extractor.release()
        }
    }

    private fun openExtractor(): MediaExtractor {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(context, Uri.parse(uri), null)
        } catch (e: SecurityException) {
            extractor.release()
            throw EngineException(EngineErrorCode.PERMISSION_LOST, "No permission to read $uri", e)
        } catch (e: Exception) {
            extractor.release()
            throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot open $uri", e)
        }
        return extractor
    }

    private fun audioTrack(extractor: MediaExtractor): Int =
        (0 until extractor.trackCount).firstOrNull {
            extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
        } ?: throw EngineException(EngineErrorCode.NO_AUDIO, "No audio track in $uri")

    private companion object {
        const val TIMEOUT_US = 10_000L
        const val CHUNK = SPEECH_RATE // one second
        const val SEGMENT_US = 20_000_000L
        const val PREROLL_US = 100_000L
        const val PARALLEL = 4
    }
}

/** A growing float array: decoded mono samples of one segment. */
private class FloatList {
    private var data = FloatArray(1 shl 16)
    private var size = 0

    // 16-bit interleaved frames to mono floats, keeping those whose time ([timeUs] for the first) falls inside
    // [range]. Each lands at the place its time gives, so pieces meet without a gap or an overlap.
    fun addMono(samples: Pcm, format: MediaFormat, timeUs: Long, range: LongRange) {
        val channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        val rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        val frames = samples.size / channels
        val first = Math.round((timeUs - range.first) * rate / 1e6)
        val lastIndex = ((range.last - range.first) * rate / 1_000_000L)
        for (frame in 0 until frames) {
            val index = first + frame
            if (index < size) continue // before the range, or already there
            if (index > lastIndex) break
            while (size < index) add(0f) // a hole in the stream: silence
            var sum = 0f
            for (channel in 0 until channels) sum += samples[frame * channels + channel]
            add(sum / channels)
        }
    }

    private fun add(value: Float) {
        if (size == data.size) data = data.copyOf(size * 2)
        data[size++] = value
    }

    fun toArray(): FloatArray = data.copyOf(size)
}

/** Decoded samples in [-1, 1], whatever their encoding. Subclasses, not a lambda: no boxing per sample. */
internal sealed class Pcm(val size: Int) {
    abstract operator fun get(index: Int): Float

    class Shorts(private val buffer: java.nio.ShortBuffer) : Pcm(buffer.remaining()) {
        override fun get(index: Int) = buffer.get(index) / 32768f
    }

    class Floats(private val buffer: java.nio.FloatBuffer) : Pcm(buffer.remaining()) {
        override fun get(index: Int) = buffer.get(index)
    }
}

/**
 * The samples of a decoded [buffer]. 16-bit is asked for, but a decoder may still give floats (some FLAC or float
 * WAV decoders): read as shorts, they would be noise.
 */
internal fun pcmOf(buffer: java.nio.ByteBuffer, format: MediaFormat): Pcm {
    val ordered = buffer.order(ByteOrder.nativeOrder())
    val float = format.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
        format.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
    return if (float) Pcm.Floats(ordered.asFloatBuffer()) else Pcm.Shorts(ordered.asShortBuffer())
}
