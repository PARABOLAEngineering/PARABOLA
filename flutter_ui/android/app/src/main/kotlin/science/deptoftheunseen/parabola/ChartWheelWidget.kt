package science.deptoftheunseen.parabola

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Bundle
import android.system.Os
import android.util.Base64
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.sqrt

/** Timing and size rules for the chart-wheel widget; pure, so `ChartWheelLogicTest` covers them. */
object ChartWheelLogic {
    /** Battery floor between redraws, whatever the core asks for. */
    const val MIN_TICK_MS = 5L * 60_000L
    const val MAX_TICK_MS = 6L * 3_600_000L
    const val MIN_PX = 120
    const val MAX_PX = 720

    fun jdToMs(jd: Double): Long = ((jd - 2440587.5) * 86_400_000.0).toLong()

    /** The next redraw: the earliest `next_change_jd` of all wheels, clamped; null when all are static. */
    fun nextTickMs(nextChangeJds: List<Double?>, nowMs: Long): Long? {
        val earliest = nextChangeJds.filterNotNull().minOrNull() ?: return null
        return jdToMs(earliest).coerceIn(nowMs + MIN_TICK_MS, nowMs + MAX_TICK_MS)
    }

    /**
     * Wheel side in px for a widget of [widthDp] x [heightDp]. Two bitmaps (light + dark) must fit
     * RemoteViews' bitmap budget of 1.5 x screen area x 4 bytes, hence the screen cap.
     */
    fun sidePx(widthDp: Int, heightDp: Int, density: Float, screenW: Int, screenH: Int): Int {
        val dp = if (widthDp > 0 && heightDp > 0) minOf(widthDp, heightDp) else 250
        val screenCap = sqrt(0.7 * screenW * screenH).toInt().takeIf { it > 0 } ?: MAX_PX
        return (dp * density).toInt().coerceIn(MIN_PX, minOf(MAX_PX, maxOf(MIN_PX, screenCap)))
    }

    /** Where a tap goes: the chart in its case, or Here & Now for the sky. */
    fun deepLink(cfg: JSONObject): String {
        val case = cfg.optString("case_id", "").trim()
        if (case.isEmpty() || cfg.optBoolean("now_sky", false)) return "parabola://v1/open?feature=here_and_now"
        val chart = cfg.optString("chart_id", "").trim()
        val enc = { s: String -> java.net.URLEncoder.encode(s, "UTF-8").replace("+", "%20") }
        return if (chart.isEmpty()) "parabola://v1/case/${enc(case)}" else "parabola://v1/cases/${enc(case)}/charts/${enc(chart)}"
    }
}

/** The Rust core, called without Flutter through `Java_..._ChartWheelNative_dispatch` (src/ffi.rs). */
object ChartWheelNative {
    private val loaded: Boolean by lazy {
        try {
            System.loadLibrary("parabola")
            true
        } catch (_: Throwable) {
            false
        }
    }

    @JvmStatic
    private external fun dispatch(request: ByteArray): ByteArray?

    /** `RenderChartWheelPng` → the frame object, or null when the core is unavailable or fails. */
    fun render(context: Context, request: JSONObject): JSONObject? {
        if (!loaded) return null
        // Cold process only: when MainActivity already set the env, setenv could race Rust readers.
        if (Os.getenv("PARABOLA_VAULT_DIR") == null) ParabolaNativeEnv.configure(context)
        return try {
            val cmd = JSONObject().put("RenderChartWheelPng", request).toString().toByteArray(Charsets.UTF_8)
            val out = dispatch(cmd) ?: return null
            JSONObject(String(out, Charsets.UTF_8)).optJSONObject("ChartWheelRendered")?.optJSONObject("frame")
        } catch (_: Throwable) {
            null
        }
    }
}

/** Environment the Rust core reads (vault, ephemeris blob, asteroid catalogue); shared with MainActivity. */
object ParabolaNativeEnv {
    fun configure(context: Context) {
        val ctx = context.applicationContext
        configureEphemerisBlobEnv(ctx)
        configureAsteroidCatalogEnv(ctx)
        try {
            val vaultDir = File(ctx.filesDir, "PARABOLA_VAULT")
            File(vaultDir, "cases").mkdirs()
            Os.setenv("PARABOLA_VAULT_DIR", vaultDir.absolutePath, true)
            Os.setenv("HOME", ctx.filesDir.absolutePath, true)
        } catch (_: Throwable) {
        }
    }

