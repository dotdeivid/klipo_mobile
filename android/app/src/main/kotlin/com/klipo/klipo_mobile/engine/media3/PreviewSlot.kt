package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import androidx.annotation.OptIn
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.CompositionPlayer
import com.klipo.klipo_mobile.engine.PlaybackState
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.abs

/**
 * One [CompositionPlayer] on its own thread. It is built only once
 * [previous] has released its decoders, so quick edits in a row never
 * hold several sets of hardware decoders at once; a slot released before
 * that never builds its player.
 */
@OptIn(UnstableApi::class)
internal class PreviewSlot(
    private val context: Context,
    previous: PreviewSlot?,
    private val timeline: ClipTimeline,
    private val host: Host,
) : Player.Listener {
    private val thread = HandlerThread("KlipoPreview").apply { start() }
    private val handler = Handler(thread.looper)
    private var attachedSurface: Surface? = null
    private var released = false
    @Volatile
    private var releaseRequested = false
    private val releasedLatch = CountDownLatch(1)
    // Set when this slot gave up before building: whoever waits on it waits on its predecessor instead.
    @Volatile
    private var forwardTo: PreviewSlot? = null
    // Set on the playback thread, read on the frame thread.
    @Volatile
    private var onFirstFrame: (() -> Unit)? = null
    lateinit var player: CompositionPlayer
        private set

    /** Last known position, readable from the main thread. */
    @Volatile
    var positionMs = 0L
        private set

    private val positionTicker = object : Runnable {
        override fun run() {
            emitState()
            if (player.isPlaying) handler.postDelayed(this, POSITION_TICK_MS)
        }
    }

    init {
        handler.post {
            // A slot superseded while it waits gives up at once: a burst of quick edits must not leave a chain of
            // threads each blocked for the full timeout behind the one before.
            previous?.awaitReleased(giveUp = { releaseRequested })
            if (releaseRequested) {
                released = true
                // This slot never held decoders, so its latch must not release a successor early: that successor
                // waits on the predecessor that may still hold them.
                if (previous == null) releasedLatch.countDown() else forwardTo = previous
                thread.quitSafely()
                return@post
            }
            player = CompositionPlayer.Builder(context).setLooper(thread.looper).build()
            player.addListener(this)
            player.setVideoFrameMetadataListener { _, _, _, _ ->
                val callback = onFirstFrame ?: return@setVideoFrameMetadataListener
                onFirstFrame = null
                host.main.post { if (host.isLive(this)) callback() }
            }
        }
    }

    /** Runs [block] on this player's thread, in call order. */
    fun exec(block: PreviewSlot.() -> Unit) {
        handler.post { if (!released) block() }
    }

    fun attach(output: Surface, size: Size) {
        if (output !== attachedSurface) {
            attachedSurface = output
            player.setVideoSurface(output, size)
        }
    }

    /** Runs [callback] on the main thread when the next frame is drawn. */
    fun awaitFirstFrame(callback: () -> Unit) {
        onFirstFrame = callback
    }

    /** Releases the surface before returning, so another player can take it. */
    fun detachNow() {
        val done = CountDownLatch(1)
        val posted = handler.post {
            // CompositionPlayer only clears the exact surface it holds.
            if (!released) attachedSurface?.let { player.clearVideoSurface(it) }
            attachedSurface = null
            done.countDown()
        }
        // A slot that never built its player has no thread left.
        if (posted) done.await(DETACH_TIMEOUT_MS, TimeUnit.MILLISECONDS)
    }

    fun release() {
        releaseRequested = true
        handler.post {
            if (released) return@post
            released = true
            handler.removeCallbacks(positionTicker)
            player.removeListener(this)
            player.release()
            // The decoders are free now: the next player may start.
            releasedLatch.countDown()
            // The released player's internal threads still post a few
            // last events to this looper; quitting at once makes Android
            // log each of them as sent to a dead thread.
            handler.postDelayed({ thread.quitSafely() }, QUIT_DELAY_MS)
        }
    }

    /**
     * Waits, up to a limit, until this player has let go of its decoders; returns early when [giveUp] turns true
     * (polled every [WAIT_POLL_MS]).
     */
    fun awaitReleased(
        giveUp: () -> Boolean = { false },
        deadline: Long = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(RELEASE_TIMEOUT_MS),
    ) {
        while (!giveUp() && System.nanoTime() < deadline) {
            if (releasedLatch.await(WAIT_POLL_MS, TimeUnit.MILLISECONDS)) return
            // A slot that gave up never builds: keep waiting on the one before it, within the same deadline.
            forwardTo?.let { return it.awaitReleased(giveUp, deadline) }
        }
    }

    fun emitState() {
        // While a paused frame is redrawn the player sits 1-2 ms off the anchor: report the anchor.
        val anchor = redrawAnchorMs
        val current = player.currentPosition
        positionMs = if (anchor != null && !player.isPlaying && abs(current - anchor) <= 2) anchor else current
        val (clipIndex, offsetUs) = timeline.locate(positionMs * 1000)
        val state = PlaybackState(
            isPlaying = player.isPlaying,
            clipIndex = clipIndex,
            positionInClipUs = offsetUs,
            ended = player.playbackState == Player.STATE_ENDED,
        )
        onMain { host.onPlaybackState(state) }
    }

    /** Delivers [block] on the main thread while this is the live player. */
    private fun onMain(block: () -> Unit) {
        host.main.post { if (host.isLive(this)) block() }
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) {
        handler.removeCallbacks(positionTicker)
        if (isPlaying) {
            redrawAnchorMs = null
            handler.post(positionTicker)
        } else {
            emitState()
        }
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        if (playbackState == Player.STATE_READY && redrawInFlight) finishRedraw()
        emitState()
    }

    /** Paused position the redraw seeks revolve around; null when no redraw is active. */
    private var redrawAnchorMs: Long? = null
    private var redrawAfter = false
    private var redrawInFlight = false
    private var redrawWanted = false
    private val redrawTimeout = Runnable { finishRedraw() }

    /**
     * Shows the paused frame again so live effect values are drawn, by seeking next to it. A slider asks
     * for this every few milliseconds while each seek takes a while to decode: requests made while one
     * is in flight merge into a single one after it, so the frame follows the slider instead of
     * replaying a queue of stale seeks after the drag.
     */
    fun redraw() {
        if (redrawInFlight) {
            redrawWanted = true
            return
        }
        redrawInFlight = true
        val current = player.currentPosition
        // Seeking around a fixed anchor, 1 ms either side (a same-ms seek is ignored), keeps repeated redraws from drifting.
        val anchor = redrawAnchorMs?.takeIf { abs(current - it) <= 2 } ?: current.also {
            redrawAnchorMs = it
            redrawAfter = false
        }
        redrawAfter = !redrawAfter
        player.seekTo(redrawTargetMs(anchor, redrawAfter, timeline.starts))
        // A seek that never reports ready must not block later redraws.
        handler.postDelayed(redrawTimeout, REDRAW_TIMEOUT_MS)
    }

    /** Forgets the redraw anchor: the position was moved on purpose. */
    fun clearRedrawAnchor() {
        redrawAnchorMs = null
    }

    private fun finishRedraw() {
        handler.removeCallbacks(redrawTimeout)
        redrawInFlight = false
        if (redrawWanted) {
            redrawWanted = false
            if (!player.playWhenReady) redraw()
        }
    }

    override fun onPositionDiscontinuity(
        oldPosition: Player.PositionInfo,
        newPosition: Player.PositionInfo,
        reason: Int,
    ) {
        emitState()
    }

    override fun onPlayerError(error: PlaybackException) {
        val positionMs = player.currentPosition
        onMain { host.onPlayerError(error, positionMs) }
    }

    /** What the slot needs from its owner. */
    interface Host {
        val main: Handler

        /** Whether [slot] is the owner's current player and the owner is not released. */
        fun isLive(slot: PreviewSlot): Boolean

        fun onPlaybackState(state: PlaybackState)

        fun onPlayerError(error: PlaybackException, positionMs: Long)
    }

    private companion object {
        const val POSITION_TICK_MS = 33L
        const val DETACH_TIMEOUT_MS = 500L

        /** Longest wait for a redraw seek to report ready before allowing the next one. */
        const val REDRAW_TIMEOUT_MS = 400L

        /** How long a released player's thread stays up for its last events. */
        const val QUIT_DELAY_MS = 2000L

        /** Longest wait for the previous player's release before building the next. */
        const val RELEASE_TIMEOUT_MS = 1000L

        /** How often a waiting slot checks whether it was superseded. */
        const val WAIT_POLL_MS = 25L
    }
}
