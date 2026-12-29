package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.EngineSpriteScene
import com.klipo.klipo_mobile.engine.EngineOverlay
import com.klipo.klipo_mobile.engine.EngineOverlayContent
import org.junit.Assert.assertEquals
import org.junit.Test

class OverlayAnchorsTest {
    private data class Case(
        val cx: Float, val cy: Float, val half: Float,
        val frameX: Float, val frameY: Float, val anchorX: Float, val anchorY: Float, val outside: Boolean,
    )

    @Test
    fun overlayAnchors_mapsPreviewCenterToMedia3Anchors() {
        listOf(
            Case(0.5f, 0.5f, 0.5f, 0f, 0f, 0f, 0f, false), // centered
            Case(0f, 0f, 0.5f, -1f, 1f, 0f, 0f, false), // top-left corner (y flips)
            Case(1f, 1f, 0.5f, 1f, -1f, 0f, 0f, false), // bottom-right corner
            Case(1.1f, 0.5f, 0.5f, 1f, 0f, -0.4f, 0f, false), // 0.2 frame units past the edge, half width 0.5
            Case(1.25f, 0.5f, 0.5f, 1f, 0f, -1f, 0f, false), // bitmap's far edge exactly on the frame edge
            Case(2f, 0.5f, 0.5f, 1f, 0f, -4f, 0f, true), // entirely outside
            Case(0.5f, 3f, 0.5f, 0f, -1f, 0f, 8f, true), // far below
        ).forEach { c ->
            val a = overlayAnchors(c.cx, c.cy, c.half, c.half)
            val label = "center (${c.cx}, ${c.cy})"
            assertEquals(label, c.frameX, a.frameX, 1e-5f)
            assertEquals(label, c.frameY, a.frameY, 1e-5f)
            assertEquals(label, c.anchorX, a.anchorX, 1e-5f)
            assertEquals(label, c.anchorY, a.anchorY, 1e-5f)
            assertEquals(label, c.outside, a.outside)
        }
    }

    @Test
    fun overlayAnchors_outsideUsesRotatedBoundingBox() {
        // A wide bitmap (half 0.5 x 0.1) whose center is 0.4 frame units past the right edge (cx = 1.2).
        assertEquals(false, overlayAnchors(1.2f, 0.5f, 0.5f, 0.1f, 0f).outside) // reaches 0.5 back in
        assertEquals(true, overlayAnchors(1.2f, 0.5f, 0.5f, 0.1f, 90f).outside) // turned, only 0.1 wide
        // The same overshoot below the frame: flat it is out, turned upright it reaches 0.5 back in.
        assertEquals(true, overlayAnchors(0.5f, 1.2f, 0.5f, 0.1f, 0f).outside)
        assertEquals(false, overlayAnchors(0.5f, 1.2f, 0.5f, 0.1f, 90f).outside)
        // Diagonal: extent is cos45 * (0.5 + 0.1) = 0.424.
        assertEquals(false, overlayAnchors(1.2f, 0.5f, 0.5f, 0.1f, 45f).outside)
        assertEquals(true, overlayAnchors(1.25f, 0.5f, 0.5f, 0.1f, 45f).outside)
        // A 2:1 frame shrinks the height's share of the horizontal extent: 0.424 instead of 0.495 (excess 0.48).
        assertEquals(false, overlayAnchors(1.24f, 0.5f, 0.5f, 0.2f, 45f).outside)
        assertEquals(true, overlayAnchors(1.24f, 0.5f, 0.5f, 0.2f, 45f, frameAspect = 2f).outside)
    }

    @Test
    fun overlayAnchors_offEdgeDisplacementFollowsRotatedAxes() {
        // x, y, halfW, halfH, rotation, aspect -> anchorX, anchorY (bitmap axes, so a turn swaps the displacement)
        data class Rotated(val cx: Float, val cy: Float, val hw: Float, val hh: Float, val deg: Float, val aspect: Float, val ax: Float, val ay: Float)
        listOf(
            Rotated(1.04f, 0.5f, 0.5f, 0.1f, 90f, 1f, 0f, -0.8f), // upright wide banner: the edge crossing runs along its height
            Rotated(1.04f, 0.5f, 0.5f, 0.1f, 0f, 1f, -0.16f, 0f), // unrotated stays as before
            Rotated(1.1f, 0.5f, 0.5f, 0.3f, 45f, 1f, -0.2828f, -0.4714f), // diagonal splits across both axes
            Rotated(1.04f, 0.5f, 0.5f, 0.1f, 90f, 2f, 0f, -1.6f), // pixel space: a 2:1 frame doubles the horizontal displacement
        ).forEach { c ->
            val a = overlayAnchors(c.cx, c.cy, c.hw, c.hh, c.deg, c.aspect)
            assertEquals(c.toString(), c.ax, a.anchorX, 1e-3f)
            assertEquals(c.toString(), c.ay, a.anchorY, 1e-3f)
        }
    }

    @Test
    fun drawRuns_keepsProjectOrderBetweenStillAndAnimatedOverlays() {
        fun overlay(id: String, animated: Boolean) = EngineOverlay(
            content = if (animated) {
                EngineOverlayContent.AnimatedScene(EngineSpriteScene(1, 1, listOf(id), emptyList()))
            } else {
                EngineOverlayContent.StaticTextPng(id)
            },
            startUs = 0, durationUs = 1, centerX = 0.5f, centerY = 0.5f, widthFraction = 1f, rotationDegrees = 0f,
        )
        fun EngineOverlay.id() = when (val c = content) {
            is EngineOverlayContent.StaticTextPng -> c.path
            is EngineOverlayContent.AnimatedScene -> c.scene.pieces.first()
            is EngineOverlayContent.PictureUri -> c.uri
        }
        val input = listOf(
            overlay("pic", false), overlay("title", false), overlay("anim1", true), overlay("anim2", true), overlay("caption", false),
        )
        val runs = ExportOverlays.drawRuns(input).map { run -> run.map { it.id() } }
        assertEquals(listOf(listOf("pic", "title"), listOf("anim1", "anim2"), listOf("caption")), runs)
        assertEquals(emptyList<List<EngineOverlay>>(), ExportOverlays.drawRuns(emptyList()))
    }
}
