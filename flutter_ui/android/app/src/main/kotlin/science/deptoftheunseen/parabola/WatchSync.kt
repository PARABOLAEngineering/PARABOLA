package science.deptoftheunseen.parabola

import android.content.Context

/**
 * Hands the widget payload's `watch` snapshot to a paired Wear OS watch.
 *
 * The FOSS build has no phone-to-watch channel (the Wearable Data Layer is part
 * of Google Play Services), so this does nothing and the Wear app computes the
 * sky on the watch. The store edition overlay (scripts/apply_store_edition.sh)
 * replaces this file with a Data Layer sender. See docs/WATCH_INTEGRATIONS.md.
 */
object WatchSync {
    @Suppress("UNUSED_PARAMETER")
    fun push(context: Context, payloadJson: String) = Unit
}
