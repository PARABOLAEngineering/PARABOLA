package science.deptoftheunseen.parabola.wear

import java.time.Instant
import org.json.JSONArray
import org.json.JSONObject

/**
 * `parabola-watch-v1`, the phone <-> watch protocol defined in src/watch.rs and
 * docs/WATCH_INTEGRATIONS.md. Pure org.json, no Android types, so the JVM tests
 * check it against the shared fixtures in tests/fixtures/watch/.
 * Unknown fields, rows and chart states are ignored, never fatal.
 */
object WatchProtocol {
    const val SCHEMA = "parabola-watch-v1"

    data class ChartRef(val caseId: String, val chartId: String, val label: String, val openUri: String)

    data class Entry(val atMs: Long, val rows: Map<String, Pair<String, String>>)

    data class Snapshot(
        val generatedAtMs: Long?,
        /** `ok`, `no_chart` or `vault_locked`; anything else reads as `no_chart`. */
        val chartState: String,
        val chart: ChartRef?,
        val charts: List<ChartRef>,
        val skyUri: String?,
        val entries: List<Entry>,
    ) {
        /** Rows in force at [nowMs]; null when nothing covers it (no entry yet, or older than [staleMs] with none after). */
        fun rowsAt(nowMs: Long, staleMs: Long = 90L * 60L * 1000L): Map<String, Pair<String, String>>? {
            val past = entries.filter { it.atMs <= nowMs }.maxByOrNull { it.atMs } ?: return null
            val hasLater = entries.any { it.atMs > nowMs }
            return if (hasLater || nowMs - past.atMs <= staleMs) past.rows else null
        }
    }

    private fun instant(s: String?): Long? = s?.let { runCatching { Instant.parse(it).toEpochMilli() }.getOrNull() }

    private fun chartRef(o: JSONObject?): ChartRef? {
        o ?: return null
        val caseId = o.optString("caseId")
        if (caseId.isEmpty()) return null
        return ChartRef(caseId, o.optString("chartId"), o.optString("label"), o.optString("openUri"))
    }

    /** Null for anything that is not a `parabola-watch-v1` snapshot. */
    fun parseSnapshot(json: String): Snapshot? {
        val o = runCatching { JSONObject(json) }.getOrNull() ?: return null
        if (o.optString("schemaVersion") != SCHEMA) return null
        val entries = mutableListOf<Entry>()
        val arr = o.optJSONArray("entries") ?: JSONArray()
        for (i in 0 until arr.length()) {
            val e = arr.optJSONObject(i) ?: continue
            val at = instant(e.optString("t")) ?: continue
            val rowsObj = e.optJSONObject("rows") ?: JSONObject()
            val rows = rowsObj.keys().asSequence().mapNotNull { k ->
                val pair = rowsObj.optJSONArray(k) ?: return@mapNotNull null
                k to (pair.optString(0) to pair.optString(1))
            }.toMap()
            entries += Entry(at, rows)
        }
        val chartsArr = o.optJSONArray("charts") ?: JSONArray()
        val state = o.optString("chartState").takeIf { it == "ok" || it == "vault_locked" } ?: "no_chart"
        return Snapshot(
            generatedAtMs = instant(o.optString("generatedAtUtc")),
            chartState = state,
            // Never trust a chart in a locked or chart-less snapshot.
            chart = if (state == "ok") chartRef(o.optJSONObject("chart")) else null,
            charts = if (state == "vault_locked") emptyList() else (0 until chartsArr.length()).mapNotNull { chartRef(chartsArr.optJSONObject(it)) },
            skyUri = o.optString("skyUri").takeIf { it.startsWith("parabola://") },
            entries = entries.sortedBy { it.atMs },
        )
    }

    // Commands the watch sends; the phone decodes them with src/watch.rs.
    private fun command(cmd: String, vararg fields: Pair<String, String?>): String {
        val o = JSONObject().put("v", 1).put("cmd", cmd)
        for ((k, v) in fields) if (v != null) o.put(k, v)
        return o.toString()
    }

    fun refresh() = command("refresh")
    fun openSky() = command("open")
    fun openChart(caseId: String) = command("open", "caseId" to caseId)
    /** An empty [caseId] returns to the default chart (yourself). */
    fun follow(caseId: String, chartId: String?) = command("follow", "caseId" to caseId, "chartId" to chartId)
}
