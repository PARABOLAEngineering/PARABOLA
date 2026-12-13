package science.deptoftheunseen.parabola.wear

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.wear.watchface.complications.data.ComplicationData
import androidx.wear.watchface.complications.data.ComplicationText
import androidx.wear.watchface.complications.data.ComplicationType
import androidx.wear.watchface.complications.data.LongTextComplicationData
import androidx.wear.watchface.complications.data.PlainComplicationText
import androidx.wear.watchface.complications.data.RangedValueComplicationData
import androidx.wear.watchface.complications.data.ShortTextComplicationData
import androidx.wear.watchface.complications.datasource.ComplicationDataSourceService
import androidx.wear.watchface.complications.datasource.ComplicationRequest

private fun plain(s: String): ComplicationText = PlainComplicationText.Builder(s).build()

private fun openApp(c: Context): PendingIntent =
    PendingIntent.getActivity(
        c, 0, Intent(c, WatchActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

/** Shared plumbing: every complication carries a full spoken description and opens the app. */
abstract class GlanceComplicationService : ComplicationDataSourceService() {
    abstract fun data(g: Glance, type: ComplicationType): ComplicationData?

    override fun onComplicationRequest(request: ComplicationRequest, listener: ComplicationRequestListener) {
        listener.onComplicationData(data(Glance.build(this), request.complicationType))
    }

    override fun getPreviewData(type: ComplicationType): ComplicationData? = data(Glance.build(this), type)
}

/** Moon sign and phase: short "TAU 18°", long "Moon in Taurus, 18° · Waxing Gibbous, 64% lit", or a ring of illumination. */
class MoonComplicationService : GlanceComplicationService() {
    override fun data(g: Glance, type: ComplicationType): ComplicationData? {
        val r = resources
        val abbr = r.getStringArray(R.array.sign_abbr)[g.moonSignIndex]
        val moon = g.lines[0]
        val phase = g.lines[1]
        val spoken = plain("${moon.spoken}. ${phase.spoken}")
        val tap = openApp(this)
        return when (type) {
            ComplicationType.SHORT_TEXT ->
                ShortTextComplicationData.Builder(plain("$abbr ${g.moonDegree}°"), spoken)
                    .setTitle(plain("${g.illumination}%")).setTapAction(tap).build()
            ComplicationType.LONG_TEXT ->
                LongTextComplicationData.Builder(plain(phase.text), spoken)
                    .setTitle(plain(moon.text)).setTapAction(tap).build()
            ComplicationType.RANGED_VALUE ->
                RangedValueComplicationData.Builder(g.illumination.toFloat(), 0f, 100f, spoken)
                    .setText(plain(abbr)).setTapAction(tap).build()
            else -> null
        }
    }
}

/** Current planetary hour: short "Venus" over its end time, long "Venus hour · until 11:20 · Sun day". */
class HourComplicationService : GlanceComplicationService() {
    override fun data(g: Glance, type: ComplicationType): ComplicationData? {
        val line = g.lines[2]
        val spoken = plain("${line.label}: ${line.spoken}")
        val tap = openApp(this)
        val hour = g.hour
        return when (type) {
            ComplicationType.SHORT_TEXT -> {
                val name = hour?.let { resources.getStringArray(R.array.planet_names)[it.lord] } ?: "—"
                ShortTextComplicationData.Builder(plain(name), spoken)
                    .apply { g.hourEndLabel?.let { setTitle(plain(it)) } }
                    .setTapAction(tap).build()
            }
            ComplicationType.LONG_TEXT ->
                LongTextComplicationData.Builder(plain(line.text), spoken)
                    .setTitle(plain(line.label)).setTapAction(tap).build()
            else -> null
        }
    }
}
