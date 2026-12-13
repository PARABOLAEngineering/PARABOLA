package science.deptoftheunseen.parabola.wear

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.sin

/**
 * The watch's own low-precision sky, used when no phone snapshot covers "now"
 * (FOSS build, or the phone has been away for a day). Textbook series only
 * (Meeus, Astronomical Algorithms, ch. 15, 25 and 47; the lunar series cut to
 * its 25 largest terms): Moon within about 0.05°, Sun within 0.01°, so sign and
 * phase changes land within a few minutes of the core's. Tropical zodiac, UT
 * used as TT (ΔT moves the Moon by under 0.01°).
 */
object SkyCalc {
    private const val DEG = PI / 180.0

    fun jd(epochMs: Long): Double = epochMs / 86_400_000.0 + 2440587.5
    fun epochMs(jd: Double): Long = ((jd - 2440587.5) * 86_400_000.0).toLong()

    private fun norm360(a: Double) = ((a % 360.0) + 360.0) % 360.0
    private fun norm180(a: Double) = norm360(a + 180.0) - 180.0
    private fun centuries(jd: Double) = (jd - 2451545.0) / 36525.0

    /** Apparent geocentric longitude of the Sun, degrees. */
    fun sunLongitude(jd: Double): Double {
        val t = centuries(jd)
        val l0 = 280.46646 + 36000.76983 * t
        val m = (357.52911 + 35999.05029 * t) * DEG
        val c = (1.914602 - 0.004817 * t) * sin(m) + 0.019993 * sin(2 * m) + 0.000289 * sin(3 * m)
        val omega = (125.04 - 1934.136 * t) * DEG
        return norm360(l0 + c - 0.00569 - 0.00478 * sin(omega))
    }

    // Meeus table 47.A, largest terms: multiples of D, M, M', F and the coefficient in 1e-6 degrees.
    private val MOON_TERMS = arrayOf(
        intArrayOf(0, 0, 1, 0, 6288774), intArrayOf(2, 0, -1, 0, 1274027), intArrayOf(2, 0, 0, 0, 658314),
        intArrayOf(0, 0, 2, 0, 213618), intArrayOf(0, 1, 0, 0, -185116), intArrayOf(0, 0, 0, 2, -114332),
        intArrayOf(2, 0, -2, 0, 58793), intArrayOf(2, -1, -1, 0, 57066), intArrayOf(2, 0, 1, 0, 53322),
        intArrayOf(2, -1, 0, 0, 45758), intArrayOf(0, 1, -1, 0, -40923), intArrayOf(1, 0, 0, 0, -34720),
        intArrayOf(0, 1, 1, 0, -30383), intArrayOf(2, 0, 0, -2, 15327), intArrayOf(0, 0, 1, 2, -12528),
        intArrayOf(0, 0, 1, -2, 10980), intArrayOf(4, 0, -1, 0, 10675), intArrayOf(0, 0, 3, 0, 10034),
        intArrayOf(4, 0, -2, 0, 8548), intArrayOf(2, 1, -1, 0, -7888), intArrayOf(2, 1, 0, 0, -6766),
        intArrayOf(1, 0, -1, 0, -5163), intArrayOf(1, 1, 0, 0, 4987), intArrayOf(2, -1, 1, 0, 4036),
        intArrayOf(2, 0, 2, 0, 3994),
    )

    /** Apparent geocentric longitude of the Moon, degrees. */
    fun moonLongitude(jd: Double): Double {
        val t = centuries(jd)
        val lp = 218.3164477 + 481267.88123421 * t
        val d = (297.8501921 + 445267.1114034 * t) * DEG
        val m = (357.5291092 + 35999.0502909 * t) * DEG
        val mp = (134.9633964 + 477198.8675055 * t) * DEG
        val f = (93.2720950 + 483202.0175233 * t) * DEG
        val e = 1.0 - 0.002516 * t
        var sum = 0.0
        for (k in MOON_TERMS) {
            val arg = k[0] * d + k[1] * m + k[2] * mp + k[3] * f
            val ecc = when (abs(k[1])) { 1 -> e; 2 -> e * e; else -> 1.0 }
            sum += k[4] * ecc * sin(arg)
        }
        val a1 = (119.75 + 131.849 * t) * DEG
        val a2 = (53.09 + 479264.290 * t) * DEG
        sum += 3958 * sin(a1) + 1962 * sin(lp * DEG - f) + 318 * sin(a2)
        val omega = (125.04 - 1934.136 * t) * DEG
        return norm360(lp + sum / 1e6 - 0.00478 * sin(omega))
    }

    /** Moon minus Sun, 0..360: 0 new, 180 full. */
    fun elongation(jd: Double): Double = norm360(moonLongitude(jd) - sunLongitude(jd))

