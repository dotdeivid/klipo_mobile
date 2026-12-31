// Vendored from github.com/dotdeivid/tinyasr-android v0.1.0 + 2b54373 (Apache-2.0): matches the bundled libtinyasr_jni.so.
package io.github.dotdeivid.tinyasr

import org.json.JSONArray

/** A recognized word, in seconds from the start of the audio. */
data class Word(val text: String, val start: Double, val end: Double)

/**
 * On-device speech recognition with tinyasr, for whole recordings.
 *
 * Load the models once (uncompressed `.tzf` pack and `silero_vad.onnx`), then [transcribe] audio as 16 kHz mono
 * floats in [-1, 1]. Not thread-safe: use one instance per thread, from a background thread. [close] frees it.
 */
class TinyAsr private constructor(private var models: Long) : AutoCloseable {
    /**
     * Recognizes [lang] (exactly one code of the pack, e.g. "es") in the audio [chunks] yields, in order.
     * [isCancelled] is checked between chunks; a cancelled run returns the words found so far.
     */
    fun transcribe(
        lang: String,
        chunks: Sequence<FloatArray>,
        beam: Int = 0,
        isCancelled: () -> Boolean = { false },
    ): List<Word> {
        check(models != 0L) { "closed" }
        val file = nativeFileNew(models, lang, beam)
        val words = ArrayList<Word>()
        try {
            for (chunk in chunks) {
                if (isCancelled()) return words
                nativeFilePush(file, chunk, chunk.size)
                drain(file, words)
            }
            nativeFileFinish(file)
            drain(file, words)
        } finally {
            nativeFileFree(file)
        }
        return words
    }

    override fun close() {
        if (models != 0L) {
            nativeFree(models)
            models = 0L
        }
    }

    private fun drain(file: Long, into: MutableList<Word>) {
        while (true) {
            val json = nativeFileNext(file) ?: return
            val array = JSONArray(json)
            for (i in 0 until array.length()) {
                val w = array.getJSONObject(i)
                into += Word(w.getString("text"), w.getDouble("start"), w.getDouble("end"))
            }
        }
    }

    companion object {
        init {
            System.loadLibrary("tinyasr_jni")
        }

        /**
         * Loads the models. [vad] off makes every frame count as speech: use it for singing over music, which the
         * speech detector leaves out. [threads]: how many cores share the work; call [pinToBigCores] first on the
         * thread that will transcribe and pass its result.
         */
        fun load(asrPath: String, vadPath: String, threads: Int = 1, vad: Boolean = true): TinyAsr {
            val models = nativeLoad(asrPath, vadPath)
            try {
                nativeConfigure(models, threads, vad)
            } catch (e: Throwable) {
                nativeFree(models) // not handed out yet: nobody else would free it
                throw e
            }
            return TinyAsr(models)
        }

        /** Pins the calling thread to the fastest cores; returns how many (0 when unknown). */
        fun pinToBigCores(): Int = nativePinToBigCores()

        @JvmStatic private external fun nativeLoad(asr: String, vad: String): Long
        @JvmStatic private external fun nativeConfigure(models: Long, threads: Int, vad: Boolean)
        @JvmStatic private external fun nativeFree(models: Long)
        @JvmStatic private external fun nativeFileNew(models: Long, lang: String, beam: Int): Long
        @JvmStatic private external fun nativeFilePush(file: Long, pcm: FloatArray, n: Int)
        @JvmStatic private external fun nativeFileFinish(file: Long)
        @JvmStatic private external fun nativeFileNext(file: Long): String?
        @JvmStatic private external fun nativeFileFree(file: Long)
        @JvmStatic private external fun nativePinToBigCores(): Int
    }
}
