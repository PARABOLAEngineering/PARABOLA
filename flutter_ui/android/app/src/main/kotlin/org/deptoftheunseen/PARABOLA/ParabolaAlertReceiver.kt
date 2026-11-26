package org.deptoftheunseen.PARABOLA

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build

/**
 * Receives scheduled AlarmManager intents for upcoming planetary transits,
 * lunations, eclipses, and client check-in alerts, posting them locally and
 * forwarding any `parabola://v1/...` deep link back to MainActivity on tap.
 */
class ParabolaAlertReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val title = intent.getStringExtra(EXTRA_TITLE) ?: "PARABOLA Alert"
        val body = intent.getStringExtra(EXTRA_BODY) ?: ""
        val deepLinkUri = intent.getStringExtra(EXTRA_DEEP_LINK)
        val notificationId = intent.getIntExtra(EXTRA_NOTIFICATION_ID, 1001)

        postAlertNotification(context, title, body, deepLinkUri, notificationId)
    }

    companion object {
        const val CHANNEL_ID = "parabola_pattern_alerts"
        const val EXTRA_TITLE = "parabola_alert_title"
        const val EXTRA_BODY = "parabola_alert_body"
        const val EXTRA_DEEP_LINK = "extra_deep_link"
        const val EXTRA_NOTIFICATION_ID = "parabola_alert_notification_id"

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
                        "Celestial Pattern & Return Alerts",
                        NotificationManager.IMPORTANCE_HIGH,
                    )
                    nm.createNotificationChannel(ch)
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
                val notification = builder
                    .setSmallIcon(iconRes)
                    .setContentTitle(title)
                    .setContentText(body)
                    .setStyle(Notification.BigTextStyle().bigText(body))
                    .setAutoCancel(true)
                    .setContentIntent(pendingIntent)
                    .build()
                nm.notify(notificationId, notification)
                true
            } catch (_: Throwable) {
                false
            }
        }
    }
}
