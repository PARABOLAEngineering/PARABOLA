package science.deptoftheunseen.parabola

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.SocketTimeoutException
import java.nio.ByteBuffer
import java.util.Random
import java.util.concurrent.atomic.AtomicInteger
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

class CastVideoStreamerTest {
    private val key = ByteArray(16) { (it * 7).toByte() }
    private val mask = ByteArray(16) { (it * 13 + 1).toByte() }

    /** A receiver that loses packets and asks for them again, like a TV on busy Wi-Fi. */
    private class Tv(val lossPercent: Int) {
        val socket = DatagramSocket(0, InetAddress.getLoopbackAddress()).apply { soTimeout = 10 }
        val random = Random(1)
        val parts = HashMap<Int, Array<ByteArray?>>()
        val keys = HashMap<Int, Boolean>()
        val frames = ArrayList<ByteArray>()
        var reports = 0

        fun poll() {
            val p = DatagramPacket(ByteArray(2048), 2048)
            try {
                socket.receive(p)
            } catch (_: SocketTimeoutException) {
                return
            }
            val b = ByteBuffer.wrap(p.data, 0, p.length)
            if (p.data[1] == 200.toByte()) {
                assertEquals(28, p.length)
                reports++
            } else if (random.nextInt(100) >= lossPercent) {
                assertEquals(0x80.toByte(), b.get())
                val markerAndType = b.get().toInt() and 0xFF
                assertEquals(CastVideoStreamer.PAYLOAD_TYPE, markerAndType and 0x7F)
                b.position(12)
                val flags = b.get().toInt() and 0xFF
                val low = b.get().toInt() and 0xFF
                val index = b.short.toInt()
                val last = b.short.toInt()
                val reference = b.get().toInt() and 0xFF
                assertEquals(index == last, markerAndType and 0x80 != 0)
                val isKey = flags and 0x80 != 0
                assertEquals(if (isKey) low else (low - 1) and 0xFF, reference)
                var id = frames.size - 128
                while (id and 0xFF != low) id++
                if (id >= frames.size) {
                    keys[id] = isKey
                    parts.getOrPut(id) { arrayOfNulls(last + 1) }[index] = ByteArray(b.remaining()).also { b.get(it) }
                }
            }
            while (parts[frames.size]?.all { it != null } == true) {
                frames += parts.remove(frames.size)!!.fold(ByteArray(0)) { a, x -> a + x!! }
            }
            feedback(p)
        }

        private fun feedback(to: DatagramPacket) {
            // 0xFFFF: nothing of that frame has arrived.
            val losses = (frames.size..(parts.keys.maxOrNull() ?: -1)).flatMap { id ->
                parts[id]?.let { got -> got.indices.filter { got[it] == null }.map { id to it } } ?: listOf(id to 0xFFFF)
            }.take(50)
            val b = ByteBuffer.allocate(20 + losses.size * 4)
            b.put(0x8F.toByte()).put(206.toByte()).putShort((b.capacity() / 4 - 1).toShort())
            b.putInt(2).putInt(1).put("CAST".toByteArray())
            b.put((frames.size - 1).toByte()).put(losses.size.toByte()).putShort(100)
            for ((id, packet) in losses) b.put(id.toByte()).putShort(packet.toShort()).put(0)
            socket.send(DatagramPacket(b.array(), b.capacity(), to.socketAddress))
        }
    }

    private fun decrypt(id: Int, data: ByteArray): ByteArray {
        val iv = mask.copyOf()
        for (i in 0 until 4) iv[8 + i] = (iv[8 + i].toInt() xor (id ushr (24 - 8 * i))).toByte()
        return Cipher.getInstance("AES/CTR/NoPadding").run {
            init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), IvParameterSpec(iv))
            doFinal(data)
        }
    }

    private fun streamer(tv: Tv, keyRequests: AtomicInteger = AtomicInteger()) = CastVideoStreamer(
        InetAddress.getLoopbackAddress(), tv.socket.localPort, 1, 2, key, mask, 10_000_000,
        object : CastVideoStreamer.Listener {
            override fun onKeyFrameNeeded() {
                keyRequests.incrementAndGet()
            }
            override fun onBitrate(bitsPerSecond: Int) {}
            override fun onStopped() {}
        },
    )

    @Test
    fun everyFrameArrivesInOrderDespiteLoss() {
        val tv = Tv(lossPercent = 10)
        val s = streamer(tv)
        val random = Random(2)
        // Over 256 frames, so the one-byte frame ids wrap around.
        val sent = List(300) { ByteArray(if (it == 0) 90_000 else 200 + random.nextInt(9000)).also(random::nextBytes) }
        val feeder = Thread {
            sent.forEachIndexed { i, f ->
                s.sendFrame(f, i == 0, System.nanoTime() / 1000)
                Thread.sleep(12)
            }
        }
        feeder.start()
        val end = System.nanoTime() + 20_000_000_000
        while (tv.frames.size < sent.size && System.nanoTime() < end) tv.poll()
        feeder.join()
        s.stop()
        assertEquals(sent.size, tv.frames.size)
        sent.forEachIndexed { i, f -> assertArrayEquals("frame $i", f, decrypt(i, tv.frames[i])) }
        assertTrue(tv.reports > 5)
    }

    @Test
    fun asksForAKeyFrameInsteadOfPilingUp() {
        val tv = Tv(lossPercent = 0)
        val asked = AtomicInteger()
        val s = streamer(tv, asked)
        s.sendFrame(ByteArray(100), false, 1) // Nothing can start on a delta frame.
        assertEquals(1, asked.get())
        s.sendFrame(ByteArray(100), true, 2)
        // The TV stays silent, so most of these must be dropped, not queued.
        Thread.sleep(300)
        repeat(100) { s.sendFrame(ByteArray(100), false, 3L + it) }
        assertEquals(2, asked.get())
        s.stop()
        tv.socket.close()
    }

    @Test
    fun oneByteFrameIdsExpandToTheNewestPossible() {
        assertEquals(300, CastVideoStreamer.expandUpTo(300.toByte(), 300))
        assertEquals(255, CastVideoStreamer.expandUpTo(255.toByte(), 300))
        assertEquals(-1, CastVideoStreamer.expandUpTo((-1).toByte(), 5))
    }
}
