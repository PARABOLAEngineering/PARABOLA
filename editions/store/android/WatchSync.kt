package science.deptoftheunseen.parabola

import android.content.Context
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import org.json.JSONObject

/**
 * Store edition only (copied over the FOSS no-op by scripts/apply_store_edition.sh):
 * sends the payload's compact `watch` snapshot to the paired Wear OS watch over the
 * Wearable Data Layer. The watch app must share this app's id and signing key.
 */
object WatchSync {
    const val PATH = "/parabola/watch"

    fun push(context: Context, payloadJson: String) {
        val watch = runCatching { JSONObject(payloadJson).optJSONObject("watch") }.getOrNull() ?: return
        val request = PutDataMapRequest.create(PATH).apply {
            dataMap.putString("json", watch.toString())
            // A DataItem is delivered only when it changes; the timestamp makes every sync a change.
            dataMap.putLong("sentAtMs", System.currentTimeMillis())
        }.asPutDataRequest().setUrgent()
        // No watch paired, or no Play Services: the call fails quietly and widgets are unaffected.
        runCatching { Wearable.getDataClient(context).putDataItem(request) }
    }
}
