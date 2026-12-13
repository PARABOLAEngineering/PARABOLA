package science.deptoftheunseen.parabola.wear

import java.time.Instant
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class SkyCalcTest {
    private fun ms(iso: String) = Instant.parse(iso).toEpochMilli()
    private fun minutesApart(a: Long, b: Long) = abs(a - b) / 60_000.0

    @Test
    fun sunAndMoonMatchMeeusWorkedExamples() {
        // Meeus example 25.a: 1992 Oct 13 0h TD, apparent longitude 199.90895.
        assertEquals(199.90895, SkyCalc.sunLongitude(2448908.5), 0.01)
        // Meeus example 47.a: 1992 Apr 12 0h TD, apparent longitude 133.16726.
        assertEquals(133.16726, SkyCalc.moonLongitude(2448724.5), 0.05)
    }

    @Test
    fun nextLunationsLandWithinMinutes() {
        // Published times: New Moon 2024-01-11 11:57 UT, Full Moon 2024-01-25 17:54 UT.
        val newMoon = SkyCalc.nextLunation(SkyCalc.jd(ms("2024-01-05T00:00:00Z")))
        assertTrue(!newMoon.isFull)
        assertTrue(minutesApart(SkyCalc.epochMs(newMoon.jd), ms("2024-01-11T11:57:00Z")) < 15)
        val fullMoon = SkyCalc.nextLunation(newMoon.jd + 1)
        assertTrue(fullMoon.isFull)
        assertTrue(minutesApart(SkyCalc.epochMs(fullMoon.jd), ms("2024-01-25T17:54:00Z")) < 15)
        assertEquals(4, SkyCalc.phaseIndex(SkyCalc.elongation(fullMoon.jd)))
        assertEquals(100, SkyCalc.illuminationPct(SkyCalc.elongation(fullMoon.jd)))
    }

    @Test
    fun sunriseAndPlanetaryHourInNewYork() {
        // New York, 2026-06-15: sunrise 05:25 EDT (09:25 UT), sunset 20:30 EDT (00:30 UT).
        val rise = SkyCalc.sunEvent(SkyCalc.jd(ms("2026-06-15T16:00:00Z")) - 0.25, 40.7128, -74.006, true)
        assertNotNull(rise)
        assertTrue(minutesApart(SkyCalc.epochMs(rise!!), ms("2026-06-15T09:25:00Z")) < 4)
        val set = SkyCalc.sunEvent(SkyCalc.jd(ms("2026-06-15T16:00:00Z")) + 0.25, 40.7128, -74.006, false)
        assertTrue(minutesApart(SkyCalc.epochMs(set!!), ms("2026-06-16T00:30:00Z")) < 4)

        val zone = ZoneId.of("America/New_York")
        // 2026-06-15 is a Monday: day of the Moon, first hour the Moon's.
        val first = SkyCalc.planetaryHour(ms("2026-06-15T09:40:00Z"), 40.7128, -74.006, zone)!!
        assertEquals(1, first.dayRuler)
        assertEquals(1, first.lord)
        assertEquals(1, first.number)
        assertTrue(first.isDay)
        // Just before dawn on Tuesday the night still belongs to Monday: 12th night hour.
        val lastNight = SkyCalc.planetaryHour(ms("2026-06-16T09:20:00Z"), 40.7128, -74.006, zone)!!
        assertEquals(1, lastNight.dayRuler)
        assertEquals(12, lastNight.number)
        assertTrue(!lastNight.isDay)
        // Polar day in Tromsø: no planetary hours.
        assertEquals(null, SkyCalc.planetaryHour(ms("2026-06-21T12:00:00Z"), 69.65, 18.96, ZoneId.of("Europe/Oslo")))
    }
}
