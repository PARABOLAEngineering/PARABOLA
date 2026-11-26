package org.deptoftheunseen.PARABOLA

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

data class WidgetSnapshotDisplay(
    val widgetId: String,
    val title: String,
    val subtitle: String,
    val headline: String,
    val secondaryLine: String,
    val tertiaryLine: String,
    val statusBadge: String,
    val deepLinkUri: String,
    val row1Label: String,
    val row1Value: String,
    val row2Label: String,
    val row2Value: String,
    val row3Label: String,
    val row3Value: String,
)

object ParabolaWidgetStore {
    private const val PREFS_NAME = "parabola_widget_timeline_v1"
    private const val KEY_PAYLOAD_JSON = "timeline_json"
    private const val ALARM_REQ_CODE = 84201

    fun saveTimelineJson(context: Context, payloadJson: String) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_PAYLOAD_JSON, payloadJson)
            .apply()
        refreshAllWidgets(context)
        scheduleNextWindowAlarm(context)
    }

    fun refreshAllWidgets(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val classes = listOf(
            ParabolaSmallWidgetProvider::class.java,
            ParabolaMediumWidgetProvider::class.java,
            ParabolaLargeWidgetProvider::class.java,
        )
        for (cls in classes) {
            val cn = ComponentName(context, cls)
            val ids = manager.getAppWidgetIds(cn)
            if (ids != null && ids.isNotEmpty()) {
                val updateIntent = Intent(context, cls).apply {
                    action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                }
                context.sendBroadcast(updateIntent)
            }
        }
    }

    fun scheduleNextWindowAlarm(context: Context) {
        val alarm = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val intent = Intent(context, ParabolaWidgetAlarmReceiver::class.java).apply {
            action = "org.deptoftheunseen.PARABOLA.ACTION_REFRESH_WIDGETS"
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pi = PendingIntent.getBroadcast(context, ALARM_REQ_CODE, intent, flags)
        val triggerAt = System.currentTimeMillis() + 15L * 60L * 1000L
        // Use inexact window (no SCHEDULE_EXACT_ALARM permission required)
        alarm.setWindow(AlarmManager.RTC, triggerAt, 5L * 60L * 1000L, pi)
    }

    fun resolveDisplay(context: Context): WidgetSnapshotDisplay {
        val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_PAYLOAD_JSON, null)
        if (raw.isNullOrBlank()) {
            return defaultDisplay()
        }
        return try {
            val root = JSONObject(raw)
            val bundles = root.optJSONArray("widgets") ?: JSONArray()
            if (bundles.length() == 0) return defaultDisplay()
            val firstBundle = bundles.getJSONObject(0)
            val entries = firstBundle.optJSONArray("entries") ?: JSONArray()
            if (entries.length() == 0) return defaultDisplay()

            // Pick closest active entry at or just before current JD UT
            val nowJd = (System.currentTimeMillis().toDouble() / 86400000.0) + 2440587.5
            var bestObj = entries.getJSONObject(0)
            for (i in 0 until entries.length()) {
                val cand = entries.getJSONObject(i)
                val evJd = cand.optDouble("evaluatedJdUt", 0.0)
                if (evJd <= nowJd) {
                    bestObj = cand
                }
            }
            val rows = bestObj.optJSONArray("rows") ?: JSONArray()
            val r1 = rows.optJSONObject(0)
            val r2 = rows.optJSONObject(1)
            val r3 = rows.optJSONObject(2)
            WidgetSnapshotDisplay(
                widgetId = bestObj.optString("widgetId", "daily_sky_pulse"),
                title = bestObj.optString("title", "PARABOLA"),
                subtitle = bestObj.optString("subtitle", "Offline Ephemeris"),
                headline = bestObj.optString("headline", "Open PARABOLA"),
                secondaryLine = bestObj.optString("secondaryLine", ""),
                tertiaryLine = bestObj.optString("tertiaryLine", ""),
                statusBadge = bestObj.optString("statusBadge", "Live"),
                deepLinkUri = bestObj.optString("deepLinkUri", "parabola://v1/widget/daily_sky_pulse"),
                row1Label = r1?.optString("label", "") ?: "",
                row1Value = r1?.optString("value", "") ?: "",
                row2Label = r2?.optString("label", "") ?: "",
                row2Value = r2?.optString("value", "") ?: "",
                row3Label = r3?.optString("label", "") ?: "",
                row3Value = r3?.optString("value", "") ?: "",
            )
        } catch (_: Throwable) {
            defaultDisplay()
        }
    }

    private fun defaultDisplay() = WidgetSnapshotDisplay(
        widgetId = "daily_sky_pulse",
        title = "PARABOLA Sky",
        subtitle = "FOSS Observatory · Offline",
        headline = "Open PARABOLA Widget Studio",
        secondaryLine = "Sync Daily Panchanga, Muhurta, Time Lords & Custom Slots",
        tertiaryLine = "",
        statusBadge = "Ready",
        deepLinkUri = "parabola://v1/widget/daily_sky_pulse",
        row1Label = "Panchanga",
        row1Value = "Open to sync",
        row2Label = "Sky",
        row2Value = "Tap to load",
        row3Label = "Privacy",
        row3Value = "FOSS Local Vault",
    )

    fun launchPendingIntent(context: Context, deepLinkUri: String): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse(deepLinkUri)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getActivity(context, deepLinkUri.hashCode(), intent, flags)
    }
}

class ParabolaWidgetAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        ParabolaWidgetStore.refreshAllWidgets(context)
        ParabolaWidgetStore.scheduleNextWindowAlarm(context)
    }
}

open class BaseParabolaWidgetProvider(private val layoutResId: Int) : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val d = ParabolaWidgetStore.resolveDisplay(context)
        val pi = ParabolaWidgetStore.launchPendingIntent(context, d.deepLinkUri)
        for (appWidgetId in appWidgetIds) {
            val rv = RemoteViews(context.packageName, layoutResId)
            rv.setOnClickPendingIntent(R.id.widget_root, pi)
            rv.setTextViewText(R.id.widget_title, d.title)
            rv.setTextViewText(R.id.widget_badge, d.statusBadge)
            rv.setTextViewText(R.id.widget_headline, d.headline)
            rv.setTextViewText(R.id.widget_secondary, d.secondaryLine)
            if (layoutResId != R.layout.parabola_widget_small) {
                rv.setTextViewText(R.id.widget_subtitle, d.subtitle)
                rv.setTextViewText(
                    R.id.widget_row1,
                    if (d.row1Label.isNotEmpty()) "${d.row1Label}: ${d.row1Value}" else "",
                )
                rv.setTextViewText(
                    R.id.widget_row2,
                    if (d.row2Label.isNotEmpty()) "${d.row2Label}: ${d.row2Value}" else "",
                )
            }
            if (layoutResId == R.layout.parabola_widget_large) {
                rv.setTextViewText(
                    R.id.widget_row3,
                    if (d.row3Label.isNotEmpty()) "${d.row3Label}: ${d.row3Value}" else "",
                )
            }
            appWidgetManager.updateAppWidget(appWidgetId, rv)
        }
    }
}

class ParabolaSmallWidgetProvider : BaseParabolaWidgetProvider(R.layout.parabola_widget_small)
class ParabolaMediumWidgetProvider : BaseParabolaWidgetProvider(R.layout.parabola_widget_medium)
class ParabolaLargeWidgetProvider : BaseParabolaWidgetProvider(R.layout.parabola_widget_large)