    /// Downloaded data (the MPCORB asteroid catalogue) lives in no-backup storage; a debug
    /// APK's bundled copy is memory-mapped straight from the APK when nothing is downloaded.
    private fun configureAsteroidCatalogEnv(ctx: Context) {
        try {
            val dlcDir = File(ctx.noBackupFilesDir, "dlc").apply { mkdirs() }
            Os.setenv("PARABOLA_DLC_DIR", dlcDir.absolutePath, true)
            if (File(dlcDir, "mpcorb.bin").isFile) return
            ctx.assets.openFd("mpcorb.ephe").use { afd ->
                Os.setenv("PARABOLA_MPCORB_PATH", ctx.applicationInfo.sourceDir, true)
                Os.setenv("PARABOLA_MPCORB_OFFSET", afd.startOffset.toString(), true)
                Os.setenv("PARABOLA_MPCORB_LEN", afd.length.toString(), true)
            }
        } catch (_: Throwable) {
            // Release APKs do not bundle it; the in-app download installs into PARABOLA_DLC_DIR.
        }
    }

    private fun configureEphemerisBlobEnv(ctx: Context) {
        try {
            val extFile = File(ctx.noBackupFilesDir, "ephe/ephe_blob.bin")
            if (extFile.isFile && extFile.length() >= 56L) {
                Os.setenv("PARABOLA_EPHE_BLOB_PATH", extFile.absolutePath, true)
                Os.unsetenv("PARABOLA_EPHE_BLOB_OFFSET")
                Os.unsetenv("PARABOLA_EPHE_BLOB_LEN")
                return
            }
            ctx.assets.openFd("ephe_blob.ephe").use { afd ->
                Os.setenv("PARABOLA_EPHE_BLOB_PATH", ctx.applicationInfo.sourceDir, true)
                Os.setenv("PARABOLA_EPHE_BLOB_OFFSET", afd.startOffset.toString(), true)
                Os.setenv("PARABOLA_EPHE_BLOB_LEN", afd.length.toString(), true)
            }
        } catch (_: Throwable) {
            // Asset ephe_blob.ephe may be absent in unit/trimmed dev APKs; Rust falls back safely.
        }
    }
}

/**
 * The chart-wheel home-screen widget. Every update renders the wheel on demand through JNI at the
 * widget's pixel size, in light and dark (the layout-night variant shows the dark one), then
 * schedules the next redraw at the core's `next_change_jd` with an inexact, non-wakeup alarm:
 * the wheel is current whenever the screen is on, and costs nothing while it is off.
 */
object ChartWheelWidget {
    const val ACTION_TICK = "science.deptoftheunseen.parabola.ACTION_CHART_WHEEL_TICK"
    private const val PREFS = "parabola_chart_wheel_v1"
    private const val KEY_CONFIG = "config"
    private const val ALARM_REQ_CODE = 84202
    private const val CONFIGURE_LINK = "parabola://v1/wheel-widget"

    // One render at a time; a burst of triggers queues instead of racing.
    private val worker = Executors.newSingleThreadExecutor()

