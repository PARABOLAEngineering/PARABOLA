package science.deptoftheunseen.parabola

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

/** One label/value tile on a widget (a `WidgetRow` from the core's widget snapshot). */
data class WidgetTile(
    val glyph: String,
    val label: String,
    val value: String,
    val tone: String,
)

data class WidgetSnapshotDisplay(
    val widgetId: String,
    val title: String,
    val subtitle: String,
    val headline: String,
    val secondaryLine: String,
    val tertiaryLine: String,
    val statusBadge: String,
    val deepLinkUri: String,
    val tiles: List<WidgetTile>,
    val progressFraction: Double?,
    val accentColor: Int?,
    val cautionStatus: Boolean,
    val footer: String,
    val timeLabel: String,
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
        WatchSync.push(context, payloadJson)
    }

    private const val WALLPAPER_FILE = "widget_wallpaper.png"

    /** Stores (or with null, clears) the wallpaper the app chose for its widgets. */
    fun saveWallpaper(context: Context, png: ByteArray?) {
        val f = java.io.File(context.filesDir, WALLPAPER_FILE)
        if (png == null || png.isEmpty()) f.delete() else f.writeBytes(png)
        refreshAllWidgets(context)
    }

    /** The stored wallpaper, decoded small enough for RemoteViews' bitmap limit. */
    fun loadWallpaper(context: Context): android.graphics.Bitmap? {
        val f = java.io.File(context.filesDir, WALLPAPER_FILE)
        if (!f.exists()) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.path, bounds)
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= 600) sample *= 2
        return BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = sample })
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
            action = "science.deptoftheunseen.parabola.ACTION_REFRESH_WIDGETS"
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
            displayFromSnapshot(bestObj)
        } catch (_: Throwable) {
            defaultDisplay()
        }
    }

    private fun displayFromSnapshot(o: JSONObject): WidgetSnapshotDisplay {
        val rows = o.optJSONArray("rows") ?: JSONArray()
        val tiles = (0 until minOf(rows.length(), 6)).mapNotNull { i ->
            val r = rows.optJSONObject(i) ?: return@mapNotNull null
            val label = r.optString("label", "")
            val value = r.optString("value", "")
            if (label.isBlank() && value.isBlank()) return@mapNotNull null
            WidgetTile(
                glyph = r.optString("glyph", ""),
                label = label,
                value = value,
                tone = r.optString("tone", "neutral"),
            )
        }
        val progress = if (o.has("progressFraction") && !o.isNull("progressFraction")) {
            o.optDouble("progressFraction").takeIf { !it.isNaN() }?.coerceIn(0.0, 1.0)
        } else {
            null
        }
        val prov = o.optJSONObject("provenance")
        val footer = if (prov != null && prov.has("zodiac")) {
            listOf(
                prov.optString("zodiac"),
                prov.optString("houseSystem", ""),
                prov.optString("sect", ""),
            ).filter { it.isNotBlank() }.joinToString(" · ")
        } else {
            ""
        }
        return WidgetSnapshotDisplay(
            widgetId = o.optString("widgetId", "daily_sky_pulse"),
            title = o.optString("title", "PARABOLA"),
            subtitle = o.optString("subtitle", ""),
            headline = o.optString("headline", "Open PARABOLA"),
            secondaryLine = o.optString("secondaryLine", ""),
            tertiaryLine = o.optString("tertiaryLine", ""),
            statusBadge = o.optString("statusBadge", "Live"),
            deepLinkUri = o.optString("deepLinkUri", "parabola://v1/widget/daily_sky_pulse"),
            tiles = tiles,
            progressFraction = progress,
            accentColor = parseHex(o.optString("accentHex", "")),
            cautionStatus = o.optBoolean("vaultLockedRedacted", false) ||
                o.optBoolean("requiresLocationHint", false),
            footer = footer,
            timeLabel = o.optString("localTimeLabel", ""),
        )
    }

    /** Parses `#RRGGBB` / `#AARRGGBB`; null when absent or malformed. */
    private fun parseHex(raw: String): Int? {
        val s = raw.trim().removePrefix("#")
        return try {
            when (s.length) {
                6 -> Color.parseColor("#FF$s")
                8 -> Color.parseColor("#$s")
                else -> null
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun defaultDisplay() = WidgetSnapshotDisplay(
        widgetId = "daily_sky_pulse",
        title = "PARABOLA Sky",
        subtitle = "Offline ephemeris · private vault",
        headline = "Open PARABOLA to light up this sky",
        secondaryLine = "Panchanga, muhurta, time lords & custom slots",
        tertiaryLine = "",
        statusBadge = "Ready",
        deepLinkUri = "parabola://v1/widget/daily_sky_pulse",
        tiles = listOf(
            WidgetTile("☉", "Sun", "Tap to sync", "gold"),
            WidgetTile("☽", "Moon", "Tap to sync", "accent"),
            WidgetTile("◐", "Panchanga", "Tap to sync", "neutral"),
        ),
        progressFraction = null,
        accentColor = null,
        cautionStatus = false,
        footer = "FOSS · computed on device",
        timeLabel = "",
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
        if (intent?.action == ChartWheelWidget.ACTION_TICK) {
            val pending = goAsync()
            ChartWheelWidget.updateAll(context) { pending.finish() }
            return
        }
        ParabolaWidgetStore.refreshAllWidgets(context)
        ParabolaWidgetStore.scheduleNextWindowAlarm(context)
    }
}

/** Palette shared with res/values/widget_colors.xml (kept as ints: Context colour lookup needs API 23). */
private object WidgetPalette {
    const val GOLD = 0xFFF3C66C.toInt()
    const val MUTED = 0xFFAEB5C6.toInt()
    const val GOOD = 0xFF32D74B.toInt()
    const val CAUTION = 0xFFFF9F0A.toInt()

    // Lightest widget background (the gold glow corner) has luminance ~0.052, so text
    // needs luminance >= 0.41 for 4.5:1. Darker accent colours from data fall back to gold.
    const val MIN_TEXT_LUMINANCE = 0.41f
}

private val TILE_IDS = intArrayOf(
    R.id.widget_tile1, R.id.widget_tile2, R.id.widget_tile3,
    R.id.widget_tile4, R.id.widget_tile5, R.id.widget_tile6,
)
private val TILE_LABEL_IDS = intArrayOf(
    R.id.widget_tile1_label, R.id.widget_tile2_label, R.id.widget_tile3_label,
    R.id.widget_tile4_label, R.id.widget_tile5_label, R.id.widget_tile6_label,
)
private val TILE_VALUE_IDS = intArrayOf(
    R.id.widget_tile1_value, R.id.widget_tile2_value, R.id.widget_tile3_value,
    R.id.widget_tile4_value, R.id.widget_tile5_value, R.id.widget_tile6_value,
)

/** Widget size family; decides which optional views a layout has. */
enum class WidgetFamily(val layoutResId: Int, val maxTiles: Int) {
    SMALL(R.layout.parabola_widget_small, 0),
    MEDIUM(R.layout.parabola_widget_medium, 3),
    LARGE(R.layout.parabola_widget_large, 6),
}

open class BaseParabolaWidgetProvider(private val family: WidgetFamily) : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val d = ParabolaWidgetStore.resolveDisplay(context)
        val pi = ParabolaWidgetStore.launchPendingIntent(context, d.deepLinkUri)
        for (appWidgetId in appWidgetIds) {
            appWidgetManager.updateAppWidget(appWidgetId, render(context, d, pi))
        }
    }

    private fun render(context: Context, d: WidgetSnapshotDisplay, pi: PendingIntent): RemoteViews {
        val rv = RemoteViews(context.packageName, family.layoutResId)
        val accent = d.accentColor?.takeIf { Color.luminance(it) >= WidgetPalette.MIN_TEXT_LUMINANCE }
            ?: WidgetPalette.GOLD
        // At large system font sizes (up to 200%) the lower lines would be clipped by the
        // fixed widget box, so the least essential ones are dropped; the spoken summary
        // set below still carries all of them.
        val fontScale = context.resources.configuration.fontScale
        val bigText = fontScale >= 1.3f
        val hugeText = fontScale >= 1.6f

        rv.setOnClickPendingIntent(android.R.id.background, pi)
        // One focusable, clickable summary in plain words (no glyphs) for TalkBack and Switch Access.
        rv.setContentDescription(android.R.id.background, spokenSummary(context, d))
        val wallpaper = ParabolaWidgetStore.loadWallpaper(context)
        if (wallpaper != null) rv.setImageViewBitmap(R.id.widget_wallpaper, wallpaper)
        rv.setViewVisibility(R.id.widget_wallpaper, visibleIf(wallpaper != null))
        rv.setViewVisibility(R.id.widget_wallpaper_scrim, visibleIf(wallpaper != null))
        rv.setTextViewText(R.id.widget_title, d.title)
        rv.setTextColor(R.id.widget_title, accent)
        rv.setInt(R.id.widget_mark, "setColorFilter", accent)

        rv.setTextViewText(R.id.widget_badge, d.statusBadge)
        rv.setViewVisibility(R.id.widget_badge, visibleIf(d.statusBadge.isNotBlank()))
        if (d.cautionStatus) {
            rv.setInt(R.id.widget_badge, "setBackgroundResource", R.drawable.widget_pill_caution)
            rv.setTextColor(R.id.widget_badge, WidgetPalette.CAUTION)
        } else {
            rv.setInt(R.id.widget_badge, "setBackgroundResource", R.drawable.widget_pill_good)
            rv.setTextColor(R.id.widget_badge, WidgetPalette.GOOD)
        }

        rv.setTextViewText(R.id.widget_headline, d.headline)
        setOptionalText(rv, R.id.widget_secondary, d.secondaryLine, show = !(hugeText && family == WidgetFamily.SMALL))
        if (family != WidgetFamily.SMALL) {
            rv.setTextColor(R.id.widget_secondary, accent)
            setOptionalText(rv, R.id.widget_subtitle, d.subtitle, show = !bigText)
        }
        if (family == WidgetFamily.LARGE) {
            setOptionalText(rv, R.id.widget_tertiary, d.tertiaryLine, show = !bigText)
            setOptionalText(rv, R.id.widget_footer, d.footer, show = !hugeText)
            setOptionalText(rv, R.id.widget_time, d.timeLabel, show = !hugeText)
        }

        val p = d.progressFraction
        if (p != null) {
            rv.setProgressBar(R.id.widget_progress, 1000, (p * 1000).toInt(), false)
            rv.setViewVisibility(R.id.widget_progress, View.VISIBLE)
        } else {
            rv.setViewVisibility(R.id.widget_progress, View.GONE)
        }

        if (family.maxTiles > 0) {
            renderTiles(rv, d.tiles.take(family.maxTiles), accent, hugeText)
        }
        return rv
    }

    private fun renderTiles(
        rv: RemoteViews,
        tiles: List<WidgetTile>,
        accent: Int,
        hugeText: Boolean,
    ) {
        for (i in 0 until family.maxTiles) {
            val tileId = TILE_IDS[i]
            val tile = tiles.getOrNull(i)
            if (tile == null) {
                // Keep the grid even: an empty slot stays in place but invisible.
                rv.setViewVisibility(tileId, View.INVISIBLE)
                continue
            }
            rv.setViewVisibility(tileId, View.VISIBLE)
            val labelId = TILE_LABEL_IDS[i]
            val valueId = TILE_VALUE_IDS[i]
            val label = if (tile.glyph.isNotBlank()) "${tile.glyph}  ${tile.label}" else tile.label
            rv.setTextViewText(labelId, label)
            rv.setTextColor(labelId, toneColor(tile.tone, accent))
            rv.setTextViewText(valueId, tile.value)
        }
        // Hide whole rows that have no content at all.
        rv.setViewVisibility(R.id.widget_tiles_a, visibleIf(tiles.isNotEmpty() && !(hugeText && family == WidgetFamily.MEDIUM)))
        if (family == WidgetFamily.LARGE) {
            rv.setViewVisibility(R.id.widget_tiles_b, visibleIf(tiles.size > 3 && !hugeText))
        }
    }

    private fun toneColor(tone: String, accent: Int): Int = when (tone) {
        "gold" -> WidgetPalette.GOLD
        "good" -> WidgetPalette.GOOD
        "caution" -> WidgetPalette.CAUTION
        "accent" -> accent
        else -> WidgetPalette.MUTED
    }

    private fun setOptionalText(rv: RemoteViews, id: Int, text: String, show: Boolean = true) {
        rv.setTextViewText(id, text)
        rv.setViewVisibility(id, visibleIf(show && text.isNotBlank()))
    }

    /** Everything this widget size shows, as sentences a screen reader speaks naturally. */
    private fun spokenSummary(context: Context, d: WidgetSnapshotDisplay): String {
        val res = context.resources
        val lines = mutableListOf(d.title, d.statusBadge)
        if (family != WidgetFamily.SMALL) lines += d.subtitle
        lines += listOf(d.headline, d.secondaryLine)
        if (family == WidgetFamily.LARGE) lines += d.tertiaryLine
        val parts = lines.map { SpokenText.speak(res, it) } +
            d.tiles.take(family.maxTiles).map { SpokenText.labelled(res, it.label, it.value) } +
            if (family == WidgetFamily.LARGE) listOf(d.footer, d.timeLabel).map { SpokenText.speak(res, it) } else emptyList()
        return parts.map { it.trimEnd('.', ' ') }.filter { it.isNotBlank() }.joinToString(". ")
    }

    private fun visibleIf(cond: Boolean) = if (cond) View.VISIBLE else View.GONE
}

class ParabolaSmallWidgetProvider : BaseParabolaWidgetProvider(WidgetFamily.SMALL)
class ParabolaMediumWidgetProvider : BaseParabolaWidgetProvider(WidgetFamily.MEDIUM)
class ParabolaLargeWidgetProvider : BaseParabolaWidgetProvider(WidgetFamily.LARGE)
