package science.deptoftheunseen.parabola

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ChartWheelLogicTest {
    private val now = 1_765_000_000_000L
    private fun jdAt(ms: Long) = ms / 86_400_000.0 + 2440587.5

    @Test
    fun nextTickTakesEarliestChangeWithinBatteryClamps() {
        val in40 = now + 40 * 60_000L
        val in90 = now + 90 * 60_000L
        // Earliest of two wheels; JD round trip within a few ms.
        val at = ChartWheelLogic.nextTickMs(listOf(jdAt(in90), null, jdAt(in40)), now)!!
        assertEquals(in40.toDouble(), at.toDouble(), 5.0)
        // A 1-minute change is held to the 5-minute floor, a 2-day one to the 6-hour ceiling.
        assertEquals(now + ChartWheelLogic.MIN_TICK_MS, ChartWheelLogic.nextTickMs(listOf(jdAt(now + 60_000L)), now))
        assertEquals(now + ChartWheelLogic.MAX_TICK_MS, ChartWheelLogic.nextTickMs(listOf(jdAt(now + 2 * 86_400_000L)), now))
        // Past changes (the phone slept through them) redraw at the floor, not in a loop.
        assertEquals(now + ChartWheelLogic.MIN_TICK_MS, ChartWheelLogic.nextTickMs(listOf(jdAt(now - 3_600_000L)), now))
        // Static natal wheels need no alarm.
        assertNull(ChartWheelLogic.nextTickMs(listOf(null, null), now))
        assertNull(ChartWheelLogic.nextTickMs(emptyList(), now))
    }

    @Test
    fun sideFitsSmallerEdgeAndBitmapBudget() {
        // 4x4 widget ~ 300 x 340 dp at 2.75x -> 825 px, capped at 720.
        assertEquals(720, ChartWheelLogic.sidePx(300, 340, 2.75f, 1080, 2400))
        // 2x2 at 2x -> smaller edge 150 dp = 300 px.
        assertEquals(300, ChartWheelLogic.sidePx(180, 150, 2f, 1080, 2400))
        // Unknown options fall back to 250 dp; tiny sizes floor at 120.
        assertEquals(500, ChartWheelLogic.sidePx(0, 0, 2f, 1080, 2400))
        assertEquals(120, ChartWheelLogic.sidePx(40, 40, 1f, 1080, 2400))
        // A small old screen (480 x 800) caps two ARGB bitmaps under 1.5 x its area.
        val side = ChartWheelLogic.sidePx(400, 400, 1.5f, 480, 800)
        assert(2L * side * side * 4 <= (1.5 * 480 * 800 * 4).toLong()) { "side $side" }
    }

    @Test
    fun deepLinkOpensChartOrHereAndNow() {
        assertEquals("parabola://v1/open?feature=here_and_now", ChartWheelLogic.deepLink(JSONObject()))
        assertEquals(
            "parabola://v1/open?feature=here_and_now",
            ChartWheelLogic.deepLink(JSONObject().put("case_id", "c1").put("now_sky", true)),
        )
        assertEquals("parabola://v1/case/c%201", ChartWheelLogic.deepLink(JSONObject().put("case_id", "c 1")))
        assertEquals(
            "parabola://v1/cases/c1/charts/natal_1",
            ChartWheelLogic.deepLink(JSONObject().put("case_id", "c1").put("chart_id", "natal_1")),
        )
    }
}
