package science.deptoftheunseen.parabola

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Receives scheduled AlarmManager intents for upcoming planetary transits,
 * lunations, eclipses, and client check-in alerts, posting them locally and
 * forwarding any `parabola://v1/...` deep link back to MainActivity on tap.
 *
 * Every armed alarm is also persisted in [PREFS_NAME], because the OS drops
 * all AlarmManager alarms on reboot and on app update; [ParabolaBootReceiver]
 * re-arms them from that store. When an alarm fires, its alert id is recorded
 * so the Dart notification bus can mark it delivered on the next evaluation
 * instead of posting it a second time.
 */
class ParabolaAlertReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val title = intent.getStringExtra(EXTRA_TITLE) ?: "PARABOLA Alert"
        val body = intent.getStringExtra(EXTRA_BODY) ?: ""
        val deepLinkUri = intent.getStringExtra(EXTRA_DEEP_LINK)
        val notificationId = intent.getIntExtra(EXTRA_NOTIFICATION_ID, 1001)
        val alertId = intent.getStringExtra(EXTRA_ALERT_ID)

        val posted = postAlertNotification(context, title, body, deepLinkUri, notificationId)
        forgetScheduled(context, notificationId)
        if (posted && !alertId.isNullOrBlank()) {
            recordFiredAlertId(context, alertId)
        }
    }

    companion object {
        const val CHANNEL_ID = "parabola_pattern_alerts"
        const val EXTRA_TITLE = "parabola_alert_title"
        const val EXTRA_BODY = "parabola_alert_body"
        const val EXTRA_DEEP_LINK = "extra_deep_link"
        const val EXTRA_NOTIFICATION_ID = "parabola_alert_notification_id"
        const val EXTRA_ALERT_ID = "parabola_alert_id"

        private const val PREFS_NAME = "parabola_scheduled_alerts"
        private const val KEY_SCHEDULED = "scheduled"
        private const val KEY_FIRED = "fired_alert_ids"
        private val storeLock = Any()

        /** True when the OS will actually show a notification posted by this app. */
        fun canPostNotifications(context: Context): Boolean {
            if (Build.VERSION.SDK_INT >= 33 &&
                context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                return false
            }
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && !nm.areNotificationsEnabled()) {
                return false
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val ch = nm.getNotificationChannel(CHANNEL_ID)
                if (ch != null && ch.importance == NotificationManager.IMPORTANCE_NONE) {
                    return false
                }
            }
            return true
        }

        /**
         * Posts the alert. Returns false when it could not be shown (permission
         * missing, notifications or the alert channel blocked), so callers never
         * mark an alert delivered that the user never saw.
         */
        fun postAlertNotification(
            context: Context,
            title: String,
            body: String,
            deepLinkUri: String?,
            notificationId: Int,
        ): Boolean {
            return try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    ?: return false
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val ch = NotificationChannel(
                        CHANNEL_ID,
                        context.getString(R.string.alert_channel_name),
                        NotificationManager.IMPORTANCE_HIGH,
                    ).apply { description = context.getString(R.string.alert_channel_description) }
                    nm.createNotificationChannel(ch)
                }
                if (!canPostNotifications(context)) {
                    return false
                }

                val targetIntent = if (!deepLinkUri.isNullOrBlank()) {
                    Intent(Intent.ACTION_VIEW, Uri.parse(deepLinkUri), context, MainActivity::class.java)
                } else {
                    Intent(context, MainActivity::class.java)
                }.apply {
                    addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    if (!deepLinkUri.isNullOrBlank()) {
                        putExtra(EXTRA_DEEP_LINK, deepLinkUri)
                    }
                }

                val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
                val pendingIntent = PendingIntent.getActivity(
                    context,
                    notificationId,
                    targetIntent,
                    pendingFlags,
                )

                val iconRes = context.applicationInfo.icon.takeIf { it != 0 }
                    ?: android.R.drawable.ic_dialog_info
                val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    Notification.Builder(context, CHANNEL_ID)
                } else {
                    @Suppress("DEPRECATION")
                    Notification.Builder(context)
                }
                // Screen readers read notifications verbatim: glyph shorthand becomes words,
                // and a title with no words at all gets a plain one.
                val spokenBody = SpokenText.speak(context.resources, body)
                val spokenTitle = SpokenText.speak(context.resources, title)
                    .takeIf { t -> t.any { it.isLetterOrDigit() } }
                    ?: context.getString(R.string.alert_default_title)
                val notification = builder
                    .setSmallIcon(iconRes)
                    .setContentTitle(spokenTitle)
                    .setContentText(spokenBody)
                    .setStyle(Notification.BigTextStyle().bigText(spokenBody))
                    .setAutoCancel(true)
                    .setContentIntent(pendingIntent)
                    .build()
                nm.notify(notificationId, notification)
                true
            } catch (_: Throwable) {
                false
            }
        }

        // MARK: - Scheduling (shared by MainActivity and ParabolaBootReceiver)

        private fun alarmPendingIntent(
            context: Context,
            notificationId: Int,
            title: String,
            body: String,
            deepLinkUri: String?,
            alertId: String?,
        ): PendingIntent {
            val alarmIntent = Intent(context, ParabolaAlertReceiver::class.java).apply {
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_BODY, body)
                putExtra(EXTRA_NOTIFICATION_ID, notificationId)
                if (!deepLinkUri.isNullOrBlank()) putExtra(EXTRA_DEEP_LINK, deepLinkUri)
                if (!alertId.isNullOrBlank()) putExtra(EXTRA_ALERT_ID, alertId)
            }
            val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            return PendingIntent.getBroadcast(context, notificationId, alarmIntent, pendingFlags)
        }

        /** Arms (or re-arms) one alarm and persists it so it survives reboot and app update. */
        fun schedule(
            context: Context,
            notificationId: Int,
            title: String,
            body: String,
            triggerAtEpochMs: Long,
            deepLinkUri: String?,
            alertId: String?,
        ): Boolean {
            return try {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                    ?: return false
                val pi = alarmPendingIntent(context, notificationId, title, body, deepLinkUri, alertId)
                val whenMs = maxOf(triggerAtEpochMs, System.currentTimeMillis() + 2_000L)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMs, pi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, whenMs, pi)
                }
                updateStore(context) { scheduled ->
                    scheduled.put(
                        notificationId.toString(),
                        JSONObject().apply {
                            put("id", notificationId)
                            put("title", title)
                            put("body", body)
                            put("when", whenMs)
                            if (!deepLinkUri.isNullOrBlank()) put("deepLink", deepLinkUri)
                            if (!alertId.isNullOrBlank()) put("alertId", alertId)
                        },
                    )
                }
                true
            } catch (_: Throwable) {
                false
            }
        }

        fun cancel(context: Context, notificationId: Int): Boolean {
            return try {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                    ?: return false
                // Extras are not part of PendingIntent identity, so a bare intent matches.
                val alarmIntent = Intent(context, ParabolaAlertReceiver::class.java)
                val pendingFlags = PendingIntent.FLAG_NO_CREATE or
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
                PendingIntent.getBroadcast(context, notificationId, alarmIntent, pendingFlags)?.let {
                    am.cancel(it)
                    it.cancel()
                }
                forgetScheduled(context, notificationId)
                true
            } catch (_: Throwable) {
                false
            }
        }

        fun cancelAll(context: Context): Boolean {
            var allOk = true
            for (id in scheduledIds(context)) {
                if (!cancel(context, id)) allOk = false
            }
            updateStore(context) { scheduled ->
                scheduled.keys().asSequence().toList().forEach { scheduled.remove(it) }
            }
            return allOk
        }

        /**
         * Re-arms every persisted alarm after reboot or app update. Alarms whose
         * time passed while the device was off fire a couple of seconds from now.
         */
        fun rearmAll(context: Context) {
            val entries = synchronized(storeLock) { readScheduled(context) }
            val keys = entries.keys().asSequence().toList()
            for (key in keys) {
                val e = entries.optJSONObject(key) ?: continue
                schedule(
                    context,
                    e.optInt("id"),
                    e.optString("title", "PARABOLA Alert"),
                    e.optString("body", ""),
                    e.optLong("when", System.currentTimeMillis()),
                    e.optString("deepLink").takeIf { it.isNotBlank() },
                    e.optString("alertId").takeIf { it.isNotBlank() },
                )
            }
        }

        /** Returns and clears the alert ids whose scheduled notification has been shown. */
        fun consumeFiredAlertIds(context: Context): List<String> = synchronized(storeLock) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val arr = try {
                JSONArray(prefs.getString(KEY_FIRED, "[]"))
            } catch (_: Throwable) {
                JSONArray()
            }
            prefs.edit().remove(KEY_FIRED).apply()
            (0 until arr.length()).mapNotNull { arr.optString(it).takeIf { s -> s.isNotBlank() } }
        }

        private fun recordFiredAlertId(context: Context, alertId: String) {
            synchronized(storeLock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val arr = try {
                    JSONArray(prefs.getString(KEY_FIRED, "[]"))
                } catch (_: Throwable) {
                    JSONArray()
                }
                // Bound the list in case the app is not opened for a long time.
                if (arr.length() < 500) arr.put(alertId)
                prefs.edit().putString(KEY_FIRED, arr.toString()).apply()
            }
        }

        private fun scheduledIds(context: Context): List<Int> = synchronized(storeLock) {
            readScheduled(context).keys().asSequence().mapNotNull { it.toIntOrNull() }.toList()
        }

        private fun forgetScheduled(context: Context, notificationId: Int) {
            updateStore(context) { it.remove(notificationId.toString()) }
        }

        private fun readScheduled(context: Context): JSONObject {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            return try {
                JSONObject(prefs.getString(KEY_SCHEDULED, "{}") ?: "{}")
            } catch (_: Throwable) {
                JSONObject()
            }
        }

        private fun updateStore(context: Context, mutate: (JSONObject) -> Unit) {
            synchronized(storeLock) {
                val scheduled = readScheduled(context)
                mutate(scheduled)
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putString(KEY_SCHEDULED, scheduled.toString())
                    .apply()
            }
        }
    }
}

/** Re-arms persisted alert alarms, which Android discards on reboot and on app update. */
class ParabolaBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            -> ParabolaAlertReceiver.rearmAll(context)
        }
    }
}
