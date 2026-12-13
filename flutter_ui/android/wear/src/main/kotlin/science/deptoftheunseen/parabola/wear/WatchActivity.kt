package science.deptoftheunseen.parabola.wear

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.graphics.Typeface
import android.location.LocationManager
import android.os.Bundle
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * The full glance as a scrolling list (rotary input scrolls it), plus the one
 * setting the watch needs: its location for planetary hours when the phone
 * snapshot is absent. Plain Views, so TalkBack reads each label as a heading.
 */
class WatchActivity : Activity() {
    private lateinit var list: LinearLayout
    // Persistent polite live region: TalkBack speaks it when its text changes.
    private lateinit var status: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        list = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        status = text("", 13f, WHITE).apply { accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE }
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            // Keeps text inside a round screen's visible square.
            val pad = (resources.displayMetrics.widthPixels * 0.12f).toInt()
            setPadding(pad, pad, pad, pad)
            addView(list)
            addView(status)
        }
        setContentView(ScrollView(this).apply { addView(column); isFocusable = true })
    }

    override fun onResume() {
        super.onResume()
        if (hasLocationPermission()) saveLastLocation()
        render()
    }

    private fun render() {
        list.removeAllViews()
        val g = Glance.build(this)
        list.addView(text(getString(R.string.app_name), 15f, GOLD, bold = true).apply { isAccessibilityHeading = true })
        for (line in g.lines) {
            list.addView(text(line.label, 12f, GOLD, bold = true).apply { isAccessibilityHeading = true })
            list.addView(text(line.text, 15f, WHITE).apply { contentDescription = line.spoken })
        }
        list.addView(text(getString(if (g.fromPhone) R.string.source_phone else R.string.source_watch), 12f, MUTED))
        g.status?.let { list.addView(text(it, 12f, MUTED)) }

        // Two-way: ask the phone to refresh, open something, or follow another chart.
        list.addView(button(getString(R.string.action_refresh)) { send(WatchProtocol.refresh()) })
        val snap = g.snapshot
        snap?.skyUri?.let { uri -> list.addView(button(getString(R.string.action_open_sky)) { open(uri) }) }
        snap?.chart?.let { c -> list.addView(button(getString(R.string.action_open_chart, c.label)) { open(c.openUri) }) }
        if (snap != null && snap.charts.isNotEmpty()) {
            list.addView(text(getString(R.string.action_follow_heading), 12f, GOLD, bold = true).apply { isAccessibilityHeading = true })
            list.addView(button(getString(R.string.action_follow_default)) { send(WatchProtocol.follow("", null)) })
            for (c in snap.charts) {
                val followed = snap.chart?.caseId == c.caseId && snap.chart.chartId == c.chartId
                val label = if (followed) getString(R.string.follow_current, c.label) else c.label
                list.addView(button(label) { send(WatchProtocol.follow(c.caseId, c.chartId)) }.apply { isEnabled = !followed })
            }
        }
        if (!hasLocationPermission()) {
            list.addView(button(getString(R.string.allow_location)) {
                requestPermissions(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION), REQ_LOCATION)
            })
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_LOCATION && hasLocationPermission()) {
            val ok = saveLastLocation()
            render()
            status.text = getString(if (ok) R.string.location_set else R.string.location_unavailable)
        }
    }

    private fun send(commandJson: String) = PhoneLink.send(this, commandJson, ::report)

    private fun open(uri: String) = PhoneLink.open(this, uri, ::report)

    private fun report(result: SendResult) = runOnUiThread {
        status.text = getString(
            when (result) {
                SendResult.SENT -> R.string.sent_to_phone
                SendResult.NO_LINK -> R.string.no_phone_link
                SendResult.UNREACHABLE -> R.string.phone_unreachable
            },
        )
    }

    private fun button(label: String, onClick: () -> Unit) = Button(this).apply {
        text = label
        isAllCaps = false
        setOnClickListener { onClick() }
    }

    private fun hasLocationPermission() =
        checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    /** Newest last-known fix from any platform provider (no Play Services); false when there is none yet. */
    private fun saveLastLocation(): Boolean {
        val lm = getSystemService(LocationManager::class.java) ?: return false
        val fix = try {
            lm.allProviders.mapNotNull { lm.getLastKnownLocation(it) }.maxByOrNull { it.time }
        } catch (_: SecurityException) {
            null
        } ?: return false
        WatchStore.saveLocation(this, fix.latitude, fix.longitude)
        return true
    }

    private fun text(s: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = s
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setTextColor(color)
        gravity = Gravity.CENTER_HORIZONTAL
        if (bold) setTypeface(typeface, Typeface.BOLD)
        setPadding(0, 4, 0, 4)
    }

    private companion object {
        const val REQ_LOCATION = 1
        const val GOLD = 0xFFF3C66C.toInt()
        const val WHITE = 0xFFFFFFFF.toInt()
        const val MUTED = 0xFFAEB5C6.toInt()
    }
}
