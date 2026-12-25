package science.deptoftheunseen.parabola

import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.SocketTimeoutException
import java.nio.ByteBuffer
import java.util.TreeMap
import java.util.concurrent.locks.LockSupport
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec
import kotlin.concurrent.thread

/**
 * Sends encoded video to a Chromecast's built-in mirroring receiver (the one Chrome
 * uses for tab casting): encrypted RTP over UDP, with lost packets sent again.
 *
 * Wire format: openscreen `cast/streaming/impl/rtp_defines.h`. Plain JVM code, so
 * `CastVideoStreamerTest` can run it against a lossy receiver without a phone.
 */
class CastVideoStreamer(
    host: InetAddress,
    port: Int,
    private val senderSsrc: Int,
    private val receiverSsrc: Int,
    aesKey: ByteArray,
    private val aesIvMask: ByteArray,
    private val maxBitrate: Int,
    private val listener: Listener,
) {
    interface Listener {
        fun onKeyFrameNeeded()
        fun onBitrate(bitsPerSecond: Int)
        fun onStopped()
    }

    private class Frame(val id: Int, val key: Boolean, val rtp: Int, val data: ByteArray) {
        val packets = maxOf(1, (data.size + MAX_PAYLOAD - 1) / MAX_PAYLOAD)
        val sentAt = LongArray(packets)
    }

    private val socket = DatagramSocket().apply {
        connect(host, port)
        sendBufferSize = 1 shl 20
        soTimeout = 10
        try {
            trafficClass = 0xA0 // Video priority on Wi-Fi.
        } catch (_: Exception) {
        }
    }
    private val keySpec = SecretKeySpec(aesKey, "AES")
    private val lock = Any()
    private val unacked = TreeMap<Int, Frame>()
    private var nextId = 0
    private var checkpoint = -1
    private var lastKeyId = -1
    private var waitingForKey = true
    private var sequence = 0
    private var lastRtpUs = -1L
    private var lastRtp = 0
    private var lastNtp = 0L
    private var packetCount = 0
    private var octetCount = 0
    private var keyAskedAt = 0L
    private var lastSentAt = 0L
    private var lastHeardAt = now()
    private var windowSent = 0
    private var windowResent = 0
    private var windowDropped = false
    private var bitrate = maxBitrate

    @Volatile
    private var running = true
    private val worker = thread(name = "cast-rtcp", isDaemon = true) { feedbackLoop() }

    /** [annexB] is one whole encoded picture; key frames carry their SPS and PPS. */
    fun sendFrame(annexB: ByteArray, key: Boolean, captureUs: Long) {
        val frame: Frame
        synchronized(lock) {
            if (!running) return
            val waiting = nextId - 1 - checkpoint
            // A delta frame is useless once an earlier one was skipped, so after
            // falling behind, start again from a fresh key frame.
            if (!key && (waitingForKey || waiting >= MAX_WAITING_DELTA) || waiting >= MAX_WAITING) {
                waitingForKey = true
                windowDropped = windowDropped || waiting >= MAX_WAITING_DELTA
                askForKeyFrame()
                return
            }
            if (key) waitingForKey = false
            val us = maxOf(captureUs, lastRtpUs + 1000)
            lastRtpUs = us
            lastRtp = (us * 9 / 100).toInt()
            val wallUs = System.currentTimeMillis() * 1000 - (now() / 1000 - us).coerceIn(0, 1_000_000)
            lastNtp = ntp(wallUs)
            frame = Frame(nextId++, key, lastRtp, encrypt(nextId - 1, annexB))
            if (key) lastKeyId = frame.id
            unacked[frame.id] = frame
            if (frame.id == 0) sendReport()
        }
        for (i in 0 until frame.packets) {
            synchronized(lock) { sendPacket(frame, i) }
            // Spread big frames out a little: routers drop long bursts.
            if (i % 16 == 15) LockSupport.parkNanos(1_000_000)
        }
    }

    fun stop() {
        running = false
        socket.close()
    }

    private fun encrypt(frameId: Int, data: ByteArray): ByteArray {
        val iv = ByteArray(16)
        ByteBuffer.wrap(iv).putInt(8, frameId)
        for (i in iv.indices) iv[i] = (iv[i].toInt() xor aesIvMask[i].toInt()).toByte()
        return Cipher.getInstance("AES/CTR/NoPadding").run {
            init(Cipher.ENCRYPT_MODE, keySpec, IvParameterSpec(iv))
            doFinal(data)
        }
    }

    private fun sendPacket(f: Frame, index: Int) {
        val start = index * MAX_PAYLOAD
        val size = minOf(MAX_PAYLOAD, f.data.size - start)
        val last = index == f.packets - 1
        val b = ByteBuffer.allocate(HEADER + size)
        b.put(0x80.toByte())
        b.put(((if (last) 0x80 else 0) or PAYLOAD_TYPE).toByte())
        b.putShort(sequence++.toShort())
        b.putInt(f.rtp)
        b.putInt(senderSsrc)
        b.put((if (f.key) 0xC0 else 0x40).toByte())
        b.put(f.id.toByte())
        b.putShort(index.toShort())
        b.putShort((f.packets - 1).toShort())
        b.put((if (f.key) f.id else f.id - 1).toByte())
        b.put(f.data, start, size)
        send(b.array())
        lastSentAt = now()
        f.sentAt[index] = lastSentAt
        packetCount++
        octetCount += size
        windowSent++
    }

    private fun sendReport() {
        val b = ByteBuffer.allocate(28)
        b.put(0x80.toByte()).put(200.toByte()).putShort(6)
        b.putInt(senderSsrc).putLong(lastNtp).putInt(lastRtp)
        b.putInt(packetCount).putInt(octetCount)
        send(b.array())
    }

    private fun send(bytes: ByteArray) {
        try {
            socket.send(DatagramPacket(bytes, bytes.size))
        } catch (_: Exception) {
            // Wi-Fi hiccup: feedback asks for the packet again, or the watchdog ends it.
        }
    }

    private fun feedbackLoop() {
        val packet = DatagramPacket(ByteArray(2048), 2048)
        var reportAt = now()
        var adaptAt = now()
        while (running) {
            try {
                packet.length = 2048
                socket.receive(packet)
                synchronized(lock) { onFeedback(ByteBuffer.wrap(packet.data, 0, packet.length)) }
            } catch (_: SocketTimeoutException) {
            } catch (_: Exception) {
                if (running) LockSupport.parkNanos(10_000_000)
            }
            val t = now()
            synchronized(lock) {
                if (nextId > 0 && t - reportAt > 100 * MS) {
                    reportAt = t
                    sendReport()
                }
                // The newest frame may be lost entirely, and nothing after it says so.
                val newest = unacked[nextId - 1]
                if (newest != null && t - lastSentAt > 40 * MS) sendPacket(newest, newest.packets - 1)
                if (t - adaptAt > 1000 * MS) {
                    adaptAt = t
                    adapt()
                }
            }
            if (running && t - lastHeardAt > 8000 * MS) {
                stop()
                listener.onStopped()
            }
        }
    }

    private fun adapt() {
        val lossy = windowSent > 30 && windowResent * 20 > windowSent
        val next = when {
            windowDropped -> bitrate * 6 / 10
            lossy -> bitrate * 8 / 10
            else -> bitrate + maxBitrate / 20
        }.coerceIn(MIN_BITRATE.coerceAtMost(maxBitrate), maxBitrate)
        windowSent = 0
        windowResent = 0
        windowDropped = false
        if (next != bitrate) {
            bitrate = next
            listener.onBitrate(next)
        }
    }

    private fun askForKeyFrame() {
        val t = now()
        if (t - keyAskedAt < 250 * MS) return
        keyAskedAt = t
        listener.onKeyFrameNeeded()
    }

    /** Reads a compound RTCP packet. Anything malformed or not for us is ignored. */
    private fun onFeedback(b: ByteBuffer) {
        while (b.remaining() >= 4) {
            val first = b.get().toInt() and 0xFF
            val type = b.get().toInt() and 0xFF
            val size = (b.short.toInt() and 0xFFFF) * 4
            if (first shr 6 != 2 || size > b.remaining()) return
            val body = b.slice().limit(size) as ByteBuffer
            b.position(b.position() + size)
            if (type == 201) lastHeardAt = now()
            if (type != 206 || size < 8) continue
            if (body.int != receiverSsrc || body.int != senderSsrc) continue
            lastHeardAt = now()
            when (first and 0x1F) {
                1 -> if (lastKeyId <= checkpoint) askForKeyFrame()
                15 -> onCastFeedback(body)
            }
        }
    }

    private fun onCastFeedback(b: ByteBuffer) {
        if (b.remaining() < 8 || b.int != CAST) return
        val acked = expandUpTo(b.get(), nextId - 1)
        var losses = b.get().toInt() and 0xFF
        b.short // Playout delay the receiver is using.
        if (acked < checkpoint) return
        checkpoint = acked
        unacked.headMap(acked, true).clear()
        val t = now()
        while (losses-- > 0 && b.remaining() >= 4) {
            val low = b.get().toInt() and 0xFF
            val id = checkpoint + 1 + ((low - (checkpoint + 1)) and 0xFF)
            val firstLost = b.short.toInt() and 0xFFFF
            val bits = b.get().toInt() and 0xFF
            val frame = unacked[id] ?: continue
            if (firstLost == ALL_LOST) {
                for (i in 0 until frame.packets) resend(frame, i, t)
            } else {
                resend(frame, firstLost, t)
                for (n in 0 until 8) if (bits shr n and 1 == 1) resend(frame, firstLost + 1 + n, t)
            }
        }
    }

    private fun resend(f: Frame, index: Int, t: Long) {
        // Not yet sent, or sent so recently that the feedback can't know about it.
        if (index >= f.packets || f.sentAt[index] == 0L || t - f.sentAt[index] < 15 * MS) return
        windowResent++
        sendPacket(f, index)
    }

    companion object {
        private const val HEADER = 19
        private const val MAX_PAYLOAD = 1400
        /** What Android TV receivers require for video, whatever the codec. */
        const val PAYLOAD_TYPE = 96
        private const val CAST = 0x43415354
        private const val ALL_LOST = 0xFFFF
        private const val MS = 1_000_000L
        private const val MIN_BITRATE = 1_500_000
        // Frame ids travel as one byte; the protocol allows 120 frames in the air.
        private const val MAX_WAITING_DELTA = 45
        private const val MAX_WAITING = 110

        private fun now() = System.nanoTime()

        private fun ntp(unixUs: Long): Long {
            val seconds = unixUs / 1_000_000 + 2_208_988_800L
            val fraction = (unixUs % 1_000_000 shl 32) / 1_000_000
            return (seconds shl 32) or fraction
        }

        /** The largest id no greater than [max] whose low byte is [low]. */
        internal fun expandUpTo(low: Byte, max: Int) = max - ((max - low.toInt()) and 0xFF)
    }
}