    fun loadConfig(context: Context): String =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY_CONFIG, null) ?: "{}"

    fun saveConfig(context: Context, json: String) {
        JSONObject(json) // reject malformed input before storing it
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY_CONFIG, json).apply()
        updateAll(context)
    }

    /** Redraws every placed wheel off the main thread; [done] runs afterwards (a goAsync finish). */
    fun updateAll(context: Context, done: (() -> Unit)? = null) {
        val ctx = context.applicationContext
        worker.execute {
            try {
                renderAll(ctx)
            } finally {
                done?.invoke()
            }
        }
    }

    private fun renderAll(ctx: Context) {
        val mgr = AppWidgetManager.getInstance(ctx)
        val ids = mgr.getAppWidgetIds(ComponentName(ctx, ParabolaChartWheelWidgetProvider::class.java))
        if (ids == null || ids.isEmpty()) {
            cancelTick(ctx)
            return
        }
        val cfg = try { JSONObject(loadConfig(ctx)) } catch (_: Throwable) { JSONObject() }
        val res = ctx.resources
        val lang = res.configuration.locales[0].language.takeIf { it == "es" } ?: "en"
        val dm = res.displayMetrics
        val nextChanges = mutableListOf<Double?>()
        for (id in ids) {
            val o: Bundle = mgr.getAppWidgetOptions(id)
            val side = ChartWheelLogic.sidePx(
                o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH),
                o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT),
                dm.density, dm.widthPixels, dm.heightPixels,
            )
            val req = JSONObject(cfg.toString()).put("size", side).put("lang", lang)
            val light = ChartWheelNative.render(ctx, JSONObject(req.toString()).put("theme", "cupertino_light"))
            val dark = ChartWheelNative.render(ctx, JSONObject(req.toString()).put("theme", "cupertino_dark"))
            mgr.updateAppWidget(id, views(ctx, cfg, light, dark))
            val frame = light ?: dark
            if (frame != null && !frame.isNull("next_change_jd")) nextChanges += frame.optDouble("next_change_jd")
        }
        val at = ChartWheelLogic.nextTickMs(nextChanges, System.currentTimeMillis())
        if (at == null) cancelTick(ctx) else scheduleTick(ctx, at)
    }

    private fun views(ctx: Context, cfg: JSONObject, light: JSONObject?, dark: JSONObject?): RemoteViews {
        val rv = RemoteViews(ctx.packageName, R.layout.parabola_chart_wheel_widget)
        val frame = light ?: dark
        val lightBmp = light?.let(::decode)
        val darkBmp = dark?.let(::decode) ?: lightBmp
        val ok = frame != null && (lightBmp ?: darkBmp) != null
        if (ok) {
            rv.setImageViewBitmap(R.id.wheel_light, lightBmp ?: darkBmp)
            rv.setImageViewBitmap(R.id.wheel_dark, darkBmp)
        }
        rv.setViewVisibility(R.id.wheel_placeholder, if (ok) View.GONE else View.VISIBLE)
        // One focusable, clickable element whose label is the core's spoken description.
        rv.setContentDescription(
            android.R.id.background,
            if (ok) frame!!.optString("summary") else ctx.getString(R.string.chart_wheel_widget_placeholder),
        )
        val link = if (ok) ChartWheelLogic.deepLink(cfg) else CONFIGURE_LINK
        rv.setOnClickPendingIntent(android.R.id.background, ParabolaWidgetStore.launchPendingIntent(ctx, link))
        return rv
    }

    private fun decode(frame: JSONObject) = try {
        val png = Base64.decode(frame.optString("png_base64"), Base64.DEFAULT)
        BitmapFactory.decodeByteArray(png, 0, png.size)
    } catch (_: Throwable) {
        null
    }

    private fun tickIntent(ctx: Context): PendingIntent {
        val intent = Intent(ctx, ParabolaWidgetAlarmReceiver::class.java).apply { action = ACTION_TICK }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getBroadcast(ctx, ALARM_REQ_CODE, intent, flags)
    }

    private fun scheduleTick(ctx: Context, atMs: Long) {
        val alarm = ctx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        // RTC (non-wakeup) + inexact window: no exact-alarm permission, never wakes the device;
        // a tick that falls due while the screen is off is delivered when it next wakes.
        alarm.setWindow(AlarmManager.RTC, atMs, ChartWheelLogic.MIN_TICK_MS, tickIntent(ctx))
    }

    private fun cancelTick(ctx: Context) {
        (ctx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager)?.cancel(tickIntent(ctx))
    }
}

class ParabolaChartWheelWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            // Clock, zone or language changed, or alarms were dropped (reboot, app update).
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_LOCALE_CHANGED,
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
            -> redraw(context)
            else -> super.onReceive(context, intent)
        }
    }

    // Any widget's update redraws all of them, so they share one alarm.
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) =
        redraw(context)

    // Resized: render again at the new pixel size.
    override fun onAppWidgetOptionsChanged(context: Context, m: AppWidgetManager, id: Int, newOptions: Bundle) =
        redraw(context)

    // The last one removed: the redraw finds no widgets and cancels the alarm.
    override fun onDeleted(context: Context, appWidgetIds: IntArray) = redraw(context)

    private fun redraw(context: Context) {
        // goAsync keeps the receiver alive (up to ~10 s) while the worker renders.
        val pending = goAsync()
        ChartWheelWidget.updateAll(context) { pending.finish() }
    }
}
