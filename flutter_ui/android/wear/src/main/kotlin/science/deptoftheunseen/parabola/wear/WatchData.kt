package science.deptoftheunseen.parabola.wear

import android.content.ComponentName
import android.content.Context
import android.text.format.DateFormat
import androidx.wear.tiles.TileService
import androidx.wear.watchface.complications.datasource.ComplicationDataSourceUpdateRequester
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import android.text.format.DateUtils

/** Where the watch keeps the phone's snapshot and its own location. */
object WatchStore {
    private const val PREFS = "parabola_watch_v1"
    private const val KEY_SNAPSHOT = "snapshot_json"
    private const val KEY_LAT = "lat"
    private const val KEY_LON = "lon"

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Stores a `parabola-watch-v1` snapshot (the `watch` object the phone writes) and redraws. */
    fun saveSnapshot(c: Context, json: String) {
        if (WatchProtocol.parseSnapshot(json) == null) return
        prefs(c).edit().putString(KEY_SNAPSHOT, json).apply()
        refreshSurfaces(c)
    }

    fun snapshot(c: Context): WatchProtocol.Snapshot? = prefs(c).getString(KEY_SNAPSHOT, null)?.let(WatchProtocol::parseSnapshot)

    fun saveLocation(c: Context, lat: Double, lon: Double) {
        prefs(c).edit().putFloat(KEY_LAT, lat.toFloat()).putFloat(KEY_LON, lon.toFloat()).apply()
        refreshSurfaces(c)
    }

    fun location(c: Context): Pair<Double, Double>? {
        val p = prefs(c)
        if (!p.contains(KEY_LAT)) return null
        return p.getFloat(KEY_LAT, 0f).toDouble() to p.getFloat(KEY_LON, 0f).toDouble()
    }

    fun refreshSurfaces(c: Context) {
        TileService.getUpdater(c).requestUpdate(ParabolaTileService::class.java)
        for (cls in listOf(MoonComplicationService::class.java, HourComplicationService::class.java)) {
            ComplicationDataSourceUpdateRequester.create(c, ComponentName(c, cls)).requestUpdateAll()
        }
    }
}

/** One labelled line on every watch surface: [text] is shown, [spoken] is what TalkBack reads. */
data class GlanceLine(val label: String, val text: String, val spoken: String)

/**
 * Everything the Tile, complications and app show, already localized.
 * Moon sign, phase and illumination are geometry and are always computed on the watch;
 * the planetary hour, next lunation, transit and retrogrades come from the phone's
 * snapshot when an entry covers now, else from the watch (hour and lunation only).
 */
