package com.klipo.klipo_mobile.voiceover

import android.content.Context
import android.media.MediaMetadataRetriever
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import java.io.File
import java.util.UUID

/** A finished recording: its file:// URI and length. */
data class VoiceTake(val uri: String, val durationUs: Long)

/** Records the microphone as AAC in .m4a files of one private directory. One recording at a time. */
class VoiceRecorder(private val context: Context, private val directory: File) {
    private var recorder: MediaRecorder? = null
    private var file: File? = null

    /** Starts capturing; returns once the microphone is running. */
    @Synchronized
    fun start() {
        check(recorder == null) { "Already recording" }
        directory.mkdirs()
        val target = File(directory, "${UUID.randomUUID()}.m4a")
        val media = newRecorder()
        try {
            media.setAudioSource(MediaRecorder.AudioSource.MIC)
            media.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            media.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            media.setAudioChannels(1)
            media.setAudioSamplingRate(SAMPLE_RATE)
            media.setAudioEncodingBitRate(BIT_RATE)
            media.setOutputFile(target.absolutePath)
            media.prepare()
            media.start()
        } catch (error: Exception) {
            runCatching { media.release() }
            target.delete()
            throw error
        }
        recorder = media
        file = target
    }

    /** Stops and returns the saved file; fails (and deletes it) when nothing was captured. */
    @Synchronized
    fun stop(): VoiceTake {
        val media = checkNotNull(recorder) { "Not recording" }
        val target = checkNotNull(file)
        recorder = null
        file = null
        try {
            media.stop()
        } catch (error: RuntimeException) {
            // stop() throws when no audio was captured yet.
            target.delete()
            throw IllegalStateException("Nothing was recorded", error)
        } finally {
            media.release()
        }
        val durationUs = durationUs(target)
        if (durationUs <= 0) {
            target.delete()
            throw IllegalStateException("Empty recording")
        }
        return VoiceTake(Uri.fromFile(target).toString(), durationUs)
    }

    /** Stops and deletes the recording in progress, if any. */
    @Synchronized
    fun cancel() {
        val media = recorder ?: return
        val target = file
        recorder = null
        file = null
        runCatching { media.stop() }
        media.release()
        target?.delete()
    }

    @Suppress("DEPRECATION")
    private fun newRecorder(): MediaRecorder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(context) else MediaRecorder()

    private fun durationUs(target: File): Long {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(target.absolutePath)
            val ms = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            ms * 1000
        } finally {
            retriever.release()
        }
    }

    companion object {
        const val SAMPLE_RATE = 44_100
        const val BIT_RATE = 128_000
    }
}
