package science.deptoftheunseen.parabola

import android.content.Context
import org.json.JSONArray

/**
 * Commands a paired watch sent (`parabola-watch-v1` JSON, src/watch.rs), held until
 * Dart drains them with `consumeWatchCommands`. Whatever transport receives them
 * (the store edition's Wearable listener, or a test) calls [enqueue]; commands that
 * arrive while the app is closed are applied the next time it opens.
 */
object WatchCommandInbox {
    private const val PREFS = "parabola_watch_commands_v1"
    private const val KEY = "pending"
    /** A watch cannot flood the phone: older commands beyond this are dropped. */
    private const val MAX_PENDING = 20
    private const val MAX_BYTES = 4096

    /** Set while the Flutter engine is attached; tells Dart to drain. */
    @Volatile
    var onEnqueued: (() -> Unit)? = null

    @Synchronized
    fun enqueue(context: Context, json: String) {
        if (json.length > MAX_BYTES) return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val list = runCatching { JSONArray(prefs.getString(KEY, "[]")) }.getOrDefault(JSONArray())
        list.put(json)
        while (list.length() > MAX_PENDING) list.remove(0)
        prefs.edit().putString(KEY, list.toString()).apply()
        onEnqueued?.invoke()
    }

    @Synchronized
    fun drain(context: Context): List<String> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val list = runCatching { JSONArray(prefs.getString(KEY, "[]")) }.getOrDefault(JSONArray())
        prefs.edit().remove(KEY).apply()
        return (0 until list.length()).map { list.optString(it) }.filter { it.isNotEmpty() }
    }
}
