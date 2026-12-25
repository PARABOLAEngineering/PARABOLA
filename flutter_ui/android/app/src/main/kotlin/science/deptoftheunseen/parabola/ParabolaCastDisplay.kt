package science.deptoftheunseen.parabola

import android.app.Activity
import android.content.Context
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.view.Display
import android.view.Surface
import java.net.InetAddress

/**
 * An invisible desktop-sized screen. Whatever is shown on [display] goes straight from
 * the GPU to the video encoder and out to the TV; no picture is copied by the CPU.
 */
class ParabolaCastDisplay(
    activity: Activity,
    host: InetAddress,
    port: Int,
    senderSsrc: Int,
    receiverSsrc: Int,
    aesKey: ByteArray,
    aesIvMask: ByteArray,
    width: Int,
    height: Int,
    fps: Int,
    maxBitrate: Int,
    private val onStopped: () -> Unit,
) : CastVideoStreamer.Listener {
    private val thread = HandlerThread("cast-video").apply { start() }
    private val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
    private var surface: Surface? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var streamer: CastVideoStreamer? = null
    private var parameterSets = ByteArray(0)

    @Volatile
    private var stopped = false

    val display: Display get() = virtualDisplay!!.display

    init {
        try {
            codec.setCallback(EncoderCallback(), Handler(thread.looper))
            codec.configure(format(width, height, fps, maxBitrate), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            val input = codec.createInputSurface()
            surface = input
            streamer = CastVideoStreamer(
                host, port, senderSsrc, receiverSsrc, aesKey, aesIvMask, maxBitrate, this,
            )
            codec.start()
            val manager = activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
            // Flags 0: private to this app, shows only what we put on it, needs no permission.
            virtualDisplay = manager.createVirtualDisplay(
                "PARABOLA TV", width, height, LOGICAL_DPI * height / 1080, input, 0,
            ) ?: throw IllegalStateException("No virtual display")
        } catch (e: Exception) {
            stop()
            throw e
        }
    }

    fun stop() {
        if (stopped) return
        stopped = true
        streamer?.stop()
        virtualDisplay?.release()
        try {
            codec.stop()
        } catch (_: Exception) {
        }
        codec.release()
        surface?.release()
        thread.quitSafely()
    }

    override fun onKeyFrameNeeded() = set(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0)

    override fun onBitrate(bitsPerSecond: Int) = set(MediaCodec.PARAMETER_KEY_VIDEO_BITRATE, bitsPerSecond)

    override fun onStopped() {
        if (!stopped) onStopped.invoke()
    }

    private fun set(key: String, value: Int) {
        try {
            if (!stopped) codec.setParameters(Bundle().apply { putInt(key, value) })
        } catch (_: IllegalStateException) {
        }
    }

    private inner class EncoderCallback : MediaCodec.Callback() {
        override fun onInputBufferAvailable(codec: MediaCodec, index: Int) {}
        override fun onOutputFormatChanged(codec: MediaCodec, format: MediaFormat) {}
        override fun onError(codec: MediaCodec, e: MediaCodec.CodecException) = onStopped()

        override fun onOutputBufferAvailable(codec: MediaCodec, index: Int, info: MediaCodec.BufferInfo) {
            if (stopped) return
            try {
                val bytes = ByteArray(info.size)
                codec.getOutputBuffer(index)?.apply {
                    position(info.offset)
                    get(bytes)
                }
                codec.releaseOutputBuffer(index, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) {
                    parameterSets = bytes
                    return
                }
                if (bytes.isEmpty()) return
                val key = info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0
                // Screen timestamps are on the nanoTime clock; some encoders make up their own.
                val now = System.nanoTime() / 1000
                val captured = info.presentationTimeUs.takeIf { it in now - 500_000..now } ?: now
                streamer?.sendFrame(if (key) parameterSets + bytes else bytes, key, captured)
            } catch (_: IllegalStateException) {
                // stop() ran on another thread.
            }
        }
    }

    private companion object {
        /** A 1440 x 810 desktop on a 1080p picture: the wide layout, readable from the sofa. */
        const val LOGICAL_DPI = 213

        fun format(width: Int, height: Int, fps: Int, bitrate: Int): MediaFormat =
            MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                // Key frames are sent when the TV asks for one; regular ones would stutter.
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 3600)
                // Sharpens a still picture and keeps the stream alive.
                setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 100_000)
                setFloat("max-fps-to-encoder", fps.toFloat())
                setInteger(MediaFormat.KEY_PRIORITY, 0)
                setInteger("latency", 1)
                setInteger("max-bframes", 0)
            }
    }
}
