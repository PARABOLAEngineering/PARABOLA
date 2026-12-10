package science.deptoftheunseen.parabola.wear

import java.io.File
import java.time.Instant
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The Kotlin side of the shared fixtures in tests/fixtures/watch/ (Rust: src/watch.rs tests). */
class WatchProtocolTest {
    // Gradle runs unit tests from the module directory, flutter_ui/android/wear.
    private fun fixture(name: String) = File("../../../tests/fixtures/watch/$name").readText()
    private fun ms(iso: String) = Instant.parse(iso).toEpochMilli()
    private fun flat(o: JSONObject) = o.keys().asSequence().associateWith { o.get(it).toString() }

    @Test
    fun snapshotFixtureDecodesTolerantly() {
        val s = WatchProtocol.parseSnapshot(fixture("snapshot_v1.json"))!!
        assertEquals("ok", s.chartState)
        assertEquals("case_123", s.chart!!.caseId)
        assertEquals(listOf("Me", "Ana"), s.charts.map { it.label })
        assertEquals("parabola://v1/open?feature=here_and_now", s.skyUri)
        assertEquals(2, s.entries.size)
        val rows = s.rowsAt(ms("2026-06-15T16:30:00Z"))!!
        assertEquals("Venus Hr · Moon Day" to "Diurnal #3 · 42m left (10:15–11:20)", rows["planetary_hour"])
        assertTrue("unknown rows are kept, not fatal", rows.containsKey("future_row"))
        // The last entry holds for 90 minutes, then the snapshot is stale.
        assertNotNull(s.rowsAt(ms("2026-06-15T18:00:00Z")))
        assertNull(s.rowsAt(ms("2026-06-15T19:00:00Z")))
        assertNull(s.rowsAt(ms("2026-06-15T15:00:00Z")))
    }

    @Test
    fun lockedOrForeignSnapshotsRevealNothing() {
        val locked = JSONObject(fixture("snapshot_v1.json")).put("chartState", "vault_locked").toString()
        val s = WatchProtocol.parseSnapshot(locked)!!
        assertNull(s.chart)
        assertTrue(s.charts.isEmpty())
        assertEquals("no_chart", WatchProtocol.parseSnapshot(JSONObject(fixture("snapshot_v1.json")).put("chartState", "mystery").toString())!!.chartState)
        assertNull(WatchProtocol.parseSnapshot(fixture("snapshot_v1.json").replace("-v1", "-v9")))
        assertNull(WatchProtocol.parseSnapshot("not json"))
    }

    @Test
    fun commandsMatchTheSharedFixture() {
        val want = JSONArray(fixture("commands_v1.json"))
        val made = listOf(
            WatchProtocol.refresh(),
            WatchProtocol.openSky(),
            WatchProtocol.openChart("case_123"),
            WatchProtocol.follow("case_123", "natal_1"),
            WatchProtocol.follow("", null),
        )
        for ((i, json) in made.withIndex()) {
            assertEquals("command $i", flat(want.getJSONObject(i)), flat(JSONObject(json)))
        }
    }

    /** Stands in for the Data Layer: records what would go to the phone. */
    private class FakeTransport(private val result: SendResult) : PhoneTransport {
        val sent = mutableListOf<String>()
        val opened = mutableListOf<String>()
        override fun send(commandJson: String, done: (SendResult) -> Unit) { sent += commandJson; done(result) }
        override fun open(uri: String, done: (SendResult) -> Unit) { opened += uri; done(result) }
    }

    @Test
    fun fakeTransportCarriesCommandsAndGuardsLinks() {
        val phone = FakeTransport(SendResult.SENT)
        val results = mutableListOf<SendResult>()
        val snap = WatchProtocol.parseSnapshot(fixture("snapshot_v1.json"))!!
        PhoneLink.send(phone, WatchProtocol.follow(snap.charts[1].caseId, snap.charts[1].chartId)) { results += it }
        PhoneLink.open(phone, snap.chart!!.openUri) { results += it }
        PhoneLink.open(phone, "https://example.com/") { results += it }
        assertEquals(listOf(SendResult.SENT, SendResult.SENT, SendResult.NO_LINK), results)
        assertEquals("follow", JSONObject(phone.sent.single()).getString("cmd"))
        assertEquals("case_456", JSONObject(phone.sent.single()).getString("caseId"))
        assertEquals(listOf("parabola://v1/open?case=case_123"), phone.opened)

        val away = FakeTransport(SendResult.UNREACHABLE)
        PhoneLink.send(away, WatchProtocol.refresh()) { results += it }
        assertEquals(SendResult.UNREACHABLE, results.last())
        PhoneLink.send(NoPhoneTransport, WatchProtocol.refresh()) { results += it }
        assertEquals(SendResult.NO_LINK, results.last())
    }
}