    /** 0 New, 1 Waxing Crescent, 2 First Quarter, 3 Waxing Gibbous, 4 Full, 5 Waning Gibbous, 6 Last Quarter, 7 Waning Crescent. */
    fun phaseIndex(elong: Double): Int = (floor((elong + 22.5) / 45.0).toInt()) % 8

    /** Illuminated fraction, 0..100. */
    fun illuminationPct(elong: Double): Int = ((1 - cos(elong * DEG)) / 2 * 100).toInt().coerceIn(0, 100)

    data class Lunation(val isFull: Boolean, val jd: Double)

    /** The next New or Full Moon after [jd]. */
    fun nextLunation(jd: Double): Lunation {
        var t0 = jd
        var e0 = elongation(t0)
        while (true) {
            val t1 = t0 + 0.25
            val e1 = elongation(t1)
            if (e0 < 180.0 && e1 >= 180.0) return Lunation(true, refine(t0, t1, 180.0))
            if (e1 < e0) return Lunation(false, refine(t0, t1, 0.0))
            t0 = t1
            e0 = e1
        }
    }

    private fun refine(lo0: Double, hi0: Double, target: Double): Double {
        var lo = lo0
        var hi = hi0
        repeat(30) {
            val mid = (lo + hi) / 2
            if (norm180(elongation(mid) - target) < 0) lo = mid else hi = mid
        }
        return (lo + hi) / 2
    }

    private fun gmst(jd: Double) = norm360(280.46061837 + 360.98564736629 * (jd - 2451545.0))

    /** Sunrise or sunset (upper limb, standard refraction) nearest [jdGuess]; null when the Sun never crosses the horizon. */
    fun sunEvent(jdGuess: Double, lat: Double, lon: Double, rising: Boolean): Double? {
        var jd = jdGuess
        repeat(5) {
            val t = centuries(jd)
            val lam = sunLongitude(jd) * DEG
            val eps = (23.439291 - 0.0130042 * t) * DEG
            val ra = atan2(cos(eps) * sin(lam), cos(lam)) / DEG
            val dec = asin(sin(eps) * sin(lam))
            val cosH0 = (sin(-0.833 * DEG) - sin(lat * DEG) * sin(dec)) / (cos(lat * DEG) * cos(dec))
            if (cosH0 < -1.0 || cosH0 > 1.0) return null
            val h0 = acos(cosH0) / DEG
            val target = if (rising) -h0 else h0
            val h = norm180(gmst(jd) + lon - ra)
            jd += norm180(target - h) / 360.98564736629
        }
        return jd
    }

    /** Chaldean order from Saturn down; planet indices are 0 Sun, 1 Moon, 2 Mars, 3 Mercury, 4 Jupiter, 5 Venus, 6 Saturn. */
    private val CHALDEAN = intArrayOf(6, 4, 2, 0, 5, 3, 1)
    /** Day rulers by java.time DayOfWeek (Monday = 1 .. Sunday = 7), index 0 unused. */
    private val DAY_RULER = intArrayOf(-1, 1, 2, 3, 4, 5, 6, 0)

    data class PlanetaryHour(val lord: Int, val dayRuler: Int, val isDay: Boolean, val number: Int, val endMs: Long)

    /** The planetary hour at [nowMs] for an observer at lat/lon; null in polar day or night. */
    fun planetaryHour(nowMs: Long, lat: Double, lon: Double, zone: ZoneId): PlanetaryHour? {
        val now = jd(nowMs)
        fun events(date: LocalDate): Pair<Double, Double>? {
            val noon = jd(date.atTime(12, 0).atZone(zone).toInstant().toEpochMilli())
            val rise = sunEvent(noon - 0.25, lat, lon, true) ?: return null
            val set = sunEvent(noon + 0.25, lat, lon, false) ?: return null
            return rise to set
        }
        val today = Instant.ofEpochMilli(nowMs).atZone(zone).toLocalDate()
        val (rise, set) = events(today) ?: return null
        // The planetary day runs sunrise to sunrise and is named for the day of its sunrise.
        val (dayDate, start, end, isDay) = when {
            now < rise -> {
                val prevSet = events(today.minusDays(1))?.second ?: return null
                Quad(today.minusDays(1), prevSet, rise, false)
            }
            now < set -> Quad(today, rise, set, true)
            else -> {
                val nextRise = events(today.plusDays(1))?.first ?: return null
                Quad(today, set, nextRise, false)
            }
        }
        val len = (end - start) / 12.0
        val idx = floor((now - start) / len).toInt().coerceIn(0, 11)
        val ruler = DAY_RULER[dayDate.dayOfWeek.value]
        val first = CHALDEAN.indexOf(ruler)
        val lord = CHALDEAN[(first + idx + if (isDay) 0 else 12) % 7]
        return PlanetaryHour(lord, ruler, isDay, idx + 1, epochMs(start + (idx + 1) * len))
    }

    private data class Quad(val date: LocalDate, val start: Double, val end: Double, val isDay: Boolean)
}
