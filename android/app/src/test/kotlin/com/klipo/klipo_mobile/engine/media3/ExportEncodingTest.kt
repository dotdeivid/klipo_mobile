package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.ExportQuality
import org.junit.Assert.assertEquals
import org.junit.Test

class ExportEncodingTest {
    @Test
    fun bitrate_appliesPixelsFramesAndQuality() {
        // sourceBitrate, sourceFps, pixelRatio, quality, limit -> expected
        data class Case(val name: String, val bitrate: Int, val fps: Float, val ratio: Double, val quality: ExportQuality, val limit: Int, val expected: Int)
        listOf(
            // Today's rule: source bitrate x pixel ratio, floored.
            Case("recommended at 30 equals the current rule", 12_000_000, 30f, 0.5, ExportQuality.RECOMMENDED, 30, 6_000_000),
            Case("29.97 fps source is not reduced", 12_000_000, 29.97f, 1.0, ExportQuality.RECOMMENDED, 30, 12_000_000),
            Case("unknown frame rate is not reduced", 12_000_000, 0f, 1.0, ExportQuality.RECOMMENDED, 30, 12_000_000),
            Case("recommended keeps the floor", 1_500_000, 30f, 0.1, ExportQuality.RECOMMENDED, 30, ExportEncoding.MIN_BITRATE),
            Case("recommended is never capped", 120_000_000, 30f, 1.0, ExportQuality.RECOMMENDED, 30, 120_000_000),
            Case("low is half", 12_000_000, 30f, 1.0, ExportQuality.LOW, 30, 6_000_000),
            Case("high is one and a half", 12_000_000, 30f, 1.0, ExportQuality.HIGH, 30, 18_000_000),
            Case("low keeps the floor", 1_500_000, 30f, 1.0, ExportQuality.LOW, 30, ExportEncoding.MIN_BITRATE),
            Case("high is capped", 70_000_000, 30f, 1.0, ExportQuality.HIGH, 30, ExportEncoding.MAX_BITRATE),
            Case("high above the cap keeps the recommended", 90_000_000, 30f, 1.0, ExportQuality.HIGH, 30, 90_000_000),
            Case("60 fps source at 30 keeps half the bitrate", 24_000_000, 60f, 1.0, ExportQuality.RECOMMENDED, 30, 12_000_000),
            Case("60 fps source at 60 keeps it all", 24_000_000, 60f, 1.0, ExportQuality.RECOMMENDED, 60, 24_000_000),
            Case("30 fps source at 60 stays proportional", 12_000_000, 30f, 1.0, ExportQuality.RECOMMENDED, 60, 12_000_000),
            Case("60 fps at 30, high", 24_000_000, 60f, 1.0, ExportQuality.HIGH, 30, 18_000_000),
        ).forEach {
            assertEquals(it.name, it.expected, ExportEncoding.bitrate(it.bitrate, it.fps, it.ratio, it.quality, it.limit))
        }
    }

    @Test
    fun estimate_usesTheSourceTheExportUses() {
        val video12 = ExportEncoding.Source(12_000_000, 30f, isImage = false)
        val video24at60 = ExportEncoding.Source(24_000_000, 60f, isImage = false)
        val picture = ExportEncoding.Source(40_000_000, 0f, isImage = true)
        class Case(val name: String, val sources: List<ExportEncoding.Source>, val ratio: Double, val limit: Int, val expected: List<Int>)
        listOf(
            // The 24 Mbps video at 60 fps sets the bitrate; at 30 fps it keeps half: 12 Mbps recommended.
            Case("highest video, reduced to 30", listOf(video12, video24at60), 1.0, 30, listOf(6_000_000, 12_000_000, 18_000_000)),
            Case("highest video at 60", listOf(video12, video24at60), 1.0, 60, listOf(12_000_000, 24_000_000, 36_000_000)),
            // Pictures never set it while there is a video; the pixel ratio scales it.
            Case("videos win over pictures", listOf(video12, picture), 0.5, 30, listOf(3_000_000, 6_000_000, 9_000_000)),
            Case("only pictures", listOf(picture), 1.0, 30, listOf(20_000_000, 40_000_000, 60_000_000)),
            Case("no clips", emptyList(), 1.0, 30, listOf(0, 0, 0)),
        ).forEach {
            assertEquals(it.name, it.expected, ExportEncoding.estimate(it.sources, it.ratio, it.limit))
        }
    }

    @Test
    fun frameDrop_looksAtTheRateAfterSpeed() {
        // (sourceFps, maxSpeed, limit) -> needs dropping
        listOf(
            Triple(Triple(30f, 1f, 30), false, "30 fps at 30"),
            Triple(Triple(29.97f, 1f, 30), false, "29.97 at 30"),
            Triple(Triple(60f, 1f, 30), true, "60 fps at 30"),
            Triple(Triple(59.94f, 1f, 60), false, "59.94 at 60"),
            Triple(Triple(60f, 1f, 60), false, "60 fps at 60"),
            Triple(Triple(30f, 2f, 30), true, "sped up 2x passes 30"),
            Triple(Triple(30f, 0.5f, 30), false, "slow motion does not add frames"),
            Triple(Triple(30f, 4f, 60), true, "sped up 4x passes 60"),
            Triple(Triple(0f, 4f, 30), false, "unknown rate"),
        ).forEach { (input, expected, name) ->
            val (fps, speed, limit) = input
            val rate = ExportEncoding.timelineFrameRate(fps, speed)
            assertEquals(name, expected, ExportEncoding.needsFrameDrop(listOf(rate), limit))
        }
    }
}
