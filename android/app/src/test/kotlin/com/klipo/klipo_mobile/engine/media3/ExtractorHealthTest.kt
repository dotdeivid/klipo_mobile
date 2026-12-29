package com.klipo.klipo_mobile.engine.media3

import androidx.media3.common.PlaybackException
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ExtractorHealthTest {
    @Test
    fun onFailure_blocksForGoodOnDefinitiveErrorsAndForAWhileOtherwise() {
        val definitive = ExtractorHealth().apply { onFailure(definitive = true, nowMs = 0) }
        assertTrue(definitive.blocked(Long.MAX_VALUE - 1))

        val transient = ExtractorHealth()
        repeat(ExtractorHealth.MAX_FAILURES - 1) { transient.onFailure(definitive = false, nowMs = 1_000) }
        assertFalse("a few failures still retry", transient.blocked(1_000))
        transient.onFailure(definitive = false, nowMs = 1_000)
        assertTrue(transient.blocked(1_000 + ExtractorHealth.RETRY_WINDOW_MS - 1))
        assertFalse("the window ends", transient.blocked(1_000 + ExtractorHealth.RETRY_WINDOW_MS))

        val recovered = ExtractorHealth()
        repeat(ExtractorHealth.MAX_FAILURES - 1) { recovered.onFailure(definitive = false, nowMs = 0) }
        recovered.onSuccess()
        recovered.onFailure(definitive = false, nowMs = 0)
        assertFalse("a success restarts the count", recovered.blocked(0))
    }

    @Test
    fun isDefinitiveExtractorFailure_onlyForFilesThatCannotBeDecoded() {
        assertTrue(isDefinitiveExtractorFailure(PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED))
        assertTrue(isDefinitiveExtractorFailure(PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED))
        assertFalse(isDefinitiveExtractorFailure(PlaybackException.ERROR_CODE_DECODER_INIT_FAILED))
        assertFalse(isDefinitiveExtractorFailure(PlaybackException.ERROR_CODE_IO_UNSPECIFIED))
        assertFalse(isDefinitiveExtractorFailure(null))
    }
}