class Glance(
    val moonSignIndex: Int,
    val moonDegree: Int,
    val phaseIndex: Int,
    val illumination: Int,
    val hour: SkyCalc.PlanetaryHour?,
    val hourEndLabel: String?,
    val hourStatus: String?,
    val lines: List<GlanceLine>,
    val fromPhone: Boolean,
    /** The phone's last snapshot, also when it is too old to show (for its chart list and links). */
    val snapshot: WatchProtocol.Snapshot?,
    /** Age or staleness of the phone data, spoken and shown under the lines; null without a snapshot. */
    val status: String?,
) {
    companion object {
        private val PLANETS_EN = listOf("Sun", "Moon", "Mars", "Mercury", "Jupiter", "Venus", "Saturn")
        private val SYMBOLS = Regex("""[\p{So}\p{Sk}&&[^°]]""")

        fun build(c: Context, nowMs: Long = System.currentTimeMillis()): Glance {
            val r = c.resources
            val signs = r.getStringArray(R.array.sign_names)
            val planetsOf = r.getStringArray(R.array.planet_of)
            val phases = r.getStringArray(R.array.phase_names)
            val jd = SkyCalc.jd(nowMs)
            val moon = SkyCalc.moonLongitude(jd)
            val elong = SkyCalc.elongation(jd)
            val sign = (moon / 30).toInt() % 12
            val deg = (moon % 30).toInt()
            val phase = SkyCalc.phaseIndex(elong)
            val illum = SkyCalc.illuminationPct(elong)
            val zone = ZoneId.systemDefault()
            val timeFmt = DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(Locale.getDefault(), "jmm"))
            val dayTimeFmt = DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(Locale.getDefault(), "EEEjmm"))

            val snapshot = WatchStore.snapshot(c)
            val rows = snapshot?.rowsAt(nowMs)
            val lines = mutableListOf(
                GlanceLine(
                    r.getString(R.string.label_moon),
                    r.getString(R.string.moon_in, signs[sign], deg),
                    r.getString(R.string.moon_in_spoken, signs[sign], deg),
                ),
                r.getString(R.string.phase_line, phases[phase], illum).let {
                    GlanceLine(r.getString(R.string.label_phase), it, it)
                },
            )

            // Planetary hour: the phone's (its location and the full core) or the watch's own.
            var hour: SkyCalc.PlanetaryHour? = null
            var hourEnd: String? = null
            var hourStatus: String? = null
            val phoneHour = rows?.get("planetary_hour")
            if (phoneHour != null) {
                val value = phoneHour.first
                val lord = PLANETS_EN.indexOf(value.substringBefore(' '))
                val day = PLANETS_EN.indexOf(value.substringAfter("· ", "").substringBefore(' '))
                if (lord >= 0 && day >= 0) {
                    hour = SkyCalc.PlanetaryHour(lord, day, phoneHour.second.startsWith("Diurnal"), 0, 0)
                    hourEnd = Regex("""[–-](\d{1,2}:\d{2})\)""").find(phoneHour.second)?.groupValues?.get(1)
                } else {
                    hourStatus = value // "Set city" / "Circumpolar" from the core
                }
            } else {
                val loc = WatchStore.location(c)
                if (loc == null) {
                    hourStatus = r.getString(R.string.hour_needs_location)
                } else {
                    hour = SkyCalc.planetaryHour(nowMs, loc.first, loc.second, zone)
                    if (hour == null) hourStatus = r.getString(R.string.hour_polar)
                    else hourEnd = timeFmt.format(Instant.ofEpochMilli(hour.endMs).atZone(zone))
                }
            }
            val hourText = if (hour != null) {
                listOfNotNull(
                    r.getString(R.string.hour_value, planetsOf[hour.lord]),
                    hourEnd?.let { r.getString(R.string.hour_until, it) },
                    r.getString(R.string.day_ruler, planetsOf[hour.dayRuler]),
                ).joinToString(" · ")
            } else {
                hourStatus.orEmpty()
            }
            lines += GlanceLine(r.getString(R.string.label_hour), hourText, hourText.replace(" · ", ", "))

            // Next lunation: the phone's names eclipses too; the watch knows New and Full Moons.
            val phoneLunation = rows?.get("next_lunation")
            val lunationText = if (phoneLunation != null) {
                plain(listOf(phoneLunation.first, phoneLunation.second).filter { it.isNotBlank() }.joinToString(" · "))
            } else {
                val l = SkyCalc.nextLunation(jd)
                val name = r.getString(if (l.isFull) R.string.full_moon else R.string.new_moon)
                "$name · ${dayTimeFmt.format(Instant.ofEpochMilli(SkyCalc.epochMs(l.jd)).atZone(zone))}"
            }
            lines += GlanceLine(r.getString(R.string.label_lunation), lunationText, lunationText.replace(" · ", ", "))

            if (rows != null) {
                // Personal line: the transit, or why there is none. Nothing private while locked.
                val transit = when (snapshot.chartState) {
                    "vault_locked" -> r.getString(R.string.vault_locked)
                    "ok" -> rows["tightest_transit"]?.let { (v, d) ->
                        plain(listOf(v, d).filter { it.isNotBlank() }.joinToString(" · "))
                    }
                    else -> r.getString(R.string.no_chart)
                }
                if (!transit.isNullOrBlank()) {
                    val label = snapshot.chart?.let { r.getString(R.string.label_transit_for, it.label) }
                        ?: r.getString(R.string.label_transit)
                    lines += GlanceLine(label, transit, transit.replace(" · ", ", "))
                }
                rows["retrograde_list"]?.let { (v, d) ->
                    val text = if (v.startsWith("0")) r.getString(R.string.retro_none) else plain(d)
                    if (text.isNotBlank()) lines += GlanceLine(r.getString(R.string.label_retro), text, text.replace(" · ", ", "))
                }
            }

            val status = snapshot?.generatedAtMs?.let { at ->
                val age = DateUtils.getRelativeTimeSpanString(at, nowMs, DateUtils.MINUTE_IN_MILLIS).toString()
                r.getString(if (rows == null) R.string.phone_data_stale else R.string.phone_data_age, age)
            }
            return Glance(sign, deg, phase, illum, hour, hourEnd, hourStatus, lines, rows != null, snapshot, status)
        }

        /** Core strings carry planet glyphs and "Rx"; drop the glyphs so nothing is read as a symbol name. */
        private fun plain(s: String) =
            s.replace(SYMBOLS, "").replace("\uFE0F", "").replace(Regex("""\s+"""), " ")
                .replace(Regex("""^[\s·]+|[\s·]+$"""), "")
    }
}
